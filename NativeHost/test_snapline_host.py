import importlib.util
import io
import json
from pathlib import Path
import struct
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("snapline_host", Path(__file__).with_name("snapline_host.py"))
host = importlib.util.module_from_spec(spec)
spec.loader.exec_module(host)


class SnaplineHostTests(unittest.TestCase):
    def test_valid_frame_writes_atomically(self):
        payload = {"title": "Docs", "url": "https://swift.org/docs?v=6"}
        encoded = json.dumps(payload).encode("utf-8")
        frame = struct.pack("=I", len(encoded)) + encoded
        decoded = host.read_message(io.BytesIO(frame))
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "Inbox"
            dest = host.write_to_inbox(decoded, inbox)
            self.assertEqual(dest.suffix, ".json")
            self.assertEqual(json.loads(dest.read_text(encoding="utf-8")), payload)

    def test_rejects_unsafe_payloads(self):
        with tempfile.TemporaryDirectory() as tmp:
            inbox = Path(tmp) / "Inbox"
            bad_cases = [
                {"title": "x", "url": "javascript:alert(1)"},
                {"title": "x", "url": "https://user:pass@example.com"},
                {"title": "x", "url": "https://example.com", "screenshot": "bm90LXBuZw=="},
                {"title": 42, "url": "https://example.com"},
            ]
            for case in bad_cases:
                with self.assertRaises(ValueError):
                    host.write_to_inbox(case, inbox)
            self.assertFalse(inbox.exists())

    def test_rejects_invalid_frame_lengths(self):
        for raw in [b"", struct.pack("=I", 0), struct.pack("=I", host.MAX_BYTES + 1), struct.pack("=I", 64) + b"{}"]:
            with self.assertRaises(ValueError):
                host.read_message(io.BytesIO(raw))


if __name__ == "__main__":
    unittest.main()
