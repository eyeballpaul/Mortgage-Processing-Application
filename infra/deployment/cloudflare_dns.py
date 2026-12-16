#!/usr/bin/env python3
"""Manage only the prototype's explicitly owned Cloudflare DNS records."""

import argparse
import base64
import hashlib
import json
import os
import re
import subprocess
import sys
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen


HOSTS = {
    ("staff", "CNAME"): "staff-web",
    ("apply", "CNAME"): "mortgages-web",
    ("asuid.staff", "TXT"): "staff-web",
    ("asuid.apply", "TXT"): "mortgages-web",
}
DNS_NAME = re.compile(r"^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]*[a-z0-9])?)+$")


def ownership_comments(target, value):
    digest = base64.urlsafe_b64encode(hashlib.sha256(value.encode("ascii")).digest()).decode("ascii").rstrip("=")
    return (
        f"pd-owner=mortgage-prototype;target={target};sha256={digest}",
        f"pd-owner=mortgage-prototype;pd-target={target};pd-value={value}",
    )


def error_codes(result):
    if not isinstance(result, dict) or not isinstance(result.get("errors"), list):
        return ""
    codes = [str(error["code"]) for error in result["errors"][:10]
             if isinstance(error, dict) and type(error.get("code")) is int and 0 <= error["code"] <= 999999999]
    return f" Cloudflare error codes: {', '.join(codes)}." if codes else ""


