import copy
import importlib.util
import io
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlsplit


SCRIPT = Path(__file__).resolve().parents[1] / "deployment" / "cloudflare_dns.py"
spec = importlib.util.spec_from_file_location("cloudflare_dns", SCRIPT)
cloudflare = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cloudflare)


class FakeCloudflare(cloudflare.CloudflareDNS):
    def __init__(self):
        super().__init__("a" * 32, "test-token", "prototype.example.com")
        self.records = []
        self.changes = []
        self.pages = 1
        self.comment_limit = None

    def request(self, method, path, body=None):
        if path == "":
            return {"success": True, "result": {
                "id": self.zone_id, "status": "active", "type": "full",
                "name": "example.com", "name_servers": ["one.example.net", "two.example.net"],
            }}
        parsed = urlsplit(path)
        if method == "GET":
            name = parse_qs(parsed.query)["name.exact"][0]
            return {"success": True, "result_info": {"total_pages": self.pages},
                    "result": copy.deepcopy([item for item in self.records if item["name"] == name])}
        if body and self.comment_limit and len(body["comment"]) > self.comment_limit:
            raise RuntimeError("Cloudflare rejected the DNS comment.")
        self.changes.append((method, path))
        if method == "POST":
            self.records.append({"id": f"{len(self.records) + 1:032x}", **body})
        elif method == "PATCH":
            record = next(item for item in self.records if item["id"] == parsed.path.rsplit("/", 1)[-1])
            record.update(body)
        elif method == "DELETE":
            self.records = [item for item in self.records if item["id"] != parsed.path.rsplit("/", 1)[-1]]
        return {"success": True, "result": {}}


