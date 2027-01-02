"""Loopback-only QuotaNook companion. Put a private HTTPS proxy in front."""
import hmac
import json
import os
import queue
import secrets
import shutil
import subprocess
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path.home() / ".quotanook"
PERSONAL = {"free", "go", "plus", "pro", "prolite", "promax"}
WORK = {"team", "business", "ent26", "enterprise", "edu", "edu_plus", "edu_pro",
        "sci", "sci_plus", "enterprise_cbp_automation", "enterprise_cbp_usage_based",
        "self_serve_business_prolite", "self_serve_business_usage_based"}
DEVICE = "https://auth.openai.com/codex/device"
lock = threading.Lock()
pending = {}
profiles = {}
token = None


class RPC:
    def __init__(self, home):
        env = {k: os.environ[k] for k in ("PATH", "HOME", "LANG", "SYSTEMROOT") if k in os.environ}
        env["CODEX_HOME"] = str(home)
        self.process = subprocess.Popen(
            ["codex", "app-server", "-c", 'cli_auth_credentials_store="file"'],
            cwd=home, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, encoding="utf8")
        self.events = queue.Queue()
        self.counter = 0
        threading.Thread(target=self.reader, daemon=True).start()

    def reader(self):
        try:
            for line in self.process.stdout:
                self.events.put(json.loads(line))
        finally:
            self.events.put(None)

    def receive(self, deadline):
        event = self.events.get(timeout=max(0, deadline - time.monotonic()))
        if event is None:
            raise RuntimeError("Codex stopped")
        return event

    def send(self, message):
        self.process.stdin.write(json.dumps(message) + "\n")
        self.process.stdin.flush()

    def call(self, method, params):
        self.counter += 1
        self.send(dict(id=self.counter, method=method, params=params))
        deadline = time.monotonic() + 25
        while True:
            event = self.receive(deadline)
            if event.get("id") == self.counter:
                return event["result"]

    def initialize(self):
        self.call("initialize", {"clientInfo": {"name": "quotanook", "version": "1.1.0"}})
        self.send({"method": "initialized"})

    def close(self):
        self.process.terminate()
        try:
            self.process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()
        self.process.stdin.close()
        self.process.stdout.close()


def snapshot(account, limits, space):
    plan = account["planType"]
    allowed = {"personal": PERSONAL, "work": WORK}[space]
    if account["type"] != "chatgpt" or plan not in allowed:
        raise ValueError("workspace")
    base = limits["rateLimits"]
    if base.get("planType") not in (None, plan):
        raise ValueError("inconsistent plan")
    buckets = dict(limits.get("rateLimitsByLimitId") or {})
    buckets.setdefault(base.get("limitId") or "codex", base)
    windows = []
    for key, bucket in sorted(buckets.items()):
        for slot in ("primary", "secondary"):
            value = bucket.get(slot)
            if not value:
                continue
            used = value["usedPercent"]
            minutes = value.get("windowDurationMins")
            reset = value.get("resetsAt")
            if type(used) is not int or not 0 <= used <= 100:
                raise ValueError("invalid percentage")
            if minutes is not None and (type(minutes) is not int or minutes <= 0):
                raise ValueError("invalid duration")
            if reset is not None and (type(reset) is not int or reset <= 0):
                raise ValueError("invalid reset")
            windows.append(dict(bucket=key, slot=slot, minutes=minutes, used=used, reset=reset))
    return dict(plan=plan, workspace=account.get("workspaceName"), windows=windows,
                space=space, timestamp=int(time.time()))


def account_for(rpc, space):
    account = rpc.call("account/read", {"refreshToken": False})["account"]
    if not account or account["type"] != "chatgpt":
        raise ValueError("login")
    if account["planType"] not in {"personal": PERSONAL, "work": WORK}[space]:
        raise ValueError("workspace")
    return account


def authorize(uid, space, reply):
    home = ROOT / uid
    rpc = None
    result = "failed"
    try:
        home.mkdir(mode=0o700)
        rpc = RPC(home)
        rpc.initialize()
        data = rpc.call("account/login/start", {"type": "chatgptDeviceCode"})
        if data["verificationUrl"].rstrip("/") != DEVICE:
            raise ValueError("unexpected verification URL")
        reply.put({"id": uid, "code": data["userCode"]})
        deadline = time.monotonic() + 900
        while time.monotonic() < deadline:
            event = rpc.receive(deadline)
            if event.get("method") != "account/login/completed":
                continue
            params = event["params"]
            if params["loginId"] != data["loginId"]:
                continue
            if not params["success"]:
                break
            try:
                account_for(rpc, space)
            except ValueError:
                result = "mismatch"
                rpc.call("account/logout", None)
                break
            (home / "space").write_text(space)
            result = "ready"
            break
    except Exception:
        reply.put(None)
    finally:
        if rpc:
            rpc.close()
        with lock:
            if result == "ready":
                profiles[uid] = threading.Lock()
            else:
                shutil.rmtree(home, ignore_errors=True)
            pending[uid] = result


def route(path, payload):
    if path == "/login":
        space = payload["space"]
        if space not in ("personal", "work"):
            raise ValueError()
        uid = str(uuid.uuid4())
        reply = queue.Queue()
        with lock:
            if "pending" in pending.values():
                return 409, {}
            pending.clear()
            pending[uid] = "pending"
        threading.Thread(target=authorize, args=(uid, space, reply), daemon=True).start()
        data = reply.get(timeout=55)
        return (200, data) if data else (502, {})
    with lock:
        if path == "/profiles":
            return 200, {"ids": list(profiles)}
        uid = str(uuid.UUID(payload["id"]))
        if path == "/status":
            return 200, {"state": pending.get(uid, "failed")}
        guard = profiles.get(uid)
    if not guard or path not in ("/read", "/logout"):
        return 404, {}
    with guard:
        home = ROOT / uid
        space = (home / "space").read_text()
        rpc = RPC(home)
        try:
            rpc.initialize()
            if path == "/logout":
                rpc.call("account/logout", None)
                shutil.rmtree(home)
                with lock:
                    profiles.pop(uid, None)
                return 200, {}
            account = account_for(rpc, space)
            limits = rpc.call("account/rateLimits/read", {})
            return 200, snapshot(account, limits, space)
        finally:
            rpc.close()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        self.connection.settimeout(10)
        try:
            if not hmac.compare_digest(self.headers.get("Authorization", ""), "Bearer " + token):
                status, body = 401, {}
            else:
                length = int(self.headers["Content-Length"])
                if not 0 < length <= 1024:
                    raise ValueError()
                status, body = route(self.path, json.loads(self.rfile.read(length)))
        except Exception:
            status, body = 502, {}
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    os.umask(0o077)
    ROOT.mkdir(mode=0o700, exist_ok=True)
    key = ROOT / "pairing"
    if not key.exists():
        key.write_text(secrets.token_urlsafe(32))
    token = key.read_text().strip()
    if len(token) < 40:
        raise SystemExit("Invalid pairing file")
    for marker in ROOT.glob("*/space"):
        uid = marker.parent.name
        if str(uuid.UUID(uid)) == uid and marker.read_text() in ("personal", "work"):
            profiles[uid] = threading.Lock()
    print("Listening on 127.0.0.1:8789. Pairing key file:", key, flush=True)
    ThreadingHTTPServer(("127.0.0.1", 8789), Handler).serve_forever()
