#!/usr/bin/env python3
"""Telegram -> T3 Code bridge. Runs as the systemd user service
telegram-claude-listener.

Plain messages become prompts: a reply to a notification goes to the thread
that sent it, anything else goes to the thread that notified most recently.

Commands:
  /threads [project]   running and recent threads (numbered)
  /to <n> <message>    send a prompt to thread <n> from the last /threads
  /projects            list projects (numbered)
  /new <project> <msg> start a new thread in a project
  /clear               delete the messages in this Telegram chat
  /help

Only messages from TG_CHAT_ID are accepted; everything else is ignored.
`--simulate "<text>"` runs one message through the same handler (for testing).
"""
import html
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
STATE = HOME / ".local/state/telegram-notify"
MAP = STATE / "map"
DB = HOME / ".t3/userdata/statev2.sqlite"
T3 = shutil.which("t3") or str(HOME / ".local/bin/t3")
UUID = re.compile(r"(?:[A-Za-z0-9_]+:)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")

cfg = {}
for line in (HOME / ".config/telegram-notify.env").read_text().splitlines():
    if "=" in line:
        k, v = line.split("=", 1)
        cfg[k.strip()] = v.strip()
TOKEN, CHAT = cfg.get("TG_TOKEN", ""), cfg.get("TG_CHAT_ID", "")
if not TOKEN or not CHAT:
    sys.exit("missing TG_TOKEN/TG_CHAT_ID")

HELP = (
    "<b>Commands</b>\n"
    "/threads — running and recent threads\n"
    "/threads <i>project</i> — threads in one project\n"
    "/to <i>n message</i> — prompt thread <i>n</i> from the last list\n"
    "/projects — list projects\n"
    "/new <i>project message</i> — start a thread in a project\n"
    "/clear — delete the messages in this chat\n\n"
    "Any other message is sent as a prompt: reply to a notification to reach "
    "that thread, or just type to reach the most recent one."
)
ICONS = {"running": "🟢", "completed": "✅", "failed": "🔴", "error": "🔴"}


def log(*a):
    print(*a, flush=True)


def api(method, _wait=15, _tries=2, **params):
    """Call the Telegram Bot API. Never raises: failures come back as ok=False."""
    data = urllib.parse.urlencode(params).encode()
    last = "unknown error"
    for attempt in range(_tries):
        req = urllib.request.Request(f"https://api.telegram.org/bot{TOKEN}/{method}", data=data)
        try:
            with urllib.request.urlopen(req, timeout=_wait) as r:
                return json.load(r)
        except urllib.error.HTTPError as e:
            try:
                return json.load(e)
            except Exception:
                return {"ok": False, "description": f"HTTP {e.code}"}
        except Exception as e:  # connection resets, timeouts, DNS
            last = type(e).__name__
            time.sleep(1)
    return {"ok": False, "description": f"network: {last}"}


def say(text, reply_to=None, thread=None):
    """Send an HTML message; if `thread` is given, replies to it reach that thread."""
    params = dict(chat_id=CHAT, text=text[:4000], parse_mode="HTML", disable_web_page_preview="true")
    if reply_to:
        params["reply_to_message_id"] = reply_to
        params["allow_sending_without_reply"] = "true"
    r = api("sendMessage", **params)
    if not r.get("ok"):
        params.pop("parse_mode")
        params["text"] = re.sub(r"<[^>]+>", "", html.unescape(text))[:4000]
        r = api("sendMessage", **params)
    if thread and r.get("ok"):
        (MAP / str(r["result"]["message_id"])).write_text(thread)
    return r


def t3(*args, stdin=None, timeout=60):
    p = subprocess.run([T3, *args], input=stdin, capture_output=True, text=True, timeout=timeout)
    return p.returncode, p.stdout.strip(), p.stderr.strip()


def projects():
    """Projects, most recently used first. Read-only peek at T3's own database."""
    con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=5)
    try:
        rows = con.execute(
            "select project_id, title, workspace_root from projection_projects "
            "where deleted_at is null and archived_at is null order by updated_at desc"
        ).fetchall()
    finally:
        con.close()
    return [{"id": r[0], "title": r[1], "root": r[2]} for r in rows]


def find_project(key, plist):
    """Match by number from /projects, else by name (ignoring case and spaces)."""
    if key.isdigit():
        saved = load("projects.json", [])
        i = int(key) - 1
        if 0 <= i < len(saved):
            return [p for p in plist if p["id"] == saved[i]]
        return []
    norm = lambda s: re.sub(r"[\s_-]+", "", s.lower())
    k = norm(key)
    exact = [p for p in plist if norm(p["title"]) == k]
    return exact or [p for p in plist if k and k in norm(p["title"])]


def threads_of(project):
    try:
        code, out, _ = t3("thread", "list", "--project", project["id"], "--json", timeout=30)
        items = json.loads(out) if code == 0 else []
    except Exception:
        items = []
    for t in items:
        t["project"] = project["title"]
    return items


