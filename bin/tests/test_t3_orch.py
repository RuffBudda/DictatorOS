import importlib.machinery, importlib.util, json, os, sqlite3, subprocess, sys, tempfile, unittest
from datetime import datetime, timedelta, timezone

_path = os.path.join(os.path.dirname(__file__), "..", "t3-orch")
_loader = importlib.machinery.SourceFileLoader("t3_orch", _path)
_spec = importlib.util.spec_from_loader("t3_orch", _loader)
o = importlib.util.module_from_spec(_spec)
_loader.exec_module(o)

NOW = datetime(2026, 12, 10, 12, 0, tzinfo=timezone.utc)


def iso(hours_ago):
    return (NOW - timedelta(hours=hours_ago)).strftime("%Y-%m-%dT%H:%M:%S.000Z")


class Db:
    def __init__(self, path):
        self.con = sqlite3.connect(path)
        self.con.execute("""CREATE TABLE orchestration_v2_projection_threads (
            thread_id TEXT PRIMARY KEY, project_id TEXT, title TEXT, updated_at TEXT,
            archived_at TEXT, deleted_at TEXT, payload_json TEXT)""")
        self.con.execute("""CREATE TABLE orchestration_v2_projection_runs (
            run_id TEXT PRIMARY KEY, thread_id TEXT, ordinal INTEGER, status TEXT,
            requested_at TEXT, completed_at TEXT, payload_json TEXT)""")
        self.n = 0

    def thread(self, tid, title="T", parent=None, hours_ago=1, model="claude-opus-5-5",
               archived=False, rel="subagent"):
        lineage = {"parentThreadId": parent, "relationshipToParent": rel if parent else None}
        payload = {"lineage": lineage, "modelSelection": {"model": model}}
        self.con.execute("INSERT INTO orchestration_v2_projection_threads VALUES (?,?,?,?,?,?,?)",
                         (tid, "p", title, iso(hours_ago), iso(0) if archived else None, None,
                          json.dumps(payload)))

    def run(self, tid, status, ordinal=1, model=None, hours_ago=1):
        self.n += 1
        payload = {"modelSelection": {"model": model}} if model else {}
        self.con.execute("INSERT INTO orchestration_v2_projection_runs VALUES (?,?,?,?,?,?,?)",
                         (f"r{self.n}", tid, ordinal, status, iso(hours_ago), None, json.dumps(payload)))

    def close(self):
        self.con.commit()
        self.con.close()


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.tmp.name, "state.sqlite")
        self.db = Db(self.path)

    def tearDown(self):
        self.tmp.cleanup()

    def load(self, hours=24):
        self.db.close()
        return o.load(self.path, hours, NOW)


class Tree(Base):
    def test_nesting_with_grandchild(self):
        self.db.thread("root", "Root")
        self.db.thread("c1", "Child", parent="root")
        self.db.thread("g1", "Grandchild", parent="c1")
        out = self.load()
        self.assertEqual([r["id"] for r in out["roots"]], ["root"])
        child = out["roots"][0]["children"][0]
        self.assertEqual(child["id"], "c1")
        self.assertEqual(child["children"][0]["id"], "g1")

    def test_latest_run_wins_for_status_and_model(self):
        self.db.thread("root")
        self.db.run("root", "failed", 1, "old-model")
        self.db.run("root", "running", 2, "opencode-go/kimi-k3.1-pro")
        r = self.load()["roots"][0]
        self.assertEqual((r["status"], r["model"]), ("running", "kimi-k3.1-pro"))

    def test_model_falls_back_to_thread_and_idle_without_runs(self):
        self.db.thread("root", model="claude-opus-5-5")
        r = self.load()["roots"][0]
        self.assertEqual((r["status"], r["model"]), ("idle", "claude-opus-5-5"))

    def test_status_mapping(self):
        for i, s in enumerate(["running", "completed", "failed", "cancelled", "interrupted",
                               "rolled_back", "weird"]):
            self.db.thread(f"t{i}", hours_ago=1 + i / 100)
            self.db.run(f"t{i}", s)
        got = [r["status"] for r in self.load()["roots"]]
        self.assertEqual(got, ["running", "done", "failed", "stopped", "stopped", "stopped", "stopped"])

    def test_24_hour_cutoff_uses_run_activity(self):
        self.db.thread("old", hours_ago=30)
        self.db.thread("revived", hours_ago=30)
        self.db.run("revived", "completed", hours_ago=2)
        self.assertEqual([r["id"] for r in self.load()["roots"]], ["revived"])

    def test_archived_left_out(self):
        self.db.thread("a", archived=True)
        self.db.thread("b")
        self.assertEqual([r["id"] for r in self.load()["roots"]], ["b"])

    def test_newest_first(self):
        self.db.thread("older", hours_ago=5)
        self.db.thread("newer", hours_ago=1)
        self.assertEqual([r["id"] for r in self.load()["roots"]], ["newer", "older"])

    def test_forks_are_roots(self):
        self.db.thread("root")
        self.db.thread("fork", parent="root", rel="fork")
        ids = [r["id"] for r in self.load()["roots"]]
        self.assertEqual(sorted(ids), ["fork", "root"])

    def test_caps(self):
        for i in range(20):
            self.db.thread(f"r{i:02}", hours_ago=1 + i / 100)
        for i in range(13):
            self.db.thread(f"c{i:02}", parent="r00")
        out = self.load()
        self.assertEqual(len(out["roots"]), 15)
        self.assertEqual(out["more"], 5)
        r = out["roots"][0]
        self.assertEqual((len(r["children"]), r["more"]), (10, 3))

    def test_cycle_and_depth_cap(self):
        self.db.thread("root")
        prev = "root"
        for i in range(8):
            self.db.thread(f"d{i}", parent=prev)
            prev = f"d{i}"
        self.db.thread("x", parent="y")
        self.db.thread("y", parent="x")
        out = self.load()  # must terminate despite the x <-> y cycle
        self.assertEqual([r["id"] for r in out["roots"]], ["root"])
        depth, node = 0, out["roots"][0]
        while node["children"]:
            depth, node = depth + 1, node["children"][0]
        self.assertEqual(depth, 4)

    def test_title_cleaned(self):
        self.db.thread("root", "Line one\n\tline two   <b>x</b>")
        self.assertEqual(self.load()["roots"][0]["title"], "Line one line two <b>x</b>")

    def test_running_counts_only_delegates(self):
        self.db.thread("root")
        self.db.run("root", "running")
        self.db.thread("c1", parent="root")
        self.db.run("c1", "running")
        self.db.thread("c2", parent="root")
        self.db.run("c2", "completed")
        self.assertEqual(self.load()["running"], 1)



