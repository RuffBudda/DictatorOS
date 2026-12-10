# T3 Split Tiles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Open any T3 Code thread in its own Hyprland tile, from a key or a picker.

**Architecture:** One Python script, `bin/t3-tile`, turns a thread reference into the URL
`http://127.0.0.1:3773/<environmentId>/<threadId>` and opens it as a Chromium `--app` window
with its own profile. `--pick` lists recent threads from T3's database (read-only) in fzf.
Hyprland keys and a window rule make the tiles behave like the other DictatorOS web apps.

**Tech Stack:** Python 3 (stdlib only: `sqlite3`, `urllib.parse`, `subprocess`), unittest,
Hyprland 0.56 Lua config, Chromium, fzf, `wl-paste`.

**Spec:** `docs/superpowers/specs/2026-12-10-t3-split-tiles-design.md`

## Global Constraints

- Work in `~/dotfiles` (the live clone of DictatorOS) on branch `t3-split-tiles`.
- No change to T3 Code itself. Nothing listens on a port; the script only opens a URL to `127.0.0.1:3773`.
- T3's database is opened read-only (`file:...?mode=ro` URI). Never write to it.
- Tiles never float and never take focus unless the user pressed the key.
- Chromium profile for tiles: `~/.local/state/t3-tiles` (separate from the main browser).
- Keys: `SUPER ALT + T` = this thread in a new tile; `SUPER SHIFT ALT + T` = pick a thread. (Both free in `omarchy menu keybindings --print` on 2026-12-10.)
- Errors go to the user with `notify-send` (one line, the reason), never as a traceback only.
- Picker: fzf in a terminal tile (my call: Walker is not installed on Omarchy 4.6 and the shell has no generic picker; a shell plugin can replace it later).

## Review Focus

1. **Delegated thread ids** like `thread:delegated-task:command%3Amcp%3A...` contain `:` and a literal `%3A`. The tile must open that exact thread. Pinned by `test_delegated_thread_id_round_trips` (Task 2) and the URL check in Task 1.
2. **Clipboard holds something that is not a thread** (a URL to GitHub, plain text, empty). Expect a notification "No T3 thread on the clipboard" and no window. Pinned by `test_parse_rejects_non_thread` (Task 2).
3. **T3 is not running** (nothing on 3773). Expect a notification "T3 Code is not running" and no blank window. Pinned by `test_server_down_is_reported` (Task 2).
4. **T3's database layout changes after an update** (table or column missing). Expect the picker to notify "Thread list unavailable: <sqlite error>" and exit 1, not a traceback. Pinned by `test_recent_threads_schema_change` (Task 3).
5. **Archived, deleted and delegated threads** clutter the picker. Expect only live, top-level threads, newest first. Pinned by `test_recent_threads_filters` (Task 3).

---

### Task 1: Foundations check (no code)

**Files:** none (notes go into the Task 4 README section and the commit message).

**Interfaces:**
- Produces: `TILE_CLASS` (the Hyprland class of a tile window), the exact URL form for a
  delegated thread, and whether the tile profile needs a sign-in.

- [ ] **Step 1: Branch.** `git -C ~/dotfiles switch -c t3-split-tiles`. Expected: on the new branch, `omarchy/shell.json` still modified and untouched.
- [ ] **Step 2: Open one tile by hand.**
  Run: `chromium --user-data-dir=$HOME/.local/state/t3-tiles --class=t3-tile --app=http://127.0.0.1:3773/$(cat ~/.t3/userdata/environment-id)/<a thread id from t3_thread_list>`
  Expected: the thread opens. If T3 asks to sign in or pair, run `t3 pair`, complete it once in this window, and note that for the README.
- [ ] **Step 3: Read the window class.** `hyprctl clients -j | jq -r '.[] | select(.title|test("T3")) | .class, .initialClass'`. Expected: `t3-tile`. If Chromium ignores `--class` on Wayland, record the class it uses (likely `chrome-127.0.0.1__...`) as `TILE_CLASS`.
- [ ] **Step 4: Find the URL of a delegated thread.** In the main T3 window open a delegated thread, open it with "Open in browser" or the T3 browser panel, and copy its URL. Record how `:` and `%3A` appear in it. This fixes `build_url` in Task 2.
- [ ] **Step 5: Same thread twice, memory.** Open the same thread in two tiles, send a message from one, and confirm the other updates. Note the memory of one tile (`ps -o rss= -p <pid>`), in MB, for the README.
- [ ] **Step 6: Hide the sidebar once** in the tile (`mod+b`), close it, reopen. Expected: still hidden; the main T3 window's sidebar is unchanged.
- [ ] **Step 7: Close every tile and check** `ss -tlnp` shows nothing new.