def load(name, default):
    try:
        return json.loads((STATE / name).read_text())
    except Exception:
        return default


def save(name, value):
    (STATE / name).write_text(json.dumps(value))


def esc(s):
    return html.escape(str(s), quote=False)


def age(iso):
    try:
        t = time.mktime(time.strptime(iso[:19], "%Y-%m-%dT%H:%M:%S")) - time.timezone
        s = max(0, time.time() - t)
    except Exception:
        return ""
    for unit, n in (("d", 86400), ("h", 3600), ("m", 60)):
        if s >= n:
            return f"{int(s // n)}{unit} ago"
    return "just now"


def cmd_projects(mid):
    plist = projects()
    save("projects.json", [p["id"] for p in plist])
    lines = [f"{i}. <b>{esc(p['title'])}</b>" for i, p in enumerate(plist, 1)]
    say("<b>Projects</b>\n" + "\n".join(lines) + "\n\n<i>/new 3 your prompt</i> starts a thread in project 3.", mid)


def cmd_threads(arg, mid):
    plist = projects()
    if arg:
        match = find_project(arg, plist)
        if len(match) != 1:
            return say(f"No single project matches “{esc(arg)}”. Try /projects.", mid)
        items = sorted(threads_of(match[0]), key=lambda t: t.get("updatedAt", ""), reverse=True)[:12]
        sections = [(match[0]["title"], items)]
    else:
        with ThreadPoolExecutor(8) as ex:
            items = [t for ts in ex.map(threads_of, plist) for t in ts]
        items.sort(key=lambda t: t.get("updatedAt", ""), reverse=True)
        active = [t for t in items if t.get("status") != "completed" and not t.get("settled")][:12]
        active_ids = {t["threadId"] for t in active}
        recent = [t for t in items if t["threadId"] not in active_ids][:6]
        sections = [("Running", active), ("Recent", recent)]

    ids, out = [], []
    for title, ts in sections:
        out.append(f"<b>{esc(title)}</b>")
        if not ts:
            out.append("<i>none</i>")
        for t in ts:
            ids.append(t["threadId"])
            icon = ICONS.get(t.get("status"), "⚪")
            status = "" if t.get("status") in ("running", "completed") else f" [{esc(t.get('status'))}]"
            where = "" if arg or t["project"] == "No project" else f" · {esc(t['project'])}"
            out.append(f"{len(ids)}. {icon} {esc(t.get('title') or 'Untitled')}{status}\n     <i>{age(t.get('updatedAt', ''))}{where}</i>")
        out.append("")
    save("threads.json", ids)
    out.append("<i>/to 2 your prompt</i> sends a prompt to thread 2.")
    say("\n".join(out), mid)


def deliver(thread, text, mid):
    code, out, err = t3("thread", "send", thread, "-", stdin=text)
    if code == 0:
        (STATE / "last-thread").write_text(thread)
        if mid:
            api("setMessageReaction", chat_id=CHAT, message_id=mid,
                reaction=json.dumps([{"type": "emoji", "emoji": "👍"}]))
        log("sent prompt to thread", thread)
    else:
        say("Could not deliver that to T3 Code: " + esc((err or out)[:300]), mid)
        log("send failed for thread", thread, err or out)


def cmd_to(arg, mid):
    m = re.match(r"(\d+)\s+(.+)", arg, re.S)
    ids = load("threads.json", [])
    if not m:
        return say("Usage: /to <i>n message</i> — numbers come from /threads.", mid)
    i = int(m.group(1)) - 1
    if not 0 <= i < len(ids):
        return say("No thread with that number. Run /threads first.", mid)
    deliver(ids[i], m.group(2).strip(), mid)


def cmd_new(arg, mid):
    parts = arg.split(None, 1)
    if len(parts) < 2:
        return say("Usage: /new <i>project message</i> — see /projects for names and numbers.", mid)
    match = find_project(parts[0], projects())
    if len(match) != 1:
        names = ", ".join(esc(p["title"]) for p in match[:6])
        why = f"matches several: {names}" if match else "matches no project"
        return say(f"“{esc(parts[0])}” {why}. Try /projects.", mid)
    proj = match[0]
    prompt, note = parts[1].strip(), ""
    code, out, err = t3("thread", "start", proj["id"], "-", stdin=prompt)
    if code != 0 and "model" in (err + out).lower():
        # The project has no default model: reuse the one from its latest
        # thread, or failing that from the thread that notified last.
        prev = sorted(threads_of(proj), key=lambda t: t.get("updatedAt", ""), reverse=True)
        if not prev and (STATE / "last-thread").exists():
            c, o, _ = t3("thread", "show", "--json", "--messages", "0", (STATE / "last-thread").read_text().strip())
            prev = [json.loads(o).get("thread", {})] if c == 0 else []
        src = next((t for t in prev if t.get("model") and t.get("providerInstanceId")), None)
        if src:
            code, out, err = t3("thread", "start", "--provider", src["providerInstanceId"],
                                "--model", src["model"], proj["id"], "-", stdin=prompt)
            note = f"\nModel: <code>{esc(src['model'])}</code>"
    found = UUID.search(out)
    if code != 0 or not found:
        log("start failed:", err or out)
        return say("Could not start the thread: " + esc((err or out)[:300]), mid)
    thread = found.group(0)
    (STATE / "last-thread").write_text(thread)
    log("started thread", thread, "in", proj["title"])
    say(f"🆕 Started a thread in <b>{esc(proj['title'])}</b>.{note}\nReply here to add to it; you'll get a message when Claude finishes.",
        mid, thread=thread)


