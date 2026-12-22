#!/usr/bin/env python3
r"""
# Running `images_catching_proxy.py` with `llama-server` and KoboldAI Lite

1. **Start `llama-server` (Terminal 1):**
   ```bash
   ./llama-server -m /path/to/model.gguf --mmproj /path/to/mmproj.gguf --path /path/to/lite --port 9931
   ```
2. **Start this proxy (Terminal 2):**
   ```bash
   python3 images_catching_proxy.py
   ```
3. **Open KoboldAI Lite:** Go to `http://127.0.0.1:8080` (not `9931`) and set the API URL to `http://127.0.0.1:8080`.
4. **Check output:** Send an image and inspect `images_meta.json` and `./captured_images/`.
"""

import base64
import http.server
import itertools
import json
import pathlib
import struct
import threading
import urllib.error
import urllib.request

# --- Configuration ---
LISTEN_HOST = "127.0.0.1"
LISTEN_PORT = 8080

TARGET_HOST = "127.0.0.1"
TARGET_PORT = 9931
TARGET_URL = f"http://{TARGET_HOST}:{TARGET_PORT}"

OUTPUT_FILE = "images_meta.json"
IMAGE_DIR = pathlib.Path("captured_images")
SAVE_IMAGES = True
# ---------------------

_req_counter = itertools.count(1)
_counter_lock = threading.Lock()


def parse_image_info(raw: bytes) -> dict:
    # PNG
    if raw.startswith(b"\x89PNG\r\n\x1a\n") and len(raw) >= 24:
        width, height = struct.unpack(">II", raw[16:24])
        return {"format": "png", "ext": "png", "width": width, "height": height}

    # WebP (VP8X, VP8, VP8L)
    if raw.startswith(b"RIFF") and raw[8:12] == b"WEBP" and len(raw) >= 30:
        chunk_type = raw[12:16]
        if chunk_type == b"VP8X":
            width = int.from_bytes(raw[24:27], "little") + 1
            height = int.from_bytes(raw[27:30], "little") + 1
            return {"format": "webp", "ext": "webp", "width": width, "height": height}
        if chunk_type == b"VP8 ":
            width, height = struct.unpack("<HH", raw[26:30])
            return {"format": "webp", "ext": "webp", "width": width & 0x3FFF, "height": height & 0x3FFF}
        if chunk_type == b"VP8L" and len(raw) >= 25:
            bits = int.from_bytes(raw[21:25], "little")
            return {"format": "webp", "ext": "webp", "width": (bits & 0x3FFF) + 1, "height": ((bits >> 14) & 0x3FFF) + 1}

    # JPEG (walk segments safely past APP0/APP1 EXIF thumbnails to SOF0/SOF2)
    if raw.startswith(b"\xff\xd8"):
        pos = 2
        while pos + 9 <= len(raw):
            if raw[pos] != 0xFF:
                break
            marker = raw[pos + 1]
            if marker in (0xC0, 0xC1, 0xC2):
                _, height, width = struct.unpack(">BHH", raw[pos + 4 : pos + 9])
                return {"format": "jpeg", "ext": "jpg", "width": width, "height": height}
            if marker in (0xD8, 0xD9) or (0xD0 <= marker <= 0xD7):
                pos += 2
                continue
            seg_len = struct.unpack(">H", raw[pos + 2 : pos + 4])[0]
            pos += 2 + seg_len

    return {"format": "unknown", "ext": "bin"}


def extract_base64_images(node):
    if isinstance(node, str) and node.startswith("data:image/"):
        _, b64_part = node.split(",", 1)
        yield b64_part
    elif isinstance(node, dict):
        for value in node.values():
            yield from extract_base64_images(value)
    elif isinstance(node, list):
        for item in node:
            yield from extract_base64_images(item)


class SniffingProxyHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass  # Suppress noisy GET logs

    def _forward(self, body: bytes | None = None):
        url = f"{TARGET_URL}{self.path}"
        headers = {k: v for k, v in self.headers.items() if k.lower() != "host"}
        req = urllib.request.Request(url, data=body, headers=headers, method=self.command)

        try:
            with urllib.request.urlopen(req) as resp:
                self.send_response(resp.status)
                for k, v in resp.headers.items():
                    if k.lower() != "transfer-encoding":
                        self.send_header(k, v)
                self.end_headers()
                try:
                    while chunk := resp.read(4096):
                        self.wfile.write(chunk)
                        self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    pass  # Client aborted/disconnected mid-stream
        except urllib.error.HTTPError as err:
            self.send_response(err.code)
            for k, v in err.headers.items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(err.read())

    def do_GET(self):
        self._forward()

    def do_OPTIONS(self):
        self._forward()

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length) if length else b""

        if body:
            try:
                payload = json.loads(body)
                b64_list = list(extract_base64_images(payload))
                if b64_list:
                    with _counter_lock:
                        req_id = next(_req_counter)
                    if SAVE_IMAGES:
                        IMAGE_DIR.mkdir(parents=True, exist_ok=True)

                    images_meta = []
                    for img_idx, b64 in enumerate(b64_list, start=1):
                        raw = base64.b64decode(b64)
                        info = parse_image_info(raw)
                        ext = info.pop("ext")
                        entry = {"request": req_id, "index": img_idx, **info}

                        if SAVE_IMAGES:
                            out_path = IMAGE_DIR / f"req_{req_id:04d}_img_{img_idx:02d}.{ext}"
                            out_path.write_bytes(raw)
                            entry["file"] = str(out_path)

                        images_meta.append(entry)

                    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
                        json.dump(images_meta, f, indent=2)
                        f.write("\n")
                    print(f"[{self.path}] Saved {len(images_meta)} image(s): {images_meta}")
            except Exception as exc:
                print(f"[{self.path}] Parse warning: {exc}")

        self._forward(body=body)


if __name__ == "__main__":
    server = http.server.ThreadingHTTPServer((LISTEN_HOST, LISTEN_PORT), SniffingProxyHandler)
    print(f"Listening on http://{LISTEN_HOST}:{LISTEN_PORT} -> forwarding to {TARGET_URL}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nProxy stopped.")
        server.server_close()