### Task 2: `t3-tile` core: reference → URL → window

**Files:**
- Create: `bin/t3-tile` (Python 3, executable, `#!/usr/bin/env python3`)
- Test: `bin/tests/test_t3_tile.py` (load the script the way `test_downloads_host.py` does)

**Interfaces:**
- Consumes: `TILE_CLASS` and the delegated-thread URL form from Task 1.
- Produces:
  - `parse_ref(text: str, default_env: str) -> tuple[str, str] | None` — returns `(environment_id, thread_id)`.
  - `build_url(env: str, thread_id: str, base: str = "http://127.0.0.1:3773") -> str`
  - `server_up(base: str, timeout: float = 1.0) -> bool`
  - `open_tile(url: str) -> None` — `subprocess.Popen` of Chromium, detached (`start_new_session=True`).
  - `notify(msg: str) -> None` — `notify-send "T3 tile" msg`.
  - CLI: `t3-tile [REF]`; no REF → `wl-paste --no-newline`; exit 0 on open, 1 on any reported error.

- [ ] **Step 1: Write the failing tests**

```python
ENV = "faeb4a2d-8307-45a1-be4d-070668a598c1"
TID = "c2e354e4-498e-45a7-8383-72b20938c371"
DEL = "thread:delegated-task:command%3Amcp%3A5b24%3Adelegate-task%3Abb10"

def test_bare_uuid(self):
    self.assertEqual(t.parse_ref(TID, ENV), (ENV, TID))
def test_t3_thread_link(self):
    self.assertEqual(t.parse_ref(f"t3-thread://v2/{ENV}/{TID}", "other"), (ENV, TID))
def test_markdown_link(self):
    self.assertEqual(t.parse_ref(f"[My thread](t3-thread://v2/{ENV}/{TID})", "x"), (ENV, TID))
def test_http_url(self):
    self.assertEqual(t.parse_ref(f"http://127.0.0.1:3773/{ENV}/{TID}", "x"), (ENV, TID))
def test_parse_rejects_non_thread(self):
    for s in ["", "hello", "https://github.com/a/b", "t3-thread://v2/"]:
        self.assertIsNone(t.parse_ref(s, ENV))
def test_delegated_thread_id_round_trips(self):
    env, tid = t.parse_ref(f"t3-thread://v2/{ENV}/{DEL}", ENV)
    self.assertEqual(tid, DEL)                       # literal %3A kept
    self.assertEqual(t.build_url(env, tid), <exact URL recorded in Task 1 Step 4>)
def test_server_down_is_reported(self):
    self.assertFalse(t.server_up("http://127.0.0.1:9"))   # closed port
```

- [ ] **Step 2: Run and see them fail.** `python3 -m unittest discover -s ~/dotfiles/bin/tests -p 'test_t3_tile.py' -v` → errors: file not found / attribute missing.
- [ ] **Step 3: Implement** the functions above. `parse_ref` strips whitespace and a Markdown `[...](...)` wrapper, then accepts: a bare id (UUID or `thread:...`), `t3-thread://v2/<env>/<id>`, or `http(s)://<host>/<env>/<id>`. It never unquotes the id. `build_url` quotes the path segments the way Task 1 Step 4 showed. `main()` order: read REF → `parse_ref` (else notify "No T3 thread on the clipboard", exit 1) → `server_up` (else notify "T3 Code is not running", exit 1) → `open_tile`. Chromium args: `--user-data-dir=~/.local/state/t3-tiles`, `--class=t3-tile`, `--app=<url>`.
- [ ] **Step 4: Run the tests.** Same command → all PASS.
- [ ] **Step 5: Try it.** `bin/t3-tile <TID>` opens a tile; `printf hello | wl-copy; bin/t3-tile` shows the "No T3 thread" notification.
- [ ] **Step 6: Commit.** `git add bin/t3-tile bin/tests/test_t3_tile.py && git commit -m "T3 tiles: open a thread in its own tile"`

### Task 3: `t3-tile --pick`

**Files:**
- Modify: `bin/t3-tile`
- Test: `bin/tests/test_t3_tile.py`

