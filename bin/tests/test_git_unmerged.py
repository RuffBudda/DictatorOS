import json, os, sqlite3, subprocess, sys, tempfile, unittest

SCRIPT = os.path.realpath(os.path.join(os.path.dirname(__file__), "..", "git-unmerged"))


ENV = {}


def sh(cwd, *args):
    subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, env=ENV)


class Repos(unittest.TestCase):
    """A bare origin and a clone with one branch of each kind."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = self.tmp.name
        self.env = dict(os.environ, HOME=t, GIT_CONFIG_GLOBAL=os.path.join(t, "gitconfig"),
                        GIT_AUTHOR_NAME="T", GIT_AUTHOR_EMAIL="t@x", GIT_COMMITTER_NAME="T",
                        GIT_COMMITTER_EMAIL="t@x", GIT_UNMERGED_DB=os.path.join(t, "none.sqlite"))
        with open(self.env["GIT_CONFIG_GLOBAL"], "w") as f:
            f.write("[init]\n\tdefaultBranch = main\n")
        ENV.clear(); ENV.update(self.env)
        self.origin = os.path.join(t, "origin.git")
        sh(t, "init", "--bare", "-b", "main", self.origin)
        self.repo = self.make_clone("my repo")   # a space in the path

    def tearDown(self):
        self.tmp.cleanup()

    def make_clone(self, name, branch="main"):
        path = os.path.join(self.tmp.name, name)
        os.makedirs(path)
        sh(path, "init", "-b", branch)
        sh(path, "remote", "add", "origin", self.origin)
        self.commit(path, "base")
        return path

    def commit(self, path, name):
        with open(os.path.join(path, name), "w") as f:
            f.write(name)
        sh(path, "add", name)
        sh(path, "commit", "-m", name)

    def build_branches(self):
        r = self.repo
        sh(r, "push", "-u", "origin", "main")
        sh(r, "remote", "set-head", "origin", "main")
        # merged: merged into main and pushed
        sh(r, "checkout", "-b", "merged"); self.commit(r, "m1")
        sh(r, "checkout", "main"); sh(r, "merge", "--no-ff", "merged", "-m", "merge")
        # squashed: its change landed on main as a different commit
        sh(r, "checkout", "-b", "squashed"); self.commit(r, "s1")
        sh(r, "checkout", "main"); sh(r, "merge", "--squash", "squashed"); sh(r, "commit", "-m", "squash")
        sh(r, "push", "origin", "main")
        # local: never pushed
        sh(r, "checkout", "-b", "feature-local"); self.commit(r, "l1"); self.commit(r, "l2")
        # both: pushed
        sh(r, "checkout", "main"); sh(r, "checkout", "-b", "feature-pushed"); self.commit(r, "p1")
        sh(r, "push", "origin", "feature-pushed")
        # remote only: pushed, then the local branch deleted
        sh(r, "checkout", "main"); sh(r, "checkout", "-b", "feature-remote"); self.commit(r, "r1")
        sh(r, "push", "origin", "feature-remote")
        sh(r, "checkout", "main"); sh(r, "branch", "-D", "feature-remote")
        # main moves on, so the branches are behind
        self.commit(r, "after"); sh(r, "push", "origin", "main")

    def run_cli(self, *args, extra=None):
        env = dict(self.env, GIT_UNMERGED_EXTRA=extra if extra is not None else self.repo)
        p = subprocess.run([sys.executable, SCRIPT, *args], capture_output=True, text=True, env=env)
        return p


class Listing(Repos):
    def test_list_kinds(self):
        self.build_branches()
        p = self.run_cli("list")
        self.assertEqual(p.returncode, 0, p.stderr)
        data = json.loads(p.stdout)
        self.assertEqual(data["unmerged"], 3)
        [repo] = data["repos"]
        self.assertEqual(repo["name"], "my repo")
        self.assertEqual(repo["default"], "origin/main")
        got = {b["name"]: (b["where"], b["ahead"], b["behind"]) for b in repo["branches"]}
        self.assertEqual(got, {"feature-local": ("local", 2, 1),
                               "feature-pushed": ("both", 1, 1),
                               "feature-remote": ("remote", 1, 1)})

    def test_count(self):
        self.build_branches()
        self.assertEqual(json.loads(self.run_cli("count").stdout), {"unmerged": 3, "bots": 0})

    def test_all_merged_repo_is_omitted(self):
        sh(self.repo, "push", "-u", "origin", "main")
        self.assertEqual(json.loads(self.run_cli("list").stdout), {"unmerged": 0, "bots": 0, "repos": []})

    def test_master_fallback_without_origin_head(self):
        tmp = self.tmp.name
        origin = os.path.join(tmp, "o2.git")
        sh(tmp, "init", "--bare", "-b", "master", origin)
        r = os.path.join(tmp, "r2"); os.makedirs(r)
        sh(r, "init", "-b", "master"); sh(r, "remote", "add", "origin", origin)
        self.commit(r, "a"); sh(r, "push", "origin", "master")
        sh(r, "checkout", "-b", "topic"); self.commit(r, "b")
        data = json.loads(self.run_cli("list", extra=r).stdout)
        self.assertEqual(data["repos"][0]["default"], "origin/master")
        self.assertEqual([b["name"] for b in data["repos"][0]["branches"]], ["topic"])

    def test_skips_non_git_and_no_origin(self):
        plain = os.path.join(self.tmp.name, "plain"); os.makedirs(plain)
        lonely = os.path.join(self.tmp.name, "lonely"); os.makedirs(lonely)
        sh(lonely, "init", "-b", "main")
        p = self.run_cli("count", extra=f"{plain}:{lonely}:/does/not/exist")
        self.assertEqual(json.loads(p.stdout), {"unmerged": 0, "bots": 0})


class Bots(Repos):
    def test_bot_branches_listed_not_counted(self):
        self.build_branches()
        r = self.repo
        sh(r, "checkout", "main"); sh(r, "checkout", "-b", "dependabot/npm/vite-8"); self.commit(r, "d1")
        sh(r, "push", "origin", "dependabot/npm/vite-8")
        sh(r, "checkout", "main"); sh(r, "branch", "-D", "dependabot/npm/vite-8")
        data = json.loads(self.run_cli("list").stdout)
        self.assertEqual((data["unmerged"], data["bots"]), (3, 1))
        bot = [b for b in data["repos"][0]["branches"] if b["bot"]]
        self.assertEqual([b["name"] for b in bot], ["dependabot/npm/vite-8"])
        self.assertEqual(json.loads(self.run_cli("count").stdout), {"unmerged": 3, "bots": 1})


class Projects(Repos):
    def test_reads_t3_projects(self):
        self.build_branches()
        db = os.path.join(self.tmp.name, "state.sqlite")
        con = sqlite3.connect(db)
        con.execute("CREATE TABLE projection_projects (project_id TEXT, workspace_root TEXT, "
                    "deleted_at TEXT, archived_at TEXT)")
        other = self.make_clone("other")
        sh(other, "fetch", "origin")
        sh(other, "checkout", "-b", "x"); self.commit(other, "x1")
        con.executemany("INSERT INTO projection_projects VALUES (?,?,?,?)", [
            ("1", self.repo, None, None),
            ("2", self.repo + "/", None, None),          # duplicate path
            ("3", other, "2026-12-01", None),            # deleted
            ("4", other, None, "2026-12-01"),            # archived
            ("5", os.path.join(self.tmp.name, "gone"), None, None),
        ])
        con.commit(); con.close()
        self.env["GIT_UNMERGED_DB"] = db
        data = json.loads(self.run_cli("list", extra="").stdout)
        self.assertEqual([r["name"] for r in data["repos"]], ["my repo"])
        self.assertEqual(data["unmerged"], 3)


class Cli(Repos):
    def test_bad_args(self):
        for args in ([], ["nope"], ["graph"], ["count", "x"]):
            p = self.run_cli(*args)
            self.assertEqual(p.returncode, 2, args)
            self.assertIn("usage", p.stderr)

    def test_fetch_then_count(self):
        self.build_branches()
        p = self.run_cli("fetch")
        self.assertEqual(json.loads(p.stdout), {"unmerged": 3, "bots": 0})

    def test_graph_not_a_tty(self):
        self.build_branches()
        p = self.run_cli("graph", self.repo)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn("feature-local", p.stdout)
        self.assertIn("GitHub only", p.stdout)
        self.assertNotIn("squashed", p.stdout)


if __name__ == "__main__":
    unittest.main()
