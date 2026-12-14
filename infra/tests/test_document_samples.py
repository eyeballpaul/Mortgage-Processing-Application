import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


GENERATOR = Path(__file__).resolve().parents[1] / "document-analysis" / "generate-samples.py"


class DocumentSampleTests(unittest.TestCase):
    def test_generates_separate_class_samples_without_overwriting(self):
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "samples"
            command = [sys.executable, str(GENERATOR), str(output)]
            subprocess.run(command, check=True, capture_output=True)

            for kind in ("proof-of-address", "proof-of-income", "proof-of-identity"):
                training = sorted((output / "training" / kind).glob("*.pdf"))
                evaluation = sorted((output / "evaluation" / kind).glob("*.pdf"))
                self.assertEqual(5, len(training))
                self.assertEqual(2, len(evaluation))
                self.assertEqual(7, len({path.read_bytes() for path in training + evaluation}))
                for path in training + evaluation:
                    contents = path.read_bytes()
                    self.assertTrue(contents.startswith(b"%PDF-"))
                    self.assertIn(b"FICTIONAL DEMONSTRATION ONLY", contents)
                    self.assertNotIn(kind.encode("ascii"), contents)

            original = (output / "training" / "proof-of-address" / "sample-01.pdf").read_bytes()
            second = subprocess.run(command, capture_output=True)
            self.assertNotEqual(0, second.returncode)
            self.assertEqual(original, (output / "training" / "proof-of-address" / "sample-01.pdf").read_bytes())


if __name__ == "__main__":
    unittest.main()
