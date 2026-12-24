#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2025-2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
"""Local web wizard for the Oligarchy Docker image builder (standard library only).

Serves ui.html and a small JSON API on port 8787. Inside the container it binds
0.0.0.0; docker-compose.yml publishes it as 127.0.0.1:8787 on the host only.

  GET  /                 the wizard
  GET  /api/health       {"ok": true}
  GET  /api/preflight    preflight.sh --json, plus the source description
  GET  /api/defaults     default image.json and the profile list
  GET  /api/config       saved /config/image.json (or defaults)
  POST /api/preview      validate + generated local.nix + Nix command
  POST /api/build        validate, save /config/image.json, start a build
  GET  /api/status       state of the current/last build
  GET  /api/logs?since=N log lines from index N
  GET  /api/logs/stream  Server-Sent Events stream of the build log
  POST /api/cancel       stop the running build
  GET  /api/outputs      finished .iso files in /out
  GET  /download/<name>  download an .iso, .iso.sha256 or .json from /out
"""

import json
import os
import signal
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import builder  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
PREFLIGHT = os.path.join(HERE, "preflight.sh")
MAX_BODY = 256 * 1024
MAX_LOG_LINES = 20000


class BuildJob:
    def __init__(self):
        self.lock = threading.Lock()
        self.state = "idle"  # idle | running | succeeded | failed | cancelled
        self.lines = []
        self.proc = None
        self.started = None
        self.finished = None
        self.result = None
        self.error = None
        self.name = None
        self.cancel_requested = False

    def log(self, line):
        with self.lock:
            self.lines.append(line)
            if len(self.lines) > MAX_LOG_LINES:
                del self.lines[: len(self.lines) - MAX_LOG_LINES]

    def snapshot(self):
        with self.lock:
            return {
                "state": self.state,
                "name": self.name,
                "started": self.started,
                "finished": self.finished,
                "result": self.result,
                "error": self.error,
                "logLines": len(self.lines),
            }

    def logs_since(self, since):
        with self.lock:
            since = max(0, min(since, len(self.lines)))
            return {"since": since, "next": len(self.lines), "lines": self.lines[since:], "state": self.state}

    def start(self, cfg):
        with self.lock:
            if self.state == "running":
                return False
            self.state = "running"
            self.lines = []
            self.started = time.time()
            self.finished = None
            self.result = None
            self.error = None
            self.name = builder.image_name(cfg)
            self.cancel_requested = False
        threading.Thread(target=self._run, args=(cfg,), daemon=True).start()
        return True

    def _runner(self, cmd, log):
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                             errors="replace", start_new_session=True)
        with self.lock:
            self.proc = p
            cancelled = self.cancel_requested
        if cancelled:
            self._kill(p)
        for line in p.stdout:
            log(line.rstrip("\n"))
        rc = p.wait()
        with self.lock:
            self.proc = None
        return rc

    @staticmethod
    def _kill(p):
        try:
            os.killpg(p.pid, signal.SIGTERM)
        except (ProcessLookupError, PermissionError):
            pass

    def _run(self, cfg):
        try:
            res = builder.build(cfg, log=self.log, runner=self._runner)
            with self.lock:
                self.state = "cancelled" if self.cancel_requested else "succeeded"
                self.result = res
        except Exception as e:  # reported to the UI, never crashes the server
            with self.lock:
                self.state = "cancelled" if self.cancel_requested else "failed"
                self.error = str(e)
            self.log("error: " + str(e))
        finally:
            with self.lock:
                self.finished = time.time()

    def cancel(self):
        with self.lock:
            if self.state != "running":
                return False
            self.cancel_requested = True
            p = self.proc
        self.log("cancel requested")
        if p is not None:
            self._kill(p)
        return True


JOB = BuildJob()


def run_preflight():
    try:
        p = subprocess.run(["bash", PREFLIGHT, "--json"], capture_output=True, text=True, timeout=30)
        data = json.loads(p.stdout)
    except Exception as e:
        data = {"status": "error", "checks": [{"id": "preflight", "name": "Preflight", "status": "error",
                                               "message": f"preflight.sh failed: {e}"}]}
    data["source"] = builder.repo_status()
    return data


def saved_config():
    path = os.path.join(builder.CONFIG_DIR, "image.json")
    if os.path.isfile(path):
        try:
            return builder.public_config(builder.load_config(path)), None
        except builder.ConfigError as e:
            return dict(builder.DEFAULTS), e.errors
    return dict(builder.DEFAULTS), None