def delete_range(first, last):
    """Delete message ids first..last from the chat. Returns False if any batch failed."""
    ok = True
    for start in range(first, last + 1, 100):
        ids = list(range(start, min(start + 100, last + 1)))
        r = api("deleteMessages", chat_id=CHAT, message_ids=json.dumps(ids))
        ok = ok and bool(r.get("ok"))
    return ok


def cmd_clear(mid):
    """Wipe the Telegram chat. Telegram only lets a bot delete messages under 48 hours old."""
    if not mid:  # no triggering message (simulate mode): use a marker for the upper bound
        mid = say("Clearing…").get("result", {}).get("message_id")
        if not mid:
            return
    try:
        first = int((STATE / "cleared-up-to").read_text()) + 1
    except Exception:
        first = 1
    ok = delete_range(first, mid)
    (STATE / "cleared-up-to").write_text(str(mid))
    for f in MAP.iterdir():  # deleted notifications can no longer be replied to
        if f.name.isdigit() and int(f.name) <= mid:
            f.unlink()
    log("cleared chat messages", first, "to", mid, "ok" if ok else "with errors")
    # Leave one message behind: Telegram drops a completely empty chat from the
    # chat list. The next /clear removes this one and leaves a fresh one.
    say("🧹 <b>Chat cleared.</b> Still listening.\n<i>/threads to see what's running · /help for commands</i>")


def handle(msg):
    if str(msg.get("chat", {}).get("id")) != CHAT or str(msg.get("from", {}).get("id")) != CHAT:
        return
    mid, text = msg.get("message_id"), (msg.get("text") or "").strip()
    if not text:
        return say("Only text messages can be sent as prompts.", mid)
    if text.startswith("/"):
        head, _, arg = text.partition(" ")
        cmd, arg = head.split("@")[0].lower(), arg.strip()
        if cmd in ("/start", "/help"):
            return say(HELP, mid)
        if cmd == "/projects":
            return cmd_projects(mid)
        if cmd == "/threads":
            return cmd_threads(arg, mid)
        if cmd == "/to":
            return cmd_to(arg, mid)
        if cmd == "/new":
            return cmd_new(arg, mid)
        if cmd == "/clear":
            return cmd_clear(mid)
        return say("Unknown command.\n\n" + HELP, mid)

    thread = ""
    reply_to = msg.get("reply_to_message", {}).get("message_id")
    if reply_to and (MAP / str(reply_to)).exists():
        thread = (MAP / str(reply_to)).read_text().strip()
    if not thread and (STATE / "last-thread").exists():
        thread = (STATE / "last-thread").read_text().strip()
    if not thread:
        return say("No thread to send this to yet. Use /threads or /new.", mid)
    deliver(thread, text, mid)


def main():
    MAP.mkdir(parents=True, exist_ok=True)
    if len(sys.argv) > 2 and sys.argv[1] == "--simulate":
        return handle({"chat": {"id": int(CHAT)}, "from": {"id": int(CHAT)}, "text": sys.argv[2]})

    cutoff = time.time() - 30 * 86400
    for f in MAP.iterdir():
        if f.stat().st_mtime < cutoff:
            f.unlink()
    api("setMyCommands", commands=json.dumps([
        {"command": "threads", "description": "Running and recent threads"},
        {"command": "projects", "description": "List projects"},
        {"command": "new", "description": "Start a thread: /new project message"},
        {"command": "to", "description": "Prompt a listed thread: /to n message"},
        {"command": "clear", "description": "Delete the messages in this chat"},
        {"command": "help", "description": "How this bot works"},
    ]))
    try:
        offset = int((STATE / "offset").read_text())
    except Exception:
        offset = 0
    while True:
        r = api("getUpdates", _wait=70, _tries=1, offset=offset, timeout=50, allowed_updates='["message"]')
        if not r.get("ok"):
            log("telegram:", r.get("description"))
            time.sleep(10)
            continue
        for upd in r["result"]:
            # Advance first: a message is delivered at most once, never replayed.
            offset = upd["update_id"] + 1
            (STATE / "offset").write_text(str(offset))
            try:
                if "message" in upd:
                    handle(upd["message"])
            except Exception as e:
                log("handler error:", repr(e))
                say("Something went wrong handling that: " + esc(repr(e)[:200]))


if __name__ == "__main__":
    main()
