import json, sys, tempfile, threading, time, unittest, urllib.error, urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent.parent / "station"))
import station as st


class StationTest(unittest.TestCase):
    def setUp(self):
        self.cfg = {"password": st.hash_password("correct horse battery"), "office": {"drives": []},
                    "firewalla": {"minimum_version": "1.984"}}
        self.s = st.Station(self.cfg, str(Path(tempfile.mkdtemp()) / "t.db"))
        self.srv = st.serve(self.s, "127.0.0.1", 0)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.srv.server_port}"
        self.cookie = None

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()

    def call(self, path, body=None, token=None, ctype="application/json"):
        h = {"Content-Type": ctype}
        if token:
            h["Authorization"] = "Bearer " + token
        if self.cookie:
            h["Cookie"] = self.cookie
        r = urllib.request.Request(self.base + path, None if body is None else json.dumps(body).encode(), h)
        try:
            with urllib.request.urlopen(r) as x:
                self.headers = x.headers
                return x.status, json.loads(x.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def login(self):
        self.assertEqual(self.call("/api/login", {"password": "correct horse battery"})[0], 200)
        self.assertIn("HttpOnly; SameSite=Strict", self.headers["Set-Cookie"])
        self.cookie = self.headers["Set-Cookie"].split(";")[0]

    def join(self, name="VM1"):
        code, r = self.call("/api/enroll", {"code": self.s.new_code(), "machine": name})
        self.assertEqual(code, 200)
        return r["system_token"], r["user_token"]

    def finding(self, **k):
        return dict(dict(id="x", area="lacerte", level="bad", title="T", detail="D", fix=None), **k)

    def test_everything_needs_a_sign_in(self):
        self.assertEqual(self.call("/api/state")[0], 401)
        for p in ("run-fix", "answer", "ignore", "add-computer", "remove-computer"):
            self.assertEqual(self.call("/api/" + p, {})[0], 401, p)
        for p in ("report", "poll", "ticket"):
            self.assertEqual(self.call("/api/" + p, {}, token="nope")[0], 401, p)
            self.assertEqual(self.call("/api/" + p, {}, token="")[0], 401, p)

    def test_wrong_passwords_lock_out(self):
        for _ in range(8):
            self.assertEqual(self.call("/api/login", {"password": "x"})[0], 403)
        self.assertEqual(self.call("/api/login", {"password": "correct horse battery"})[0], 429)

    def test_code_works_once(self):
        c = self.s.new_code()
        self.assertEqual(self.call("/api/enroll", {"code": c, "machine": "A"})[0], 200)
        self.assertEqual(self.call("/api/enroll", {"code": c, "machine": "B"})[0], 403)

    def test_only_known_fixes_can_be_sent(self):
        self.join(); self.login()
        self.assertEqual(self.call("/api/run-fix", {"machine": "VM1", "fix": "format c:"})[0], 400)
        self.assertEqual(self.call("/api/run-fix", {"machine": "NOPE", "fix": "map-drive"})[0], 404)

    def test_forms_from_other_sites_are_refused(self):
        self.login()
        self.assertEqual(self.call("/api/run-fix", {}, ctype="text/plain")[0], 415)

    def test_approve_and_result(self):
        sy, us = self.join(); self.login()
        self.call("/api/report", {"user": "a", "findings": [self.finding(id="lacerte-local-path", fix="lacerte-paths")]}, us)
        f = self.call("/api/state")[1]["machines"][0]["findings"][0]
        self.assertEqual((f["tier"], f["command"]), ("ask", None))
        for _ in range(2):   # pressing twice sends it once
            self.call("/api/run-fix", {"machine": "VM1", "fix": "lacerte-paths"})
        self.assertEqual(self.call("/api/poll", {}, sy)[1]["commands"], [])   # wrong half of the helper
        cmds = self.call("/api/poll", {}, us)[1]["commands"]
        self.assertEqual([c["fix"] for c in cmds], ["lacerte-paths"])
        self.assertEqual(self.call("/api/poll", {}, us)[1]["commands"], [])
        self.call("/api/report", {"findings": [], "fixes": [{"fix": "lacerte-paths", "ok": True, "command": cmds[0]["id"]}]}, us)
        s = self.call("/api/state")[1]
        self.assertEqual((s["machines"][0]["findings"], s["fixed_week"]), ([], 1))

    def test_old_approvals_expire(self):
        _, us = self.join()
        self.s.queue("VM1", "map-drive", "t")
        self.s.q("UPDATE commands SET created=?", time.time() - 5 * 3600)
        self.assertEqual(self.call("/api/poll", {}, us)[1]["commands"], [])

    def test_question_starts_safe_fix_but_not_risky_one(self):
        _, us = self.join()
        self.call("/api/report", {"findings": [self.finding(id="drive-lost:y", area="drive", fix="map-drive"),
                                               self.finding(id="lacerte-local-path", fix="lacerte-paths")]}, us)
        self.call("/api/ticket", {"text": "Lacerte says Y: is gone"}, us)
        self.assertEqual([c["fix"] for c in self.call("/api/poll", {}, us)[1]["commands"]], ["map-drive"])

    def test_numbers_are_removed(self):
        _, us = self.join(); self.login()
        self.call("/api/ticket", {"text": "client 123-45-6789 and 12-3456789 will not print"}, us)
        t = self.call("/api/state")[1]["tickets"][0]["text"]
        self.assertEqual(t, "client [number removed] and [number removed] will not print")

    def test_answer_reaches_only_that_computer(self):
        _, a = self.join("A"); _, b = self.join("B"); self.login()
        i = self.call("/api/ticket", {"text": "help"}, a)[1]["id"]
        self.call("/api/answer", {"id": i, "reply": "Restart it"})
        self.assertEqual(self.call(f"/api/ticket/{i}", token=a)[1]["reply"], "Restart it")
        self.assertEqual(self.call(f"/api/ticket/{i}", token=b)[0], 404)

    def test_shared_cause(self):
        self.login()
        for n in "AB":
            _, t = self.join(n)
            self.call("/api/report", {"findings": [self.finding(id="server-unreachable:srv", area="drive", title="Cannot reach srv")]}, t)
        self.assertEqual(self.call("/api/state")[1]["shared"], [{"title": "Cannot reach srv", "machines": ["A", "B"]}])

    def test_help_triggers_background_check(self):
        sy, us = self.join()
        self.call("/api/report", {"help_opened": True}, us)
        self.assertTrue(self.call("/api/poll", {}, sy)[1]["rescan"])
        self.assertFalse(self.call("/api/poll", {}, sy)[1]["rescan"])

    def test_hidden_problem_stays_hidden(self):
        _, us = self.join(); self.login()
        self.call("/api/ignore", {"machine": "VM1", "id": "x"})
        self.call("/api/report", {"findings": [self.finding()]}, us)
        self.assertTrue(self.call("/api/state")[1]["machines"][0]["findings"][0]["ignored"])
        self.assertEqual(self.s.q("SELECT * FROM notified"), [])

    def test_firewalla_versions(self):
        box = dict(gid="1", name="F", online=True, alarmCount=1, ruleCount=5)
        for v, bad in (("1.983", 1), ("1.984", 0), ("1.990", 0), ("1.9", 1), ("2.0", 0)):
            self.s.save_boxes([dict(box, version=v)])
            self.assertEqual(len(self.s.state()["firewalls"][0]["problems"]), bad, v)

    def test_local_model_only_suggests(self):
        class M(BaseHTTPRequestHandler):
            def do_POST(self):
                self.rfile.read(int(self.headers["Content-Length"]))
                d = json.dumps({"response": json.dumps({"fix": "map-drive", "note": "Drive dropped."})}).encode()
                self.send_response(200); self.end_headers(); self.wfile.write(d)
            def log_message(self, *a): pass
        m = HTTPServer(("127.0.0.1", 0), M)
        threading.Thread(target=m.serve_forever, daemon=True).start()
        self.join()
        self.cfg["ollama_url"] = f"http://127.0.0.1:{m.server_port}"
        self.s.q("INSERT INTO tickets(id,machine,text,state,note) VALUES(9,'VM1','x','open','')")
        self.s.think(9, "x", [])
        self.assertIn("Suggested fix: Reconnect the shared drive", self.s.one("SELECT note FROM tickets")["note"])
        self.assertEqual(self.s.q("SELECT * FROM commands"), [])
        m.shutdown(); m.server_close()


if __name__ == "__main__":
    unittest.main()
