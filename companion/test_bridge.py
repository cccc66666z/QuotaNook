import http.client
import json
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch

import bridge


class FakeRPC:
    def __init__(self, home):
        self.home = home

    def initialize(self):
        pass

    def close(self):
        pass

    def call(self, method, params):
        if method == "account/login/start":
            assert params == {"type": "chatgptDeviceCode"}
            return {"loginId": "test", "verificationUrl": bridge.DEVICE, "userCode": "EXAMPLE"}
        if method == "account/read":
            return {"account": {"type": "chatgpt", "planType": (self.home / "tier").read_text(),
                                "email": "private@example.org", "workspaceName": "Studio"}}
        if method == "account/rateLimits/read":
            return {"rateLimits": {"primary": {"usedPercent": 17, "windowDurationMins": 300},
                                   "secondary": {"usedPercent": 36, "windowDurationMins": 10080},
                                   "credits": {"private": "SECRET"}}}
        if method == "account/logout":
            assert params is None
            return {}
        raise AssertionError(method)

    def receive(self, deadline):
        (self.home / "tier").write_text(self.tier)
        return {"method": "account/login/completed", "params": {"loginId": "test", "success": True}}


class Tests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        context = patch.multiple(bridge, ROOT=Path(folder.name), token="test",
                                 profiles={}, pending={}, RPC=FakeRPC)
        context.start()
        self.addCleanup(context.stop)
        server = bridge.ThreadingHTTPServer(("127.0.0.1", 0), bridge.Handler)
        self.addCleanup(server.server_close)
        self.port = server.server_port
        threading.Thread(target=server.serve_forever, args=(0.01,), daemon=True).start()
        self.addCleanup(server.shutdown)

    def request(self, action, status=200, token="test", **body):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        self.addCleanup(conn.close)
        conn.request("POST", "/" + action, json.dumps(body), {"Authorization": "Bearer " + token})
        response = conn.getresponse()
        self.assertEqual(response.status, status)
        return json.loads(response.read())

    def login(self, space, tier, expected="ready"):
        FakeRPC.tier = tier
        reply = self.request("login", space=space)
        self.assertEqual(reply["code"], "EXAMPLE")
        uid = reply["id"]
        for _ in range(100):
            state = self.request("status", id=uid)["state"]
            if state != "pending":
                break
            time.sleep(0.01)
        self.assertEqual(state, expected)
        return uid

    def test_personal_and_work(self):
        personal = self.login("personal", "plus")
        work = self.login("work", "business")
        self.assertNotEqual(personal, work)
        for uid, tier in [(personal, "plus"), (work, "business")]:
            data = self.request("read", id=uid)
            self.assertEqual(data["plan"], tier)
            self.assertEqual([v["minutes"] for v in data["windows"]], [300, 10080])
            self.assertNotIn("SECRET", json.dumps(data))
            self.assertNotIn("private@example.org", json.dumps(data))
        self.request("logout", id=personal)
        self.assertEqual(self.request("profiles")["ids"], [work])
        self.request("read", status=404, id=personal)

    def test_mismatch_and_unknown(self):
        for tier in ["plus", "unknown"]:
            uid = self.login("work", tier, "mismatch")
            self.assertFalse((bridge.ROOT / uid).exists())
        self.assertEqual(self.request("profiles")["ids"], [])

    def test_reject_bad_auth_and_arbitrary_rpc(self):
        self.request("login", space="personal", status=401, token="bad")
        uid = self.login("work", "team")
        self.request("thread/start", status=404, id=uid)
        (bridge.ROOT / uid / "tier").write_text("plus")
        self.request("read", status=502, id=uid)

    def test_quota_schema(self):
        account = {"type": "chatgpt", "planType": "pro"}
        base = {"primary": {"usedPercent": 14}}
        limits = {"rateLimits": base, "rateLimitsByLimitId": {"codex": base, "extra": base}}
        result = bridge.snapshot(account, limits, "personal")
        self.assertEqual(len(result["windows"]), 2)
        self.assertIsNone(result["windows"][0]["minutes"])
        base["primary"]["usedPercent"] = 101
        with self.assertRaises(ValueError):
            bridge.snapshot(account, limits, "personal")
