import os, subprocess, tempfile, unittest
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


if __name__ == "__main__":
    unittest.main()