class CloudflareDNSTests(unittest.TestCase):
    def setUp(self):
        self.dns = FakeCloudflare()

    def test_create_update_and_cleanup_only_owned_records(self):
        other = {"id": "f" * 32, "name": "www.example.com", "type": "A", "content": "192.0.2.1"}
        self.dns.records.append(other)
        self.dns.put("staff", "CNAME", "staff.env.azurecontainerapps.io")
        self.dns.put("asuid.staff", "TXT", "ABC123")
        self.assertFalse(self.dns.read_record("staff", "CNAME")["proxied"])
        self.assertEqual('"ABC123"', self.dns.read_record("asuid.staff", "TXT")["content"])
        before = len(self.dns.changes)
        self.dns.put("asuid.staff", "TXT", "ABC123")
        self.assertEqual(before, len(self.dns.changes))
        self.dns.put("staff", "CNAME", "staff.new.azurecontainerapps.io")
        self.assertEqual("PATCH", self.dns.changes[-1][0])
        self.dns.cleanup()
        self.assertEqual([other], self.dns.records)

    def test_unowned_modified_or_proxied_records_block_all_cleanup(self):
        self.dns.put("staff", "CNAME", "staff.env.azurecontainerapps.io")
        self.dns.put("apply", "CNAME", "apply.env.azurecontainerapps.io")
        for field, value in [("comment", "foreign"), ("content", "changed.example.com"), ("proxied", True)]:
            with self.subTest(field=field):
                original = self.dns.records[1][field]
                self.dns.records[1][field] = value
                before = len(self.dns.changes)
                with self.assertRaises(RuntimeError):
                    self.dns.cleanup()
                self.assertEqual(before, len(self.dns.changes))
                self.dns.records[1][field] = original

    def test_long_azure_values_fit_free_plan_and_detect_tampering(self):
        self.dns.comment_limit = 100
        fqdn = "ca-pd-mortgage-staff-web.redfield-636b186b.uksouth.azurecontainerapps.io"
        self.dns.put("staff", "CNAME", fqdn)
        self.dns.put("asuid.staff", "TXT", "A" * 64)
        self.dns.put("apply", "CNAME", fqdn)
        self.dns.put("asuid.apply", "TXT", "B" * 64)
        self.assertTrue(all(len(record["comment"]) <= 100 for record in self.dns.records))
        self.dns.records[0]["content"] = "different.example.com"
        before = len(self.dns.changes)
        with self.assertRaises(RuntimeError):
            self.dns.cleanup()
        self.assertEqual(before, len(self.dns.changes))

    def test_legacy_value_comments_remain_usable(self):
        fqdn = "staff.env.azurecontainerapps.io"
        self.dns.put("staff", "CNAME", fqdn)
        self.dns.records[0]["comment"] = cloudflare.ownership_comments("staff-web", fqdn)[1]
        before = len(self.dns.changes)
        self.dns.put("staff", "CNAME", fqdn)
        self.assertEqual(before, len(self.dns.changes))
        self.dns.put("staff", "CNAME", "staff.new.azurecontainerapps.io")
        self.assertEqual("PATCH", self.dns.changes[-1][0])
        self.dns.cleanup()
        self.assertEqual([], self.dns.records)

    def test_rejects_conflicting_or_incomplete_listings(self):
        self.dns.records.append({"name": "staff.prototype.example.com", "type": "A"})
        with self.assertRaises(RuntimeError):
            self.dns.put("staff", "CNAME", "staff.env.azurecontainerapps.io")
        self.assertFalse(self.dns.changes)
        self.dns.records.clear()
        self.dns.pages = 2
        with self.assertRaises(RuntimeError):
            self.dns.snapshot()

    def test_validates_cloudflare_delegation_and_subdomain_ns(self):
        response = subprocess.CompletedProcess([], 0, "one.example.net.\ntwo.example.net.\n", "")
        with patch.object(cloudflare.subprocess, "run", return_value=response):
            self.dns.check_zone(True)
        for kind in ("NS", "DS", "CNAME", "DNAME"):
            with self.subTest(kind=kind):
                self.dns.records.append({"name": "prototype.example.com", "type": kind})
                with self.assertRaisesRegex(RuntimeError, "delegation or alias"):
                    self.dns.check_zone(False)
                self.dns.records.clear()
        response.stdout = "other.example.net.\n"
        with patch.object(cloudflare.subprocess, "run", return_value=response):
            with self.assertRaisesRegex(RuntimeError, "delegate"):
                self.dns.check_zone(True)

    def test_change_during_preflight_is_not_overwritten(self):
        self.dns.put("staff", "CNAME", "staff.env.azurecontainerapps.io")
        original_read = self.dns.read_record
        reads = 0

        def change_before_second_read(label, kind):
            nonlocal reads
            if (label, kind) == ("staff", "CNAME"):
                reads += 1
                if reads == 2:
                    self.dns.records[0]["comment"] = "foreign"
            return original_read(label, kind)

        before = len(self.dns.changes)
        with patch.object(self.dns, "read_record", side_effect=change_before_second_read):
            with self.assertRaises(RuntimeError):
                self.dns.put("staff", "CNAME", "staff.new.azurecontainerapps.io")
        self.assertEqual(before, len(self.dns.changes))

    def test_api_errors_and_invalid_credentials_fail_closed(self):
        with self.assertRaises(ValueError):
            cloudflare.CloudflareDNS("a" * 32, "", "prototype.example.com")
        client = cloudflare.CloudflareDNS("a" * 32, "token", "prototype.example.com")
        with patch.object(cloudflare, "urlopen", side_effect=HTTPError(
            "https://api.cloudflare.com", 403, "Forbidden", {}, None
        )):
            with self.assertRaisesRegex(RuntimeError, "HTTP 403"):
                client.request("GET", "")
        error = HTTPError("https://api.cloudflare.com", 400, "Bad Request", {},
                          io.BytesIO(b'{"errors":[{"code":1004,"message":"private response"}]}'))
        with patch.object(cloudflare, "urlopen", side_effect=error):
            with self.assertRaises(RuntimeError) as raised:
                client.request("POST", "/dns_records", {})
        self.assertIn("HTTP 400. Cloudflare error codes: 1004.", str(raised.exception))
        self.assertNotIn("private response", str(raised.exception))
        with patch.object(cloudflare, "urlopen", return_value=io.BytesIO(b'{"success": false}')):
            with self.assertRaisesRegex(RuntimeError, "reported an error"):
                client.request("GET", "")


if __name__ == "__main__":
    unittest.main()
