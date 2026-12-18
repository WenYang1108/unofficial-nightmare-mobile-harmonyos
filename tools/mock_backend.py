#!/usr/bin/env python3
"""
A tiny stand-in for the Nightmare Android app's HTTP API (MiniHttp), for testing the
HarmonyOS port's "backend mode" without a Snapdragon device.

It implements the subset the HarmonyOS client uses, reconstructed from the 1.6.369
APK (see docs/api-contract.md):

    GET  /info                     -> {"app":"nightmare","version":"...","api":1,"busy":false}
    GET  /models                   -> {"items":[...]}
    GET  /flows                    -> {"current":"demo","recipes":[...],"saved":[{"id":"saved:mock"}]}
    GET  /flows/<id>               -> {"wf":<format-2 flow document>,"types":{},"nodes":[]}
    POST /run                      -> text/event-stream: start / results / done
    GET  /results/<runId>/<file>   -> image/png bytes
    OPTIONS *                      -> 204 + CORS headers

Auth: `Authorization: Bearer <token>` (default token: testtoken). Wrong token -> 401
with the same body the real app sends.

The "generated image" is a placeholder PNG (pure stdlib, no Pillow): this mock proves
the transport works, it does not run any model.

Usage:
    python tools/mock_backend.py --port 8788 --token testtoken

Then in the HarmonyOS app: Settings -> host = this PC's LAN IP, port = 8788,
token = testtoken, "test connection", enable backend mode, Run.

Windows note: ports 8692-8791 are often inside a reserved dynamic range
(`netsh interface ipv4 show excludedportrange protocol=tcp`); if binding fails with
WinError 10013 / permission denied, pick another port such as 33018.
"""

import argparse
import json
import os
import struct
import sys
import time
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

RUN_ID = "mockrun"
HERE = os.path.dirname(os.path.abspath(__file__))

FLOW = {
    "format": 2,
    "version": 10369,
    "nodes": [
        {"id": "p1", "type": "core.prompt", "x": 40, "y": 60, "w": 210,
         "prompt": "a lovely cat holding a sign that says Nightmare", "negative": "", "lines": {}},
        {"id": "o1", "type": "core.output", "x": 600, "y": 60, "w": 210, "lines": {"image": "p1"}},
    ],
    "requires": [],
    "view": {"scale": 1, "zoomLock": False, "panLock": False},
}