**Interfaces:**
- Consumes: `build_url`, `server_up`, `open_tile`, `notify` from Task 2.
- Produces:
  - `recent_threads(db_path: str, limit: int = 50) -> list[tuple[str, str, str]]` — `(thread_id, title, project_title)`, newest first.
  - CLI: `t3-tile --pick` opens fzf in a terminal (`xdg-terminal-exec --app-id=dictatoros.t3-tile-pick -e t3-tile --pick-inline`); `--pick-inline` runs fzf on the current tty and calls `open_tile` for the choice.

- [ ] **Step 1: Write the failing tests** against a temporary SQLite file that the test creates with the two tables and columns the real database has (`orchestration_v2_projection_threads(thread_id, project_id, title, updated_at, archived_at, deleted_at)`, `projection_projects(project_id, title)`):

```python
def test_recent_threads_filters(self):
    # rows: live A (newest), live B, archived C, deleted D, delegated "thread:delegated-task:x"
    self.assertEqual([r[0] for r in t.recent_threads(db)], ["A", "B"])
def test_recent_threads_project_name(self):
    self.assertEqual(t.recent_threads(db)[0][2], "OryxBrain")   # "" when the thread has no project
def test_recent_threads_schema_change(self):
    # database without projection_projects
    with self.assertRaises(t.ThreadListUnavailable): t.recent_threads(broken_db)
def test_recent_threads_read_only(self):
    t.recent_threads(db); self.assertEqual(os.stat(db).st_mtime, mtime_before)
```

- [ ] **Step 2: Run and see them fail.**
- [ ] **Step 3: Implement** `recent_threads` with `sqlite3.connect(f"file:{path}?mode=ro", uri=True)`; one query, a left join on `projection_projects`, filters `archived_at IS NULL AND deleted_at IS NULL AND thread_id NOT LIKE 'thread:delegated-task:%'`, ordered by `updated_at DESC`. Wrap `sqlite3.Error` in `ThreadListUnavailable(str(err))`. Project "No project" shows as `""`. fzf lines: `title  ·  project\tthread_id`, with `--with-nth=1 --delimiter='\t'`. On `ThreadListUnavailable`: notify "Thread list unavailable: <reason>", exit 1.
- [ ] **Step 4: Run the tests** → PASS. Then `bin/t3-tile --pick` against the real database: the list shows, Enter opens a tile, Esc closes the picker and opens nothing.
- [ ] **Step 5: Commit.** `git commit -am "T3 tiles: pick a recent thread"`

### Task 4: Keys, window rules, install, README

**Files:**
- Modify: `hypr/bindings.lua` (append after the existing `o.bind` block, near line 240)
- Modify: `hypr/tiling.lua` (append)
- Modify: `install.sh` (next to `link bin/downloads-host`, line 69)
- Modify: `README.md` (a decree line plus a short "T3 tiles" section)

**Interfaces:**
- Consumes: `t3-tile` CLI (Tasks 2-3), `TILE_CLASS` (Task 1).

- [ ] **Step 1: Keys.** `o.bind("SUPER ALT + T", "T3 thread in a new tile", "t3-tile")` and `o.bind("SUPER SHIFT ALT + T", "Pick a T3 thread for a new tile", "t3-tile --pick")`. "This thread" means: press `mod+shift+c` in T3 (copy thread reference), then `SUPER ALT + T`.
- [ ] **Step 2: Window rules.** `o.window(TILE_CLASS, { float = false })` and the same for `dictatoros.t3-tile-pick`. No other rules: the tile already inherits DictatorOS borders and the T3 Omarchy theme.
- [ ] **Step 3: Install.** `link bin/t3-tile ~/.local/bin/t3-tile` in `install.sh`.
- [ ] **Step 4: Reload and check.** `hyprctl reload && hyprctl configerrors` → no errors. `omarchy menu keybindings --print | grep "T3"` → both keys listed. Press each key and check that a tile opens beside the current window, tiled, and that nothing floats.
- [ ] **Step 5: README.** Decree line in the manifesto's voice (e.g. "Threads shall stand side by side"), and a section: the two keys, the `mod+shift+c` step, the one-time sign-in if Task 1 needed it, the memory per tile from Task 1.
- [ ] **Step 6: Full test run.** `python3 -m unittest discover -s ~/dotfiles/bin/tests -v` → all PASS (the downloads-host tests too).
- [ ] **Step 7: Clean up and commit.** Close test tiles, `ss -tlnp` shows nothing new. `git add hypr/bindings.lua hypr/tiling.lua install.sh README.md && git commit -m "T3 tiles: keys, tiling rules, install, README"`. Do not push; ask the user.
