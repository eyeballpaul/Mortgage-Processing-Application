#!/usr/bin/env python3
"""Focused tests for the fictional classifier training safety checks."""

import importlib.util
import hashlib
import json
import os
from pathlib import Path
import unittest
from unittest.mock import patch


path = Path(__file__).resolve().parents[1] / "document-analysis" / "train-classifier.py"
spec = importlib.util.spec_from_file_location("train_classifier", path)
trainer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(trainer)


class TrainingSafetyTests(unittest.TestCase):
    def test_explicit_training_storage_and_retained_account_are_used(self):
        names = {"AZURE_STORAGE_ACCOUNT": "newdocuments1234",
                 "AZURE_TRAINING_STORAGE_ACCOUNT": "newtraining1234",
                 "AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT": "retained-ai"}
        with patch.dict(os.environ, names), \
             patch.object(trainer, "az", return_value=json.dumps({"accessToken": "token"})), \
             patch.object(trainer, "model", return_value=None) as model, \
             patch.object(trainer, "exists", side_effect=[False, True]) as exists:
            with self.assertRaisesRegex(RuntimeError, "uncertain outcome"):
                trainer.main()
            self.assertEqual(model.call_args.args[0], "https://retained-ai.cognitiveservices.azure.com/")
            self.assertTrue(all(call.args[0] == "newtraining1234" for call in exists.call_args_list))

    def test_invalid_explicit_account_names_are_rejected(self):
        for key, value in (("AZURE_TRAINING_STORAGE_ACCOUNT", "INVALID"),
                           ("AZURE_DOCUMENT_INTELLIGENCE_ACCOUNT", "evil.example")):
            with self.subTest(key=key), patch.dict(os.environ, {"AZURE_STORAGE_ACCOUNT": "storage", key: value}), \
                 patch.object(trainer, "az") as az:
                with self.assertRaisesRegex(RuntimeError, key):
                    trainer.main()
                az.assert_not_called()

    def test_external_operation_url_is_rejected_before_authorization(self):
        with patch.object(trainer.OPENER, "open") as send:
            with self.assertRaisesRegex(RuntimeError, "unexpected operation URL"):
                trainer.request("https://example.cognitiveservices.azure.com/", "token", "GET",
                                "https://evil.example/documentintelligence/operations/1")
            send.assert_not_called()

    def test_pending_marker_prevents_another_billable_operation(self):
        with patch.dict(os.environ, {"AZURE_STORAGE_ACCOUNT": "storage"}), \
             patch.object(trainer, "az", return_value=json.dumps({"accessToken": "token"})), \
             patch.object(trainer, "model", return_value=None), \
             patch.object(trainer, "exists", side_effect=[False, True]), \
             patch.object(trainer, "run_operation") as run:
            with self.assertRaisesRegex(RuntimeError, "uncertain outcome"):
                trainer.main()
            run.assert_not_called()

    def test_ready_marker_requires_existing_matching_model(self):
        def fake_download(storage, blob, target):
            target.write_text(json.dumps({"classifier": trainer.CLASSIFIER,
                                          "sampleSha256": "wrong"}))

        with patch.dict(os.environ, {"AZURE_STORAGE_ACCOUNT": "storage"}), \
             patch.object(trainer, "az", return_value=json.dumps({"accessToken": "token"})), \
             patch.object(trainer, "model", return_value={"classifierId": trainer.CLASSIFIER}), \
             patch.object(trainer, "exists", return_value=True), \
             patch.object(trainer, "download", side_effect=fake_download), \
             patch.object(trainer, "run_operation") as run:
            with self.assertRaisesRegex(RuntimeError, "differs from the verified training state"):
                trainer.main()
            run.assert_not_called()

    def test_evaluation_requires_valid_confidence_at_or_above_threshold(self):
        for confidence, accepted in ((0.649, False), (0.65, True), (0.68, True), (float("nan"), False)):
            with self.subTest(confidence=confidence):
                readiness = []
                def capture_upload(storage, blob, source):
                    if blob.endswith("-ready.json"):
                        readiness.append(json.loads(source.read_text()))

                results = [
                    {"analyzeResult": {"documents": [{"docType": kind, "confidence": confidence}]}}
                    for kind in trainer.CLASSES for _ in range(2)
                ]
                with patch.dict(os.environ, {"AZURE_STORAGE_ACCOUNT": "storage"}), \
                     patch.object(trainer, "az", return_value=json.dumps({"accessToken": "token"})), \
                     patch.object(trainer, "model", return_value={"classifierId": trainer.CLASSIFIER}), \
                     patch.object(trainer, "exists", return_value=False), \
                     patch.object(trainer, "upload", side_effect=capture_upload), \
                     patch.object(trainer, "run_operation", side_effect=results):
                    if accepted:
                        trainer.main()
                        self.assertEqual(readiness[0]["confidenceThreshold"], 0.65)
                    else:
                        with self.assertRaisesRegex(RuntimeError, "Fictional evaluation failed"):
                            trainer.main()
                        self.assertEqual(readiness, [])

    def test_existing_readiness_accepts_previous_threshold_and_stricter_legacy(self):
        fingerprint = hashlib.sha256(trainer.GENERATOR.read_bytes()).hexdigest()
        legacy = {"classifier": trainer.CLASSIFIER, "sampleSha256": fingerprint}
        for marker, accepted in ((legacy, True), ({**legacy, "confidenceThreshold": 0.65}, True),
                                 ({**legacy, "confidenceThreshold": 0.70}, True),
                                 ({**legacy, "confidenceThreshold": 0.64}, False),
                                 ({**legacy, "confidenceThreshold": 0.85}, False)):
            with self.subTest(marker=marker):
                def fake_download(storage, blob, target):
                    target.write_text(json.dumps(marker))

                with patch.dict(os.environ, {"AZURE_STORAGE_ACCOUNT": "storage"}), \
                     patch.object(trainer, "az", return_value=json.dumps({"accessToken": "token"})), \
                     patch.object(trainer, "model", return_value={"classifierId": trainer.CLASSIFIER}), \
                     patch.object(trainer, "exists", return_value=True), \
                     patch.object(trainer, "download", side_effect=fake_download), \
                     patch.object(trainer, "run_operation") as run:
                    if accepted:
                        trainer.main()
                    else:
                        with self.assertRaisesRegex(RuntimeError, "verified training state"):
                            trainer.main()
                    run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
