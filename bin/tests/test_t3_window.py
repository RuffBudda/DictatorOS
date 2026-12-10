import importlib.machinery, importlib.util, json, os, re, sqlite3, tempfile, unittest

_path = os.path.join(os.path.dirname(__file__), "..", "t3-window")
_loader = importlib.machinery.SourceFileLoader("t3_window", _path)
_spec = importlib.util.spec_from_loader("t3_window", _loader)
t = importlib.util.module_from_spec(_spec)
_loader.exec_module(t)

def read(path):
    with open(path) as f:
        return f.read()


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
            manifest = json.loads(read(os.path.join(ext, "manifest.json")))
            self.assertEqual(manifest["manifest_version"], 3)
            cs = manifest["content_scripts"][0]
            self.assertEqual(cs["matches"], ["http://127.0.0.1:3773/*"])
            self.assertEqual(cs["run_at"], "document_start")
            js = read(os.path.join(ext, cs["js"][0]))
            self.assertIn('"t3code:client-settings:v1"', js)
            # The settings string inside the script decodes back to the file's JSON.
            main = manifest["content_scripts"][1]
            self.assertEqual(main["world"], "MAIN")
            self.assertEqual(main["run_at"], "document_start")
            self.assertIn("adoptedStyleSheets.includes(this)",
                          read(os.path.join(ext, main["js"][0])))
            literal = re.search(r'setItem\((".*?"), (".*")\) \}', js).group(2)
            self.assertEqual(json.loads(json.loads(literal)),
                             {"fontSizeInterface": 16, "note": "a'b\"c</script>"})

    def test_missing_settings_file_writes_no_op(self):
        with tempfile.TemporaryDirectory() as d:
            ext = os.path.join(d, "ext")
            t.write_settings_extension(os.path.join(d, "missing.json"), ext)
            js = read(os.path.join(ext, "settings.js"))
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


class SettingsSyncEdges(unittest.TestCase):
    def test_reports_change_only_when_settings_change(self):
        with tempfile.TemporaryDirectory() as d:
            src, ext = os.path.join(d, "s.json"), os.path.join(d, "ext")
            with open(src, "w") as f:
                json.dump({"a": 1}, f)
            self.assertTrue(t.write_settings_extension(src, ext))
            self.assertFalse(t.write_settings_extension(src, ext))
            with open(src, "w") as f:
                json.dump({"a": 2}, f)
            self.assertTrue(t.write_settings_extension(src, ext))

    def test_overlapping_launches(self):
        import threading
        with tempfile.TemporaryDirectory() as d:
            src, ext = os.path.join(d, "s.json"), os.path.join(d, "ext")
            with open(src, "w") as f:
                json.dump({"a": 1}, f)
            errors = []

            def run():
                try:
                    for _ in range(50):
                        t.write_settings_extension(src, ext)
                except Exception as e:  # noqa: BLE001
                    errors.append(e)

            threads = [threading.Thread(target=run) for _ in range(4)]
            for th in threads:
                th.start()
            for th in threads:
                th.join()
            self.assertEqual(errors, [])
            self.assertEqual(sorted(os.listdir(ext)), ["desktop-size.css", "manifest.json", "no-theme-css.js", "settings.js"])


class DesktopSize(unittest.TestCase):
    def test_narrow_windows_keep_desktop_text_size(self):
        with tempfile.TemporaryDirectory() as d:
            ext = os.path.join(d, "ext")
            t.write_settings_extension(os.path.join(d, "missing.json"), ext)
            with open(os.path.join(ext, "manifest.json")) as f:
                scripts = json.load(f)["content_scripts"]
            self.assertIn("desktop-size.css", [c for s in scripts for c in s.get("css", [])])
            with open(os.path.join(ext, "desktop-size.css")) as f:
                css = f.read()
            self.assertIn("button:has([data-chat-provider-model-picker-icon])", css)
            self.assertIn("font-size: 0.875rem", css)


class Picker(unittest.TestCase):
    THREADS = [("id-a", "Tab\there", "Proj"), ("id-b", "two\nlines", ""), ("id-c", "plain", "P\tQ")]

    def test_one_row_per_thread_without_tabs_in_labels(self):
        rows = t.picker_lines(self.THREADS).splitlines()
        self.assertEqual(len(rows), 3)
        for row in rows:
            self.assertEqual(row.count("\t"), 1)
        self.assertIn("Tab here", rows[0])
        self.assertIn("two lines", rows[1])

    def test_each_row_maps_to_its_thread(self):
        rows = t.picker_lines(self.THREADS).splitlines()
        self.assertEqual([t.picked_thread(r + "\n", self.THREADS) for r in rows],
                         ["id-a", "id-b", "id-c"])

    def test_garbage_choice_maps_to_nothing(self):
        for choice in ["", "\n", "here", "9\tx", "-1\tx"]:
            self.assertIsNone(t.picked_thread(choice, self.THREADS))


class OpenThreadErrors(unittest.TestCase):
    def test_missing_environment_id_is_reported(self):
        seen = []
        orig = t.notify
        t.notify = seen.append
        try:
            self.assertEqual(t._open_thread("", TID), 1)
        finally:
            t.notify = orig
        self.assertTrue(seen and "environment id" in seen[0])
