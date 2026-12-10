# Telegram Away Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Telegram notifications from Claude threads are sent only while "Away mode" is on; a bar bell and a key toggle it.

**Architecture:** One state file (`~/.local/state/telegram-notify/away`, exists = on). `bin/telegram-away` writes it, shows a notification and pokes the bar over Omarchy shell IPC. The Stop hook checks the file before sending. The Telegram scripts move into the repo and are linked back to their current paths.

**Tech Stack:** bash (hook), stdlib Python 3 + unittest (command, tests), QML (Omarchy shell plugin), Hyprland Lua config.

**Spec:** `docs/superpowers/specs/2026-12-10-telegram-away-mode-design.md`

## Global Constraints

- Credentials stay in `~/.config/telegram-notify.env` (`TG_TOKEN`, `TG_CHAT_ID`). Never copy, print or commit them. Tests use fake values in a temp `HOME`.
- `~/.claude/settings.json` keeps calling `~/.claude/hooks/telegram-notify.sh`; do not edit settings.json.
- The listener service keeps the name `telegram-claude-listener.service`, and is not changed in behaviour.
- Keep the 2026-12-10 10:42 edit to `telegram-notify.sh` (sqlite title lookup, `hook_dir=$(dirname "$(readlink -f "$0")")`). It is what lets the formatter be found next to the real file after linking.
- Do not move the `.bak` files. Do not touch `~/.claude/hooks/telegram-notify.sh.bak`.
- `omarchy/shell.json` has uncommitted changes by the user: add only the widget entry, and do not commit that file (the user commits it).
- Never stop T3 Code (port 3773) or its cloudflared tunnel. Restarting `telegram-claude-listener.service` is fine.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Do not push.
- User-facing copy: notifications "Telegram: on, you're away" / "Telegram: off". The word is "Away mode".

## Review Focus

1. First run, state dir missing: `telegram-away on` creates `~/.local/state/telegram-notify/` and succeeds.
2. Shell not running or plugin not loaded: `telegram-away on|off|toggle` still changes state and exits 0 (IPC is best effort with `omarchy-shell -q`).
3. Repeating `on` when already on (or `off` when off) is harmless, exits 0.
4. Unknown argument: usage on stderr, exit 2, state unchanged.
5. The bar shows the right state after a change made from the key or a terminal, and after a shell restart / reboot (reads the file on load).

---

### Task 1: Move the Telegram scripts into DictatorOS

**Files:**
- Create (by `git mv`-style copy from `~/.claude/hooks/`): `claude/hooks/telegram-notify.sh`, `claude/hooks/telegram-format.py`, `claude/hooks/telegram-listener.py` (keep modes: notify and listener executable)
- Modify: `install.sh` — three `link` lines after the `abu.printjobs` link; the listener unit written by heredoc in the "Idle clean-up" block style (after it), `ExecStart=$DOT/claude/hooks/telegram-listener.py`, same `[Service]`/`[Install]` values as today: `Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin`, `Restart=always`, `RestartSec=10`, `WantedBy=default.target`; then `systemctl --user daemon-reload` and `restart` it only if it is active (`|| true`).
- Delete: nothing in `~/.claude/hooks` by hand; `link` backs the originals up to `.bak.<ts>`.

**Interfaces:**
- Produces: `~/.claude/hooks/telegram-notify.sh` → `$DOT/claude/hooks/telegram-notify.sh` (symlink), same for the other two. Later tasks edit the repo copies.