class RunningOnly(Base):
    def load_running(self):
        self.db.close()
        return o.load(self.path, 24, NOW, running_only=True)

    def test_keeps_only_running_paths(self):
        self.db.thread("busy", "Busy root")
        self.db.run("busy", "completed")
        self.db.thread("c_run", parent="busy")
        self.db.run("c_run", "running")
        self.db.thread("c_done", parent="busy")
        self.db.run("c_done", "completed")
        self.db.thread("idle_root")
        self.db.run("idle_root", "completed")
        out = self.load_running()
        self.assertEqual([r["id"] for r in out["roots"]], ["busy"])
        self.assertEqual([c["id"] for c in out["roots"][0]["children"]], ["c_run"])
        self.assertEqual(out["roots"][0]["more"], 0)

    def test_running_grandchild_keeps_its_parent_chain(self):
        self.db.thread("root")
        self.db.thread("mid", parent="root")
        self.db.run("mid", "completed")
        self.db.thread("leaf", parent="mid")
        self.db.run("leaf", "running")
        out = self.load_running()
        self.assertEqual(out["roots"][0]["children"][0]["children"][0]["id"], "leaf")

    def test_running_root_without_delegates(self):
        self.db.thread("solo")
        self.db.run("solo", "running")
        self.assertEqual([r["id"] for r in self.load_running()["roots"]], ["solo"])

    def test_no_time_cutoff_for_running(self):
        self.db.thread("long", hours_ago=40)
        self.db.run("long", "running", hours_ago=40)
        self.assertEqual([r["id"] for r in self.load_running()["roots"]], ["long"])

    def test_nothing_running(self):
        self.db.thread("root")
        self.db.run("root", "completed")
        out = self.load_running()
        self.assertEqual((out["roots"], out["more"], out["running"]), ([], 0, 0))


class Helpers(unittest.TestCase):
    def test_short_model(self):
        self.assertEqual(o.short_model("opencode-go/kimi-k3.1-pro"), "kimi-k3.1-pro")
        self.assertEqual(o.short_model("gpt-6.2-sol"), "gpt-6.2-sol")
        self.assertEqual(o.short_model(None), "")

    def test_clean_title_long(self):
        t = o.clean_title("x" * 200)
        self.assertEqual(len(t), 80)
        self.assertTrue(t.endswith("…"))
        self.assertEqual(o.clean_title(""), "Untitled")


class Cli(unittest.TestCase):
    def run_cli(self, *args, db="/nonexistent/state.sqlite"):
        env = dict(os.environ, T3_ORCH_DB=db)
        return subprocess.run([sys.executable, _path, *args], env=env, text=True, capture_output=True)

    def test_missing_db_is_error_json(self):
        for cmd in ("count", "tree"):
            r = self.run_cli(cmd)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("error", json.loads(r.stdout))

    def test_bad_args(self):
        for args in ([], ["nope"], ["tree", "--hours"], ["tree", "--hours", "x"], ["tree", "--bogus"],
                     ["tree", "--running", "--running"]):
            r = self.run_cli(*args)
            self.assertEqual(r.returncode, 2, args)
            self.assertIn("usage", r.stderr.lower())

    def test_tree_running_flag(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "s.sqlite")
            db = Db(path)
            db.thread("root")
            db.thread("other")
            db.thread("c1", parent="root")
            db.run("c1", "running")
            db.close()
            out = json.loads(self.run_cli("tree", "--running", db=path).stdout)
            self.assertEqual([r["id"] for r in out["roots"]], ["root"])
            out = json.loads(self.run_cli("tree", "--running", "--hours", "5", db=path).stdout)
            self.assertEqual([r["id"] for r in out["roots"]], ["root"])

    def test_count_on_db(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "s.sqlite")
            db = Db(path)
            db.thread("root")
            db.thread("c1", parent="root")
            db.run("c1", "running")
            db.close()
            r = self.run_cli("count", db=path)
            self.assertEqual(json.loads(r.stdout), {"running": 1})


if __name__ == "__main__":
    unittest.main()
