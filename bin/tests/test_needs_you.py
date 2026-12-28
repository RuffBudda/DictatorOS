import json
import os
import sqlite3
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[1] / "needs-you"
nd = SourceFileLoader("needs_you", str(SCRIPT)).load_module()
T3 = {"class": nd.T3_CLASS, "address": "0xa", "pid": 1, "focusHistoryID": 0}
TERM = {"class": "foot", "address": "0xb", "pid": 2, "focusHistoryID": 1}


class NeedsYou(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        nd.STATE = Path(tmp.name) / "state"
        nd.DB_FILE = f"{tmp.name}/t3.sqlite"
        self.db = sqlite3.connect(nd.DB_FILE)
        self.addCleanup(self.db.close)
        self.db.executescript("""
          CREATE TABLE orchestration_v2_projection_threads (thread_id, title, archived_at, deleted_at);
          CREATE TABLE orchestration_v2_projection_runtime_requests
            (runtime_request_id, thread_id, kind, status, created_at, payload_json);
          CREATE TABLE orchestration_v2_projection_turn_items (thread_id, node_id, type, payload_json);
          INSERT INTO orchestration_v2_projection_threads VALUES ('t', 'My  thread', NULL, NULL);""")
        self.wins = [T3, TERM]
        for name, value in (("windows", lambda: self.wins), ("own_cgroup", lambda: "0::/app.slice/foot.scope"),
                            ("own_window", lambda: "0xb")):
            p = mock.patch.object(nd, name, value)
            p.start()
            self.addCleanup(p.stop)

    def request(self, rid, kind="user_input", status="pending"):
        self.db.execute("INSERT INTO orchestration_v2_projection_runtime_requests VALUES (?,'t',?,?,?,?)",
                        (rid, kind, status, rid, json.dumps({"nodeId": "n" + rid})))
        self.db.commit()

    def event(self, name, **more):
        nd.hook({"hook_event_name": name, "session_id": "s1", "cwd": "/x/proj", **more})

    def test_t3_pending_question_and_approval(self):
        self.request("1"); self.request("2", "command"); self.request("3", status="resolved")
        self.db.execute("INSERT INTO orchestration_v2_projection_turn_items VALUES ('t','n1','user_input_request',?)",
                        (json.dumps({"questions": [{"question": "Which one?"}]}),))
        self.db.commit()
        self.assertEqual([(i["title"], i["message"]) for i in nd.current()],
                         [("My thread", "Which one?"), ("My thread", "Wants your approval")])
        self.wins = [TERM]
        self.assertEqual(nd.current(), [])

    def test_hook_adds_then_clears(self):
        for clear in sorted(nd.CLEARS):
            self.event("Notification", notification_type="permission_prompt", message="May I?")
            self.assertEqual([i["label"] for i in nd.current()], ["Claude PE"])
            self.event(clear)
            self.assertEqual(nd.current(), [])

    def test_work_account_and_ignored_events(self):
        with mock.patch.dict(os.environ, CLAUDE_CONFIG_DIR="/home/x/.claude_work"):
            self.event("Notification", notification_type="permission_prompt")
        self.assertEqual(nd.current()[0]["label"], "Claude WO")
        self.event("Stop")
        self.event("Notification", notification_type="auth_success")
        with mock.patch.object(nd, "own_cgroup", lambda: "0::/app-t3code-agents.slice/x.scope"):
            self.event("Notification", notification_type="permission_prompt")
        self.assertEqual(nd.current(), [])

    def test_idle_clears_when_looked_at_permission_does_not(self):
        looking = [{**TERM, "focusHistoryID": 0}]
        for kind, left in (("idle_prompt", 0), ("permission_prompt", 1)):
            self.wins = [T3, TERM]
            self.event("Notification", notification_type=kind)
            self.assertEqual(len(nd.current()), 1)
            self.wins = looking
            self.assertEqual(len(nd.current()), left)
        self.wins = [T3]  # its window was closed
        self.assertEqual(nd.current(), [])

    def test_notifies_once_and_dismiss_hides_only_what_was_there(self):
        self.event("Notification", notification_type="permission_prompt")
        with mock.patch.object(nd.subprocess, "Popen") as popen:
            nd.notify(nd.current()); nd.notify(nd.current())
            self.assertEqual(popen.call_count, 1)
        nd.main(["dismiss"])
        self.assertEqual(nd.current(), [])
        self.event("Notification", notification_type="permission_prompt")
        self.assertEqual(len(nd.current()), 1)


if __name__ == "__main__":
    unittest.main()
