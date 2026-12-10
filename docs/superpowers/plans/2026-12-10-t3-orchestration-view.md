# T3 Orchestration View Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A bar widget counting running T3 delegates, with a popup tree of today's threads, their delegates, model and status.

**Architecture:** `bin/t3-orch` (stdlib Python) reads T3's database read-only and prints JSON. The Omarchy plugin `abu.t3-orch` runs it and draws the bar count and the popup. All data logic is in Python and unit-tested; QML only draws.

**Tech Stack:** Python 3 stdlib + unittest, sqlite3 read-only URI; Quickshell QML.

**Spec:** `docs/superpowers/specs/2026-12-10-t3-orchestration-view-design.md`

## Global Constraints

- Read-only database access: `file:<path>?mode=ro`, never write. Never stop T3 (port 3773).
- Thread ids can contain a literal `%3A`; pass them unchanged to `t3-window` as one argv item (no shell string).
- Plugin text is plain text (`textFormat: Text.PlainText`): titles are untrusted.
- Load `omarchy-make-plugin` before writing QML. Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- `omarchy/shell.json`: add the widget entry; do not commit that file (user has uncommitted changes).

## Review Focus

1. Database missing, locked or schema changed: `t3-orch` prints `{"error": ...}`, exit 0; the bar shows nothing and the panel says T3 data is unavailable.
2. A delegate whose parent is outside the 24-hour window or archived: shown under nothing? → It is left out (only trees of listed roots).
3. Cycles or very deep nesting in lineage: depth capped at 4, no infinite loop.
4. Titles with newlines, tabs or markup: shown on one line as plain text.
5. A thread with no runs yet: model from the thread's own selection if present, else empty; status "idle".

---

### Task 1: `bin/t3-orch`

**Files:** Create `bin/t3-orch`, `bin/tests/test_t3_orch.py`; modify `install.sh` (link to `~/.local/bin/t3-orch` beside `t3-window`).

**Interfaces — produces:**
- `t3-orch count` → `{"running": N}` (delegate threads whose latest run is `running`).
- `t3-orch tree [--hours 24]` → `{"running": N, "roots": [Node]}`; `Node = {"id", "title", "model", "status", "updated", "children": [Node], "more": int}`.
- Status mapping: `running`→`running`, `completed`→`done`, `failed`→`failed`, `cancelled|interrupted|rolled_back`→`stopped`, no run→`idle`.
- Errors: `{"error": "<message>"}`, exit 0. Bad args: usage on stderr, exit 2.
- Python: `load(db_path, hours, now) -> dict`, `short_model(str) -> str`, `clean_title(str) -> str` (whitespace collapsed, max 80 chars with "…").

- [ ] **Step 1:** Tests on a temp sqlite built with the two real tables' needed columns (`thread_id, project_id, title, updated_at, archived_at, deleted_at, payload_json` / `run_id, thread_id, ordinal, status, payload_json`): tree nesting incl. grandchild; latest run (highest ordinal) wins; 24 h cut-off; archived left out; status mapping; `short_model("opencode-go/kimi-k3.1-pro") == "kimi-k3.1-pro"`; caps (15 roots, 10 children + `more`); depth cap with a cycle; title newline/tab; missing db → error JSON; count only counts subagent threads; bad args exit 2.
- [ ] **Step 2:** Run, watch fail. **Step 3:** Implement. **Step 4:** Tests + full suite pass; `t3-orch tree | head -c 600` on the real db shows this thread with its two failed reviews.
- [ ] **Step 5:** Commit "Add t3-orch: running delegates from T3's database".

### Task 2: plugin `abu.t3-orch`, README

**Files:** `omarchy/plugins/abu.t3-orch/{manifest.json,Service.qml,BarWidget.qml,i18n/en.json}`; `install.sh` link; `omarchy/shell.json` entry right after `abu.agents` (uncommitted); README section "### T3 orchestration view" after "### Telegram Away mode".

**Interfaces — consumes Task 1.** Service: `running: int`, `roots: var`, `error: string`, `panelOpen: bool`; Timer 10 s runs `t3-orch count` (only while closed), 3 s runs `t3-orch tree` while open; `open(id)` runs `["t3-window", id]`. BarWidget: robot glyph (md-robot); text = glyph + count when running > 0, `active` when > 0, `dimmed` when 0; click toggles a `PopupCard` with rows (indent by depth, title, "model · status", running dot); row click → `service.open(id)` and close.

- [ ] **Step 1:** Write it; `omarchy plugin validate`; `omarchy agent look plugin` (idle) and `--set` with a running count. Check images.
- [ ] **Step 2:** install, shell.json, reloadPlugins; screenshot the bar region only.
- [ ] **Step 3:** README; suite passes; commit everything but shell.json: "Bar widget for T3 orchestration".