class Handler(BaseHTTPRequestHandler):
    server_version = "OligarchyImageBuilder/1"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        if os.environ.get("OLIGARCHY_HTTP_LOG"):
            super().log_message(fmt, *args)

    # ── helpers ──
    def send_json(self, obj, status=200):
        body = json.dumps(obj).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            n = 0
        if n <= 0:
            return {}
        if n > MAX_BODY:
            raise builder.ConfigError(["request body too large"])
        raw = self.rfile.read(n)
        try:
            return json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as e:
            raise builder.ConfigError([f"request body is not valid JSON: {e}"])

    def local_request_ok(self):
        # Only browsers on this machine may use the API (defence against DNS
        # rebinding); the port is published on 127.0.0.1 only anyway.
        host = (self.headers.get("Host") or "").rsplit(":", 1)[0].strip("[]").lower()
        if host not in ("127.0.0.1", "localhost", "::1", ""):
            return False
        origin = self.headers.get("Origin")
        if origin:
            oh = (urlparse(origin).hostname or "").lower()
            if oh not in ("127.0.0.1", "localhost", "::1"):
                return False
        return True

    # ── routes ──
    def do_GET(self):
        if not self.local_request_ok():
            return self.send_json({"error": "forbidden host"}, 403)
        u = urlparse(self.path)
        path = u.path
        q = parse_qs(u.query)
        if path in ("/", "/index.html"):
            try:
                with open(os.path.join(HERE, "ui.html"), "rb") as f:
                    body = f.read()
            except OSError:
                return self.send_json({"error": "ui.html missing"}, 500)
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            return self.wfile.write(body)
        if path == "/api/health":
            return self.send_json({"ok": True, "service": "oligarchy-image-builder"})
        if path == "/api/preflight":
            return self.send_json(run_preflight())
        if path == "/api/defaults":
            return self.send_json({"defaults": builder.DEFAULTS, "profiles": builder.PROFILES})
        if path == "/api/config":
            cfg, errs = saved_config()
            return self.send_json({"config": cfg, "savedErrors": errs})
        if path == "/api/status":
            return self.send_json(JOB.snapshot())
        if path == "/api/logs":
            try:
                since = int((q.get("since") or ["0"])[0])
            except ValueError:
                since = 0
            return self.send_json(JOB.logs_since(since))
        if path == "/api/logs/stream":
            return self.stream_logs()
        if path == "/api/outputs":
            return self.send_json({"outputs": builder.list_outputs()})
        if path.startswith("/download/"):
            return self.download(unquote(path[len("/download/"):]))
        return self.send_json({"error": "not found"}, 404)

    def do_POST(self):
        if not self.local_request_ok():
            return self.send_json({"error": "forbidden host"}, 403)
        path = urlparse(self.path).path
        try:
            if path == "/api/cancel":
                return self.send_json({"cancelled": JOB.cancel(), **JOB.snapshot()})
            body = self.read_json()
            if path == "/api/preview":
                cfg = builder.validate(body)
                return self.send_json({"ok": True, **builder.preview(cfg, builder.repo_status()["description"])})
            if path == "/api/build":
                cfg = builder.validate(body)
                if JOB.snapshot()["state"] == "running":
                    return self.send_json({"ok": False, "errors": ["a build is already running"]}, 409)
                try:
                    os.makedirs(builder.CONFIG_DIR, exist_ok=True)
                    with open(os.path.join(builder.CONFIG_DIR, "image.json"), "w") as f:
                        json.dump(builder.public_config(cfg), f, indent=2)
                        f.write("\n")
                except OSError:
                    pass  # /config not writable: the build still runs
                if not JOB.start(cfg):
                    return self.send_json({"ok": False, "errors": ["a build is already running"]}, 409)
                return self.send_json({"ok": True, "warnings": cfg.get("_warnings", []), **JOB.snapshot()}, 202)
        except builder.ConfigError as e:
            return self.send_json({"ok": False, "errors": e.errors}, 400)
        return self.send_json({"error": "not found"}, 404)

    def stream_logs(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        sent = 0
        try:
            while True:
                chunk = JOB.logs_since(sent)
                for line in chunk["lines"]:
                    self.wfile.write(b"data: " + json.dumps(line).encode() + b"\n\n")
                sent = chunk["next"]
                if chunk["state"] != "running" and not chunk["lines"]:
                    self.wfile.write(b"event: done\ndata: " + json.dumps(JOB.snapshot()).encode() + b"\n\n")
                    self.wfile.flush()
                    return
                self.wfile.write(b": keepalive\n\n")
                self.wfile.flush()
                time.sleep(1)
        except (BrokenPipeError, ConnectionResetError):
            return

    def download(self, name):
        if "/" in name or "\\" in name or name.startswith(".") or not name.endswith((".iso", ".iso.sha256", ".json")):
            return self.send_json({"error": "not found"}, 404)
        p = os.path.join(builder.OUT_DIR, name)
        if not os.path.isfile(p):
            return self.send_json({"error": "not found"}, 404)
        size = os.path.getsize(p)
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(size))
        self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.end_headers()
        with open(p, "rb") as f:
            while True:
                chunk = f.read(1 << 20)
                if not chunk:
                    break
                self.wfile.write(chunk)


def make_server(host="0.0.0.0", port=8787):
    return ThreadingHTTPServer((host, port), Handler)


def main():
    host = os.environ.get("OLIGARCHY_BIND", "0.0.0.0")
    port = int(os.environ.get("OLIGARCHY_PORT", "8787"))
    srv = make_server(host, port)
    print(f"Oligarchy image builder wizard listening on {host}:{port}", flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