- [ ] **Step 1:** `cp -p` the three files into `claude/hooks/`; `diff` each against the original. Expected: no differences. Copy `~/.config/systemd/user/telegram-claude-listener.service` to the scratchpad as a reference before install.sh overwrites it.
- [ ] **Step 2:** Edit `install.sh` as above. Run `bash -n install.sh`. Expected: no output.
- [ ] **Step 3:** Run `~/dotfiles/install.sh`. Expected: "linked" lines for the three hooks; `readlink -f ~/.claude/hooks/telegram-notify.sh` prints `/home/abu/dotfiles/claude/hooks/telegram-notify.sh`.
- [ ] **Step 4:** Verify the service: `systemctl --user is-active telegram-claude-listener` → `active`; `systemctl --user show -p ExecStart telegram-claude-listener` names the repo path; `diff` the new unit against the reference differs only in ExecStart.
- [ ] **Step 5:** Verify the hook still finds its formatter through the symlink: run the hook with a temp `HOME` containing a fake env file and a fake `curl` first on `PATH` (records its args, prints `{"ok":true,"result":{"message_id":1}}`), stdin `{"cwd":"/x/proj","last_assistant_message":"**hi**"}`. Expected: fake curl called, `text=` contains `<b>hi</b>`. (This is the same harness as Task 2's test; write it as `bin/tests/test_telegram_away.py::HookGate` helper now if convenient.)
- [ ] **Step 6:** Commit `claude/hooks/ install.sh` plus the spec and this plan: `git commit -m "Move the Telegram hook and listener into DictatorOS"`.

### Task 2: `telegram-away` command and the hook gate

**Files:**
- Create: `bin/telegram-away` (stdlib Python, executable)
- Modify: `claude/hooks/telegram-notify.sh` — right after the credentials check (line 13), add `[ -e "$HOME/.local/state/telegram-notify/away" ] || exit 0` with a one-line comment ("Away mode off: you're at the laptop, send nothing. See bin/telegram-away.") Update the header comment to mention Away mode.
- Modify: `install.sh` — `link bin/telegram-away ~/.local/bin/telegram-away` beside the t3-window link.
- Test: `bin/tests/test_telegram_away.py` (load the script with `SourceFileLoader` like `test_t3_window.py`)

**Interfaces:**
- Produces: `bin/telegram-away [on|off|toggle|status]`. `status` prints `on` or `off`, exit 0. `on/off/toggle` print the new state, exit 0. Python functions: `state_file() -> Path` (from `Path.home()`), `is_away() -> bool`, `set_away(on: bool) -> None` (creates the parent dir; `off` removes the file, missing is fine), `announce(on: bool) -> None` (runs `notify-send "Telegram" "Telegram: on, you're away"` / `"Telegram: off"` and `omarchy-shell -q telegramAway refresh`; both best effort, any `OSError` ignored), `main(argv: list[str]) -> int`.
- Task 3 relies on: the IPC target `telegramAway`, method `refresh`, and `telegram-away toggle`.

- [ ] **Step 1: Write the failing tests** (temp `HOME` per test; patch `announce` or put fake `notify-send`/`omarchy-shell` on `PATH` that append to a log):
  - `test_status_off_by_default`: `main(["status"])` prints `off`, returns 0.
  - `test_on_creates_dir_and_file`: no state dir → `main(["on"])` returns 0, `state_file()` exists.
  - `test_off_removes_file_and_is_idempotent`: `off` twice → 0 both times, file absent.
  - `test_toggle_flips`: toggle → `on`; toggle → `off`.
  - `test_bad_argument`: `main(["away"])` and `main([])` return 2, state unchanged.
  - `test_announce_survives_missing_tools`: `PATH` with no `notify-send`/`omarchy-shell` → `main(["on"])` returns 0.
  - `test_announce_calls_refresh`: fake tools on `PATH` → log contains `-q telegramAway refresh` and `Telegram: on, you're away`.
  - `HookGate.test_away_off_sends_nothing`: run `claude/hooks/telegram-notify.sh` (Task 1 harness) without the state file → fake curl never called, exit 0.
  - `HookGate.test_away_on_sends`: with the state file → fake curl called once with `sendMessage`.
- [ ] **Step 2:** `python3 -m unittest bin.tests.test_telegram_away -v` (from `~/dotfiles`; match how `test_t3_window` is run). Expected: FAIL (no script / gate).
- [ ] **Step 3:** Implement `bin/telegram-away` and the hook line.
- [ ] **Step 4:** Run the tests and the full suite `python3 -m unittest discover -s bin/tests -v`. Expected: all pass (33 old + 9 new).
- [ ] **Step 5:** `~/dotfiles/install.sh`; `telegram-away status` prints `off`. Do not leave Away mode on after manual checks.
- [ ] **Step 6:** Commit: `git commit -m "Send Telegram notifications only in Away mode"`.

### Task 3: Bar bell, key, README

Load the `omarchy-make-plugin` skill before writing QML and the `omarchy` skill before editing hypr config.

**Files:**
- Create: `omarchy/plugins/abu.telegram-away/{manifest.json,Service.qml,BarWidget.qml,i18n/en.json}` (copy the shape of `abu.alarm`: `kinds` service + bar-widget, `keepLoaded: true`, `defaultSection: "right"`, category "Productivity", author "RuffBudda")
- Modify: `install.sh` — `link omarchy/plugins/abu.telegram-away ~/.config/omarchy/plugins/abu.telegram-away` after `abu.printjobs`.
- Modify: `hypr/bindings.lua` after the two t3-window binds: `o.bind("SUPER + ALT + A", "Telegram Away mode on/off", bin .. "telegram-away toggle")` (checked free on 2026-12-10: no bind on SUPER+ALT+A).
- Modify (not committed): `omarchy/shell.json` — add `{ "id": "abu.telegram-away" }` to `bar.layout.right` just before `abu.agents`.
- Modify: `README.md` — a row in the shortcuts table for SUPER+ALT+A, and a short section "### Telegram Away mode" after "### T3 Code threads side by side" (line ~431): what it does, the bell, the key, `telegram-away status`, where credentials live, replies work in both modes.

**Interfaces:**
- Consumes: `telegram-away toggle`, `~/.local/state/telegram-notify/away`, IPC `telegramAway.refresh` (Task 2).
- Service.qml: `property bool away`; `function refresh()` runs `test -e <file>` via `Process` and sets `away` from the exit code (path from `Quickshell.env("HOME")`, no shell string); runs once on load; `IpcHandler { target: "telegramAway"; function refresh(): string }` returns `"ok"`; `function toggle()` runs `["telegram-away", "toggle"]` (the command refreshes via IPC).
- BarWidget.qml: a bell glyph. Away on: accent colour, tooltip "Away mode on: Telegram sends". Away off: dim, bell crossed out (use the theme icon font's bell-off glyph), tooltip "Away mode off: Telegram is quiet". Click → `service.toggle()`. No timers.

- [ ] **Step 1:** Write the plugin. `omarchy agent look plugin ~/dotfiles/omarchy/plugins/abu.telegram-away` and again with `--set away=true` (or whatever property the widget exposes). Expected: no QML errors; open both images and check: dim crossed bell, lit bell.
- [ ] **Step 2:** `install.sh`, add the widget to `shell.json`, `omarchy-shell shell reloadPlugins`. Then `telegram-away on` → screenshot the bar's right side only (window/region, not the whole screen): bell lit. `telegram-away off` → dim.
- [ ] **Step 3:** Key: `hyprctl reload`; `hyprctl binds -j` shows SUPER+ALT+A with the description. Run it via `hyprctl dispatch "hl.dsp.exec_cmd('$HOME/dotfiles/bin/telegram-away toggle')"` twice; `telegram-away status` ends `off`.
- [ ] **Step 4:** Click check: `omarchy-shell telegramAway refresh` returns `ok`. Leave Away mode off.
- [ ] **Step 5:** README edits. Full test suite passes.
- [ ] **Step 6:** Commit everything except `omarchy/shell.json`: `git commit -m "Bar bell and key for Telegram Away mode"`. Report that `shell.json` has the new entry, uncommitted, beside the user's own changes.
