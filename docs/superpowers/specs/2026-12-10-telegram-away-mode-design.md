# Telegram Away mode

## Intent

At the laptop, Telegram notifications from Claude threads are noise. They help only when the
user is away. The user turns Away mode on when they leave and off when they come back.
Telegram sends only while it is on.

## Approaches

1. Automatic: the shell's idle monitor marks you away after a few minutes without input.
   No switch to remember, but it guesses wrong while you read without touching anything.
2. **Manual (picked).** A bell in the bar and a key toggle Away mode. It is predictable and
   the user controls it.
3. Automatic with a manual override in the bar. More parts.

The user picked 2.

## Design

- **State:** `~/.local/state/telegram-notify/away`. The file exists = Away mode on. The state
  survives a reboot (my call: what you set stays set).
- **Command:** `bin/telegram-away [on|off|toggle|status]`. It writes the state, shows a
  notification ("Telegram: on, you're away" / "Telegram: off"), and refreshes the bar widget.
- **Bar:** a plugin `abu.telegram-away`. A bell: lit (accent colour) while Away mode is on,
  dim and crossed out while it is off. A click toggles it. Same look as the other `abu.*` bar
  widgets.
- **Key:** one free key that toggles it (chosen in the plan, checked against `bindings.lua`).
- **Notify hook:** `telegram-notify.sh` exits at once without sending when Away mode is off.
  Nothing is queued: turns that finish while you are here are not sent later (my call;
  the user did not ask for a catch-up).
- **Replies still work.** The listener service is not changed: a reply to an earlier message,
  and `/threads`, `/to`, `/new`, `/clear`, keep working in both modes.
- **Into DictatorOS:** `telegram-notify.sh`, `telegram-format.py`, `telegram-listener.py` and
  the `telegram-claude-listener.service` unit move into the repo (`claude/hooks/`,
  `systemd/`). `install.sh` links them to where they are now (`~/.claude/hooks/`,
  `~/.config/systemd/user/`), so `~/.claude/settings.json` and the running service keep their
  paths. Credentials stay in `~/.config/telegram-notify.env`, never in the repo. The `.bak`
  copies are not moved.

## Non-goals

- Per-thread switches (the user's real need is "only when I'm away").
- Codex and OpenCode threads: they never notified, and still do not.
- Detecting presence automatically.

## Left to the builder

- `telegram-notify.sh` was edited on 2026-12-10 at 10:42 by another session: read that change
  before moving the file, and keep it.
- The plugin's exact icon and IPC wiring, following `omarchy-make-plugin` and the existing
  `abu.*` plugins.
