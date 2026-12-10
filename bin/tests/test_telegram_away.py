import os, subprocess, sys, tempfile, unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
HOOK = REPO / "claude/hooks/telegram-notify.sh"

FAKE_CURL = r"""#!/bin/bash
# Records each call (args plus the -K config, which holds the URL) and answers like Telegram.
{ printf 'CALL'; for a in "$@"; do printf ' %s' "$a"; done; echo
  prev=; for a in "$@"; do [ "$prev" = -K ] && cat "$a"; prev=$a; done; } >> "$FAKE_LOG"
echo '{"ok":true,"result":{"message_id":1}}'
"""


class HookHarness(unittest.TestCase):
    """Runs the Stop hook through a symlink in a temp HOME, with a fake curl."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        (self.home / ".config").mkdir()
        (self.home / ".config/telegram-notify.env").write_text("TG_TOKEN=fake-token\nTG_CHAT_ID=42\n")
        hooks = self.home / ".claude/hooks"
        hooks.mkdir(parents=True)
        (hooks / "telegram-notify.sh").symlink_to(HOOK)
        fakebin = self.home / "fakebin"
        fakebin.mkdir()
        curl = fakebin / "curl"
        curl.write_text(FAKE_CURL)
        curl.chmod(0o755)
        self.log = self.home / "curl.log"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("T3CODE_")}
        self.env.update(HOME=str(self.home), PATH=f"{fakebin}:{os.environ['PATH']}", FAKE_LOG=str(self.log))

    def tearDown(self):
        self.tmp.cleanup()

    def run_hook(self, message="**hi**"):
        import json
        stdin = json.dumps({"cwd": "/x/proj", "last_assistant_message": message})
        return subprocess.run([str(self.home / ".claude/hooks/telegram-notify.sh")], input=stdin,
                              text=True, env=self.env, capture_output=True, timeout=30)

    def calls(self):
        return self.log.read_text() if self.log.exists() else ""


class HookThroughSymlink(HookHarness):
    def test_formats_and_sends_through_symlink(self):
        (self.home / ".local/state/telegram-notify").mkdir(parents=True)
        (self.home / ".local/state/telegram-notify/away").touch()
        r = self.run_hook()
        self.assertEqual(r.returncode, 0, r.stderr)
        log = self.calls()
        self.assertIn("sendMessage", log)
        self.assertIn("text=", log)
        self.assertIn("<b>hi</b>", log)


class HookGate(HookHarness):
    def test_away_off_sends_nothing(self):
        r = self.run_hook()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), "")

    def test_away_on_sends(self):
        (self.home / ".local/state/telegram-notify").mkdir(parents=True)
        (self.home / ".local/state/telegram-notify/away").touch()
        r = self.run_hook()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls().count("CALL"), 1)
        self.assertIn("sendMessage", self.calls())


CMD = REPO / "bin/telegram-away"
FAKE_TOOL = """#!/bin/bash
{ printf '%s' "${0##*/}"; for a in "$@"; do printf ' %s' "$a"; done; echo; } >> "$TOOL_LOG"
"""


class Command(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        (self.bin / "python3").symlink_to(os.path.realpath(sys.executable))
        self.log = self.home / "tools.log"
        self.state = self.home / ".local/state/telegram-notify/away"

    def tearDown(self):
        self.tmp.cleanup()

    def add_tools(self):
        for name in ("notify-send", "omarchy-shell"):
            (self.bin / name).write_text(FAKE_TOOL)
            (self.bin / name).chmod(0o755)

    def run_cmd(self, *args):
        env = {"HOME": str(self.home), "PATH": str(self.bin), "TOOL_LOG": str(self.log)}
        return subprocess.run([str(CMD), *args], env=env, text=True, capture_output=True, timeout=30)

    def test_status_off_by_default(self):
        r = self.run_cmd("status")
        self.assertEqual((r.returncode, r.stdout), (0, "off\n"))

    def test_on_creates_dir_and_file(self):
        r = self.run_cmd("on")
        self.assertEqual((r.returncode, r.stdout), (0, "on\n"), r.stderr)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.run_cmd("on").returncode, 0)
        self.assertEqual(self.run_cmd("status").stdout, "on\n")

    def test_off_removes_file_and_is_idempotent(self):
        self.run_cmd("on")
        self.assertEqual(self.run_cmd("off").returncode, 0)
        self.assertEqual(self.run_cmd("off").returncode, 0)
        self.assertFalse(self.state.exists())

    def test_toggle_flips(self):
        self.assertEqual(self.run_cmd("toggle").stdout, "on\n")
        self.assertEqual(self.run_cmd("toggle").stdout, "off\n")
        self.assertFalse(self.state.exists())

    def test_bad_argument(self):
        for args in (["away"], [], ["on", "off"]):
            r = self.run_cmd(*args)
            self.assertEqual(r.returncode, 2, args)
            self.assertIn("usage", r.stderr.lower())
            self.assertEqual(r.stdout, "")
        self.assertFalse(self.state.exists())

    def test_announce_survives_missing_tools(self):
        r = self.run_cmd("on")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(self.state.exists())

    def test_announce_calls_refresh(self):
        self.add_tools()
        self.run_cmd("on")
        log = self.log.read_text()
        self.assertIn("omarchy-shell -q telegramAway refresh", log)
        self.assertIn("Telegram: on, you're away", log)
        self.run_cmd("off")
        self.assertIn("Telegram: off", self.log.read_text())

    def test_status_does_not_announce(self):
        self.add_tools()
        self.run_cmd("status")
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