def png_bytes(width, height, seed):
    """Minimal RGB PNG encoder (stdlib only)."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)  # filter type: none
        for x in range(width):
            r = (seed * 53 + x * 120 // width) % 256
            g = (seed * 29 + y * 160 // height) % 256
            b = (seed * 71 + (x + y) * 60 // (width + height)) % 256
            rows += bytes((r, g, b))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")


class Handler(BaseHTTPRequestHandler):
    server_version = "NightmareMock/1.0"
    protocol_version = "HTTP/1.1"

    # -- helpers ------------------------------------------------------------
    def _log(self, msg):
        if not self.server.quiet:
            print(f"[mock] {msg}", flush=True)

    def _authorized(self):
        raw = self.headers.get("Authorization", "")
        parts = raw.strip().split(None, 1)
        if len(parts) == 2 and parts[0].lower() == "bearer" and parts[1] == self.server.token:
            return True
        # very small Basic shim: accept base64(token) or base64(user:token)
        if len(parts) == 2 and parts[0].lower() == "basic":
            import base64
            try:
                decoded = base64.b64decode(parts[1]).decode("utf-8", "replace")
            except Exception:
                return False
            return decoded == self.server.token or decoded.endswith(":" + self.server.token)
        return False

    def _json(self, obj, code=200):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _unauthorized(self):
        self._json({"error": "a token is needed. Settings → API on the phone"}, 401)

    def _cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")

    # -- routes --------------------------------------------------------------
    def do_OPTIONS(self):
        self.send_response(204)
        self._cors()
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/":
            self._json({"app": "nightmare-mock", "hint": "GET /info (Bearer token) · POST /run · docs/后端接入指南.md"})
            return
        if not self._authorized():
            self._unauthorized()
            return
        self._log(f"GET {path}")
        port = self.server.server_port
        base = f"http://{self.server.public_host}:{port}"

        if path == "/info":
            self._json({"app": "nightmare", "version": "1.6.369-mock", "api": 1, "busy": False})
        elif path == "/models":
            self._json({"items": [
                {"id": "mock-sd15", "label": "Mock SD 1.5 (placeholder)", "dit": False, "native": False,
                 "steps": 20, "cfg": 7, "scheduler": "euler"}
            ]})
        elif path == "/flows":
            self._json({
                "current": "demo",
                "recipes": [{"id": "txt2img", "label": "Text to image", "about": "mock recipe",
                             "uses_checkpoint": True, "families": ["SD 1.5 Swap"], "runs_here": False}],
                "saved": [{"id": "saved:mock"}],
            })
        elif path.startswith("/flows/"):
            fid = path[len("/flows/"):]
            if fid in ("demo", "current", "txt2img", "saved:mock"):
                self._json({"wf": FLOW, "types": {}, "nodes": []})
            else:
                self._json({"error": f'no flow "{fid}". List_flows / GET /flows names them'}, 404)
        elif path.startswith("/results/"):
            name = os.path.basename(path)
            fp = os.path.join(self.server.result_dir, name)
            if os.path.exists(fp):
                data = open(fp, "rb").read()
                self.send_response(200)
                self.send_header("Content-Type", "image/png")
                self.send_header("Content-Length", str(len(data)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(data)
            else:
                self._json({"error": "no such result"}, 404)
        elif path == "/sdapi/v1/sd-models":
            self._json([{"model_name": "mock-sd15", "hash": None, "sha256": None, "filename": "mock.safetensors"}])
        elif path == "/sdapi/v1/progress":
            self._json({"progress": 0.0, "eta_relative": 0.0, "state": {}, "current_image": None})
        else:
            self._json({"error": "no such endpoint: " + path}, 404)

    def do_POST(self):
        path = self.path.split("?", 1)[0]
        if not self._authorized():
            self._unauthorized()
            return
        length = int(self.headers.get("Content-Length", "0") or "0")
        body = self.rfile.read(length).decode("utf-8", "replace")
        self._log(f"POST {path} ({len(body)} B)")
        if path != "/run":
            self._json({"error": "no such endpoint: " + path}, 404)
            return
        try:
            req = json.loads(body) if body else {}
        except Exception:
            req = {}
        if req.get("stream") is True:
            self._log("note: streaming requested; mock always sends the whole SSE body")
        port = self.server.server_port
        base = f"http://{self.server.public_host}:{port}"

        def frame(event, data):
            return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n".encode("utf-8")

        # result images (generated once per run)
        names = []
        for i in range(2):
            name = f"{RUN_ID}_{i}.png"
            fp = os.path.join(self.server.result_dir, name)
            if not os.path.exists(fp):
                open(fp, "wb").write(png_bytes(640, 640, seed=i + 3))
            names.append(name)

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(frame("start", {"run": RUN_ID, "mock": True}))
        self.wfile.flush()
        time.sleep(0.4)
        items = [{"url": f"/results/{RUN_ID}/{n}", "w": 640, "h": 640, "kind": "image", "node": "o1"} for n in names]
        self.wfile.write(frame("results", {"items": items, "base": base}))
        self.wfile.flush()
        time.sleep(0.15)
        self.wfile.write(frame("done", {"ok": True}))
        self.wfile.flush()
        self.close_connection = True


def main():
    ap = argparse.ArgumentParser(description="Mock of Nightmare's HTTP API for the HarmonyOS port")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8788)
    ap.add_argument("--token", default="testtoken")
    ap.add_argument("--public-host", default="", help="IP the tablet should use to reach this mock (default: auto)")
    ap.add_argument("--out", default=os.path.join(HERE, "mock-results"), help="where fake result PNGs are written")
    ap.add_argument("--quiet", action="store_true")
    args = ap.parse_args()

    os.makedirs(args.out, exist_ok=True)
    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    srv.token = args.token
    srv.quiet = args.quiet
    srv.result_dir = args.out
    if args.public_host:
        srv.public_host = args.public_host
    else:
        import socket
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            s.connect(("8.8.8.8", 80))
            srv.public_host = s.getsockname()[0]
        except Exception:
            srv.public_host = "127.0.0.1"
        finally:
            s.close()

    base = f"http://{srv.public_host}:{args.port}"
    print("Nightmare mock backend listening on", f"{args.host}:{args.port}", flush=True)
    print("  token         :", args.token, flush=True)
    print("  HarmonyOS 设置: 地址 =", srv.public_host, " 端口 =", args.port, " Token =", args.token, flush=True)
    print("  self-test     :", flush=True)
    print(f'    curl -s -H "Authorization: Bearer {args.token}" {base}/info', flush=True)
    print(f'    curl -s -H "Authorization: Bearer {args.token}" -H "Content-Type: application/json" \\', flush=True)
    print(f'      -d \'{{"graph":"{{}}","prompt":"a cat","stream":false}}\' {base}/run', flush=True)
    print("  result PNGs   :", args.out, flush=True)
    print("  Ctrl+C to stop. Note: pure mock — it does not run any model.", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        print("\nbye", flush=True)


if __name__ == "__main__":
    main()
