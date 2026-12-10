import importlib.machinery, importlib.util, json, os, re, sqlite3, tempfile, unittest

_path = os.path.join(os.path.dirname(__file__), "..", "t3-tile")
_loader = importlib.machinery.SourceFileLoader("t3_tile", _path)
_spec = importlib.util.spec_from_loader("t3_tile", _loader)
t = importlib.util.module_from_spec(_spec)
_loader.exec_module(t)

ENV = "faeb4a2d-8307-45a1-be4d-070668a598c1"
TID = "c2e354e4-498e-45a7-8383-72b20938c371"
DEL = "thread:delegated-task:command%3Amcp%3A5b24%3Adelegate-task%3Abb10"


class ParseRef(unittest.TestCase):
    def test_bare_uuid(self):
        self.assertEqual(t.parse_ref(TID, ENV), (ENV, TID))

    def test_bare_uuid_with_whitespace(self):
        self.assertEqual(t.parse_ref(f"  {TID}\n", ENV), (ENV, TID))

    def test_t3_thread_link(self):
        self.assertEqual(t.parse_ref(f"t3-thread://v2/{ENV}/{TID}", "other"), (ENV, TID))

    def test_markdown_link(self):
        self.assertEqual(t.parse_ref(f"[My thread](t3-thread://v2/{ENV}/{TID})", "x"), (ENV, TID))

    def test_http_url(self):
        self.assertEqual(t.parse_ref(f"http://127.0.0.1:3773/{ENV}/{TID}", "x"), (ENV, TID))

    def test_http_url_of_delegated_thread(self):
        url = t.build_url(ENV, DEL)
        self.assertEqual(t.parse_ref(url, "x"), (ENV, DEL))

    def test_parse_rejects_non_thread(self):
        for s in ["", "hello", "https://github.com/a/b", "t3-thread://v2/",
                  "http://127.0.0.1:3773/settings", "rm -rf /"]:
            self.assertIsNone(t.parse_ref(s, ENV), s)

    def test_delegated_thread_id_round_trips(self):
        env, tid = t.parse_ref(f"t3-thread://v2/{ENV}/{DEL}", ENV)
        self.assertEqual(tid, DEL)  # the literal %3A is part of the id
        self.assertEqual(
            t.build_url(env, tid),
            f"http://127.0.0.1:3773/{ENV}/thread%3Adelegated-task%3Acommand%253Amcp%253A5b24%253Adelegate-task%253Abb10",
        )


class Server(unittest.TestCase):
    def test_server_down_is_reported(self):
        self.assertFalse(t.server_up("http://127.0.0.1:9"))  # closed port


class SettingsSync(unittest.TestCase):
    def test_writes_extension_with_settings(self):
        with tempfile.TemporaryDirectory() as d:
            src = os.path.join(d, "client-settings.json")
            with open(src, "w") as f:
                json.dump({"fontSizeInterface": 16, "note": "a'b\"c</script>"}, f)
            ext = os.path.join(d, "ext")
            t.write_settings_extension(src, ext)
            manifest = json.load(open(os.path.join(ext, "manifest.json")))
            self.assertEqual(manifest["manifest_version"], 3)
            cs = manifest["content_scripts"][0]
            self.assertEqual(cs["matches"], ["http://127.0.0.1:3773/*"])
            self.assertEqual(cs["run_at"], "document_start")
            js = open(os.path.join(ext, cs["js"][0])).read()
            self.assertIn('"t3code:client-settings:v1"', js)
            # The settings string inside the script decodes back to the file's JSON.
            self.assertEqual(manifest["content_scripts"][0]["css"], ["tile.css"])
            css = open(os.path.join(ext, "tile.css")).read()
            self.assertIn("--font-sans:", css)
            self.assertIn("sans-serif !important", css)
            literal = re.search(r'setItem\((".*?"), (".*")\) \}', js).group(2)
            self.assertEqual(json.loads(json.loads(literal)),
                             {"fontSizeInterface": 16, "note": "a'b\"c</script>"})

    def test_missing_settings_file_writes_no_op(self):
        with tempfile.TemporaryDirectory() as d:
            ext = os.path.join(d, "ext")
            t.write_settings_extension(os.path.join(d, "missing.json"), ext)
            js = open(os.path.join(ext, "settings.js")).read()
            self.assertNotIn("setItem", js)


class RecentThreads(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.db = os.path.join(self.dir.name, "state.sqlite")
        con = sqlite3.connect(self.db)
        con.executescript("""
            CREATE TABLE orchestration_v2_projection_threads(
                thread_id TEXT, project_id TEXT, title TEXT, updated_at TEXT,
                archived_at TEXT, deleted_at TEXT);
            CREATE TABLE projection_projects(project_id TEXT, title TEXT);
            INSERT INTO projection_projects VALUES ('p1', 'OryxBrain'), ('p0', 'No project');
            INSERT INTO orchestration_v2_projection_threads VALUES
                ('A', 'p1', 'Newest', '2026-12-10T10:00', NULL, NULL),
                ('B', 'p0', 'Older', '2026-12-09T10:00', NULL, NULL),
                ('C', 'p1', 'Archived', '2026-12-10T11:00', '2026-12-10', NULL),
                ('D', 'p1', 'Deleted', '2026-12-10T12:00', NULL, '2026-12-10'),
                ('thread:delegated-task:x', 'p1', 'Child', '2026-12-10T13:00', NULL, NULL);
        """)
        con.commit()
        con.close()

    def tearDown(self):
        self.dir.cleanup()

    def test_recent_threads_filters(self):
        self.assertEqual([r[0] for r in t.recent_threads(self.db)], ["A", "B"])

    def test_recent_threads_project_name(self):
        rows = t.recent_threads(self.db)
        self.assertEqual(rows[0][2], "OryxBrain")
        self.assertEqual(rows[1][2], "")  # "No project" shows as no project

    def test_recent_threads_schema_change(self):
        con = sqlite3.connect(self.db)
        con.execute("DROP TABLE projection_projects")
        con.commit()
        con.close()
        with self.assertRaises(t.ThreadListUnavailable):
            t.recent_threads(self.db)

    def test_recent_threads_missing_db(self):
        with self.assertRaises(t.ThreadListUnavailable):
            t.recent_threads(os.path.join(self.dir.name, "nope.sqlite"))

    def test_recent_threads_read_only(self):
        before = os.stat(self.db).st_mtime_ns
        t.recent_threads(self.db)
        self.assertEqual(os.stat(self.db).st_mtime_ns, before)
        self.assertEqual(sorted(os.listdir(self.dir.name)), ["state.sqlite"])
