#!/usr/bin/env python3
"""Train and check the prototype classifier using fictional generated documents."""

import base64
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = "2024-11-30"
CLASSIFIER = "mortgage-prototype-v1"
CLASSES = ("proof-of-address", "proof-of-income", "proof-of-identity")
CONFIDENCE_THRESHOLD = 0.65
CONTAINER = "classifier-training"
GENERATOR = Path(__file__).with_name("generate-samples.py")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


OPENER = urllib.request.build_opener(NoRedirect())


def az(*arguments):
    result = subprocess.run(["az", *arguments, "--only-show-errors"], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Azure CLI operation failed: {' '.join(arguments[:3])}. Check permissions and Azure status.")
    return result.stdout.strip()


def blob_arguments(storage, blob):
    return ["--account-name", storage, "--container-name", CONTAINER, "--name", blob, "--auth-mode", "login"]


def exists(storage, blob):
    result = json.loads(az("storage", "blob", "exists", *blob_arguments(storage, blob), "--output", "json"))
    return result["exists"]


def upload(storage, blob, path):
    az("storage", "blob", "upload", *blob_arguments(storage, blob), "--file", str(path),
       "--if-none-match", "*", "--overwrite", "false", "--no-progress", "--output", "none")


def download(storage, blob, path):
    az("storage", "blob", "download", *blob_arguments(storage, blob), "--file", str(path),
       "--no-progress", "--output", "none")


def request(endpoint, token, method, path, body=None, allow_missing=False):
    url = urllib.parse.urljoin(endpoint, path)
    expected = urllib.parse.urlsplit(endpoint)
    actual = urllib.parse.urlsplit(url)
    if actual.scheme != "https" or actual.netloc != expected.netloc or not actual.path.startswith("/documentintelligence/"):
        raise RuntimeError("Document Intelligence returned an unexpected operation URL.")
    data = None if body is None else json.dumps(body).encode("utf-8")
    headers = {"Authorization": f"Bearer {token}"}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with OPENER.open(req, timeout=30) as response:
            return response.status, response.headers, json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as error:
        if allow_missing and error.code == 404:
            return 404, {}, {}
        raise RuntimeError(f"Document Intelligence returned HTTP {error.code}; inspect Azure before retrying.") from None
    except urllib.error.URLError:
        raise RuntimeError("Document Intelligence could not be reached; the operation outcome may be unknown.") from None


def run_operation(endpoint, token, path, body, operation_prefix):
    status, headers, _ = request(endpoint, token, "POST", path, body)
    if status != 202:
        raise RuntimeError("Document Intelligence did not accept the operation.")
    location = headers.get("Operation-Location")
    if not location or not urllib.parse.urlsplit(location).path.startswith(operation_prefix):
        raise RuntimeError("Document Intelligence returned an invalid operation location.")
    for _ in range(120):
        time.sleep(2)
        _, _, result = request(endpoint, token, "GET", location)
        state = result.get("status")
        if state == "succeeded":
            return result
        if state not in ("notStarted", "running"):
            raise RuntimeError("Document Intelligence reported a failed operation.")
    raise RuntimeError("Document Intelligence timed out; inspect Azure before retrying.")


def model(endpoint, token):
    status, _, result = request(endpoint, token, "GET",
        f"documentintelligence/documentClassifiers/{CLASSIFIER}?api-version={VERSION}", allow_missing=True)
    if status == 404:
        return None
    if result.get("classifierId") != CLASSIFIER or set(result.get("docTypes", {})) != set(CLASSES):
        raise RuntimeError("Existing classifier does not match the prototype classes.")
    return result


def main():
    storage_name = os.environ["AZURE_STORAGE_ACCOUNT"]
    if not storage_name.isascii() or not storage_name.isalnum() or storage_name != storage_name.lower():
        raise RuntimeError("AZURE_STORAGE_ACCOUNT must be a lowercase Azure storage account name.")
    training_storage = os.environ.get("AZURE_TRAINING_STORAGE_ACCOUNT") or (
        storage_name[:23] + ("y" if storage_name.endswith("z") else "z")
    )
    analysis_name = os.environ.get("AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT") or f"{storage_name}-ai"
    if not re.fullmatch(r"[a-z0-9]{3,24}", training_storage):
        raise RuntimeError("AZURE_TRAINING_STORAGE_ACCOUNT must be a lowercase Azure storage account name.")
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,62}[a-z0-9]", analysis_name):
        raise RuntimeError("AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT must be a valid lowercase account name.")
    endpoint = f"https://{analysis_name}.cognitiveservices.azure.com/"
    token = json.loads(az("account", "get-access-token", "--resource", "https://cognitiveservices.azure.com/",
                          "--output", "json"))["accessToken"]
    fingerprint = hashlib.sha256(GENERATOR.read_bytes()).hexdigest()
    ready_blob = f"state/{CLASSIFIER}-ready.json"
    pending_blob = f"state/{CLASSIFIER}-pending.json"

    with tempfile.TemporaryDirectory(prefix="mortgage-classifier-") as directory:
        work = Path(directory)
        ready_file = work / "ready.json"
        existing = model(endpoint, token)
        if exists(training_storage, ready_blob):
            download(training_storage, ready_blob, ready_file)
            ready = json.loads(ready_file.read_text())
            legacy_ready = {"classifier": CLASSIFIER, "sampleSha256": fingerprint}
            current_ready = {**legacy_ready, "confidenceThreshold": CONFIDENCE_THRESHOLD}
            previous_ready = {**legacy_ready, "confidenceThreshold": 0.70}
            # Legacy markers were written only after evaluation at 0.85.
            if existing is None or (ready != current_ready and
                                    not (CONFIDENCE_THRESHOLD <= 0.70 and ready == previous_ready) and
                                    not (CONFIDENCE_THRESHOLD <= 0.85 and ready == legacy_ready)):
                raise RuntimeError("Classifier or sample version differs from the verified training state.")
            print("Prototype classifier is already trained and evaluated.")
            return
        if exists(training_storage, pending_blob):
            raise RuntimeError("A previous training attempt has an uncertain outcome. Inspect Azure before clearing its pending marker.")
        pending = work / "pending.json"
        pending.write_text(json.dumps({"classifier": CLASSIFIER, "sampleSha256": fingerprint}))
        upload(training_storage, pending_blob, pending)
        samples = work / "samples"
        subprocess.run([sys.executable, str(GENERATOR), str(samples)], check=True)
        if existing is None:
            for kind in CLASSES:
                for pdf in sorted((samples / "training" / kind).glob("*.pdf")):
                    prefix = f"{kind}/{pdf.name}"
                    upload(training_storage, prefix, pdf)
                    result = run_operation(endpoint, token,
                        f"documentintelligence/documentModels/prebuilt-layout:analyze?_overload=analyzeDocument&api-version={VERSION}",
                        {"base64Source": base64.b64encode(pdf.read_bytes()).decode("ascii")},
                        "/documentintelligence/documentModels/prebuilt-layout/analyzeResults/")
                    ocr = work / "layout.ocr.json"
                    ocr.write_text(json.dumps(result))
                    upload(training_storage, prefix + ".ocr.json", ocr)
            container_url = f"https://{training_storage}.blob.core.windows.net/{CONTAINER}"
            types = {kind: {"azureBlobSource": {"containerUrl": container_url, "prefix": f"{kind}/"}} for kind in CLASSES}
            run_operation(endpoint, token, f"documentintelligence/documentClassifiers:build?api-version={VERSION}",
                          {"classifierId": CLASSIFIER, "docTypes": types, "allowOverwrite": False},
                          "/documentintelligence/operations/")
            if model(endpoint, token) is None:
                raise RuntimeError("The classifier could not be verified after training.")

        for kind in CLASSES:
            for pdf in sorted((samples / "evaluation" / kind).glob("*.pdf")):
                result = run_operation(endpoint, token,
                    f"documentintelligence/documentClassifiers/{CLASSIFIER}:analyze?_overload=classifyDocument&split=none&api-version={VERSION}",
                    {"base64Source": base64.b64encode(pdf.read_bytes()).decode("ascii")},
                    f"/documentintelligence/documentClassifiers/{CLASSIFIER}/analyzeResults/")
                documents = result.get("analyzeResult", {}).get("documents", [])
                confidence = documents[0].get("confidence") if len(documents) == 1 else None
                actual_type = documents[0].get("docType") if len(documents) == 1 else None
                if (len(documents) != 1 or actual_type != kind or
                        isinstance(confidence, bool) or not isinstance(confidence, (int, float)) or
                        not math.isfinite(confidence) or not CONFIDENCE_THRESHOLD <= confidence <= 1):
                    raise RuntimeError(
                        f"Fictional evaluation failed for {kind}/{pdf.name} "
                        f"(document count: {len(documents)}, type: {actual_type}, confidence: {confidence}); "
                        "the classifier was not marked ready."
                    )
        ready_file.write_text(json.dumps({"classifier": CLASSIFIER, "sampleSha256": fingerprint,
                                          "confidenceThreshold": CONFIDENCE_THRESHOLD}))
        upload(training_storage, ready_blob, ready_file)
    print("Prototype classifier trained and evaluated on fictional examples only.")


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, KeyError, OSError, subprocess.SubprocessError) as error:
        print(f"Classifier setup failed: {error}", file=sys.stderr)
        sys.exit(1)
