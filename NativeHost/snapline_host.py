#!/usr/bin/python3
"""Snapline Chrome Native Messaging host (stdio, zero network, atomic queue)."""
import base64
import json
import os
from pathlib import Path
import struct
import sys
import time
from urllib.parse import urlsplit
import uuid

MAX_BYTES = 16 * 1024 * 1024
ALLOWED_EXTENSION_ID = "ahkgcekpbdbdkgmkfefnlpacglodpiji"
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


def read_bytes(stream, count: int) -> bytes:
    buf = bytearray()
    while len(buf) < count:
        chunk = stream.read(count - len(buf))
        if not chunk:
            raise ValueError("Truncated native message stream")
        buf.extend(chunk)
    return bytes(buf)


def read_message(stream) -> dict:
    length = struct.unpack("=I", read_bytes(stream, 4))[0]
    if length <= 0 or length > MAX_BYTES:
        raise ValueError("Message size out of allowed bounds")
    return json.loads(read_bytes(stream, length).decode("utf-8"))


def sanitize_capture(payload: dict) -> dict:
    if not isinstance(payload, dict):
        raise ValueError("Capture payload must be a JSON object")
    url = payload.get("url")
    if not isinstance(url, str) or len(url) > 65536 or any(ch.isspace() for ch in url):
        raise ValueError("Invalid URL")
    parsed = urlsplit(url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError("Only credential-free http/https URLs are accepted")
    title = payload.get("title", parsed.hostname)
    if not isinstance(title, str):
        raise ValueError("Title must be a string")

    entry = {"url": url, "title": title[:1000] or parsed.hostname}
    screenshot = payload.get("screenshot")
    if screenshot is not None:
        if not isinstance(screenshot, str):
            raise ValueError("Screenshot must be base64 text")
        raw = base64.b64decode(screenshot, validate=True)
        if not raw.startswith(PNG_SIGNATURE):
            raise ValueError("Screenshot must be a valid PNG")
        entry["screenshot"] = screenshot
    return entry


def write_to_inbox(payload: dict, inbox: Path) -> Path:
    entry = sanitize_capture(payload)
    inbox.mkdir(parents=True, exist_ok=True)
    name = f"{time.time_ns()}-{uuid.uuid4().hex}.json"
    tmp = inbox / f".{name}.tmp"
    dest = inbox / name
    try:
        with tmp.open("x", encoding="utf-8") as handle:
            json.dump(entry, handle, ensure_ascii=False)
        os.chmod(tmp, 0o600)
        os.replace(tmp, dest)
        return dest
    finally:
        if tmp.exists():
            tmp.unlink()


def main() -> None:
    try:
        expected_origin = f"chrome-extension://{ALLOWED_EXTENSION_ID}/"
        if len(sys.argv) < 2 or sys.argv[1] != expected_origin:
            raise ValueError("Unauthorized caller origin")
        message = read_message(sys.stdin.buffer)
        inbox = Path(__file__).resolve().parent.parent / "Inbox"
        write_to_inbox(message, inbox)
        response = {"ok": True}
    except Exception as error:
        response = {"ok": False, "error": str(error)}
    raw = json.dumps(response, ensure_ascii=False).encode("utf-8")
    sys.stdout.buffer.write(struct.pack("=I", len(raw)) + raw)
    sys.stdout.buffer.flush()


if __name__ == "__main__":
    main()