class CloudflareDNS:
    def __init__(self, zone_id, token, prototype):
        if not re.fullmatch(r"[0-9a-f]{32}", zone_id):
            raise ValueError("CLOUDFLARE_ZONE_ID must be a 32-character lowercase hexadecimal zone ID.")
        if not re.fullmatch(r"[A-Za-z0-9_-]+", token):
            raise ValueError("CLOUDFLARE_API_TOKEN is missing or invalid.")
        if not DNS_NAME.fullmatch(prototype) or len(prototype) > 200:
            raise ValueError("PROTOTYPE_DNS_ZONE must be a lowercase DNS name.")
        self.base = f"https://api.cloudflare.com/client/v4/zones/{zone_id}"
        self.zone_id = zone_id
        self.token = token
        self.prototype = prototype

    def request(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        request = Request(self.base + path, data=data, method=method, headers={
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
        })
        try:
            with urlopen(request, timeout=30) as response:
                result = json.load(response)
        except HTTPError as error:
            details = ""
            if error.fp is not None:
                try:
                    details = error_codes(json.loads(error.read(65536)))
                except (ValueError, UnicodeDecodeError, OSError):
                    pass
            raise RuntimeError(f"Cloudflare API {method} failed with HTTP {error.code}.{details}") from error
        except URLError as error:
            raise RuntimeError(f"Cloudflare API {method} could not be reached: {error.reason}") from error
        if not isinstance(result, dict) or result.get("success") is not True:
            raise RuntimeError(f"Cloudflare API {method} reported an error.{error_codes(result)}")
        return result

    def list_name(self, name):
        query = urlencode({"name.exact": name, "per_page": 100, "page": 1})
        response = self.request("GET", f"/dns_records?{query}")
        records, info = response.get("result"), response.get("result_info")
        if not isinstance(records, list) or not isinstance(info, dict) or info.get("total_pages") not in (0, 1):
            raise RuntimeError(f"Could not verify the complete DNS record listing for {name}.")
        if any(not isinstance(record, dict) or record.get("name") != name for record in records):
            raise RuntimeError(f"Cloudflare returned an unexpected DNS record for {name}.")
        return records

    def check_zone(self, check_delegation):
        zone = self.request("GET", "").get("result")
        if not isinstance(zone, dict) or zone.get("id") != self.zone_id:
            raise RuntimeError("The Cloudflare zone response does not match the configured zone ID.")
        name, servers = zone.get("name"), zone.get("name_servers")
        if (zone.get("status") != "active" or zone.get("type") != "full"
                or not isinstance(name, str) or not DNS_NAME.fullmatch(name)
                or not (self.prototype == name or self.prototype.endswith("." + name))
                or not isinstance(servers, list) or len(servers) < 2
                or any(not isinstance(server, str) or not DNS_NAME.fullmatch(server.lower().rstrip(".")) for server in servers)):
            raise RuntimeError("The Cloudflare zone is not active or does not contain the prototype domain.")
        child = self.prototype
        while child != name:
            if any(record.get("type") in ("NS", "DS", "CNAME", "DNAME") for record in self.list_name(child)):
                raise RuntimeError(f"{child} has a DNS delegation or alias; resolve it before using the parent Cloudflare zone.")
            child = child.split(".", 1)[1]
        if check_delegation:
            result = subprocess.run(
                ["dig", "+time=3", "+tries=2", "+short", "NS", name],
                check=True, capture_output=True, text=True,
            )
            actual = {line.lower().rstrip(".") for line in result.stdout.splitlines() if line}
            expected = {server.lower().rstrip(".") for server in servers}
            if actual != expected:
                raise RuntimeError(f"Public DNS does not yet delegate {name} to the configured Cloudflare zone.")

    def read_record(self, label, kind):
        name = f"{label}.{self.prototype}"
        records = self.list_name(name)
        if not records:
            return None
        if len(records) != 1:
            raise RuntimeError(f"Conflicting DNS records exist for {name}.")
        record = records[0]
        value = record.get("content")
        if kind == "TXT" and isinstance(value, str) and value.startswith('"') and value.endswith('"'):
            value = value[1:-1]
        elif kind == "CNAME" and isinstance(value, str) and value.endswith("."):
            value = value[:-1]
        expected = HOSTS[(label, kind)]
        if (record.get("type") != kind or not isinstance(value, str)
                or not re.fullmatch(r"[A-Za-z0-9]+" if kind == "TXT" else r"[A-Za-z0-9.-]+", value)
                or not re.fullmatch(r"[0-9a-f]{32}", str(record.get("id", "")))
                or record.get("comment") not in ownership_comments(expected, value)
                or (kind == "CNAME" and record.get("proxied") is not False)):
            raise RuntimeError(f"DNS record {name} is unowned, modified, proxied or invalid.")
        return record

    def snapshot(self):
        return {key: self.read_record(*key) for key in HOSTS}

    def put(self, label, kind, value):
        key = (label, kind)
        if key not in HOSTS or not re.fullmatch(
            r"[A-Za-z0-9]+" if kind == "TXT" else r"[A-Za-z0-9.-]+", value
        ):
            raise ValueError("Invalid prototype DNS record.")
        if kind == "CNAME":
            value = value.removesuffix(".").lower()
            if not value:
                raise ValueError("Invalid prototype DNS record.")
        existing = self.snapshot()[key]
        current = self.read_record(label, kind)
        if current != existing:
            raise RuntimeError("DNS record changed during validation; retry after inspecting it.")
        comments = ownership_comments(HOSTS[key], value)
        comment = comments[0]
        if kind == "TXT":
            content = f'"{value}"'
        else:
            content = value if value.endswith(".") else value + "."
        if existing and existing.get("comment") in comments:
            return
        body = {"type": kind, "name": f"{label}.{self.prototype}", "content": content,
                "ttl": 300, "comment": comment}
        if kind == "CNAME":
            body["proxied"] = False
        path = "/dns_records"
        method = "POST"
        if existing:
            path += "/" + existing["id"]
            method = "PATCH"
        try:
            self.request(method, path, body)
        except RuntimeError as error:
            raise RuntimeError(f"Could not write {kind} for {label}.{self.prototype}: {error}") from error
        updated = self.read_record(label, kind)
        if not updated or updated.get("comment") != comment:
            raise RuntimeError("Cloudflare DNS update could not be verified.")

    def cleanup(self):
        records = self.snapshot()
        for key, record in records.items():
            if record is None:
                continue
            if self.read_record(*key) != record:
                raise RuntimeError("DNS record changed during cleanup; inspect it before retrying.")
            self.request("DELETE", "/dns_records/" + record["id"])
        if any(self.snapshot().values()):
            raise RuntimeError("Prototype DNS records remain after cleanup.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["check", "check-cleanup", "staff-target", "put", "cleanup"])
    parser.add_argument("record", nargs="*")
    args = parser.parse_args()
    if (args.action == "put" and len(args.record) != 3) or (args.action != "put" and args.record):
        parser.error("put requires label, type and value; other actions take no additional arguments")
    client = CloudflareDNS(os.environ.get("CLOUDFLARE_ZONE_ID", ""),
                           os.environ.get("CLOUDFLARE_API_TOKEN", ""),
                           os.environ.get("PROTOTYPE_DNS_ZONE", ""))
    client.check_zone(args.action in ("check", "put"))
    if args.action == "put":
        client.put(*args.record)
    elif args.action == "cleanup":
        client.cleanup()
    else:
        records = client.snapshot()
        if args.action == "staff-target" and records[("staff", "CNAME")]:
            print(records[("staff", "CNAME")]["content"])


if __name__ == "__main__":
    try:
        main()
    except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as error:
        print(f"Cloudflare DNS: {error}", file=sys.stderr)
        sys.exit(1)
