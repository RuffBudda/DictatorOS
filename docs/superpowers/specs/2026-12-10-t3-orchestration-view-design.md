# T3 orchestration view

## Intent

T3 threads hand work to delegates (Codex, OpenCode, other Claude threads). Today the only
way to see what is running, on which model, and what failed is to open each thread. The user
wants that at a glance on the Omarchy bar, native to the desktop, without forking T3.

## Approaches

1. **Bar widget + popup panel (picked).** The bar shows how many delegates are running; click
   opens a tree of today's threads, their delegates, model and status. Same style as the
   Away bell and the alarm.
2. Panel only, opened by a key. Quieter, but running work is invisible until opened.
3. A separate window or web page. Room for history and filters, but one more window and not
   native.

## Design (approved 2026-12-10)

```
bar:  … 󰚩 2 …                (2 delegates running; dim when none)

panel:
  How much of T3 Code…                         Opus · running
   ├─ Review Telegram Away mode branch   gpt-6.2-sol · failed
   └─ Review … (Kimi)                    kimi-k3.1-pro · failed
  Fix login redirect                           Opus · done
   └─ Build auth tests                   gpt-6.2-sol · running ●
```

- **Data:** read-only from `~/.t3/userdata/statev2.sqlite`, as `t3-window --pick` does.
  Threads: `orchestration_v2_projection_threads` (`payload_json.lineage.parentThreadId`,
  `relationshipToParent` = `subagent`). Model and status: the thread's latest run in
  `orchestration_v2_projection_runs` (`payload_json.modelSelection.model`, `status`).
- **Panel rows:** top-level threads (not subagents) with activity in the last 24 hours, newest
  first, with their delegates nested under them (delegates of delegates too). Archived and
  deleted threads are left out.
- **Statuses:** running (accent, with a dot), failed (urgent), done = completed (dim),
  stopped = cancelled / interrupted / rolled back (dim).
- **Bar:** the number of delegates running now; dim and no number when none.
- **Refresh:** every 3 s while the panel is open; one cheap count every 10 s while closed.
- **Click a row:** opens that thread in its own window (`t3-window <thread id>`).

## Non-goals

Editing, cancelling or re-running delegates from the panel. History beyond 24 hours.
Workflow runs. Forking T3.

## Left to the builder

The exact glyph, row limits (my call: at most 15 top-level threads, 10 delegates each, with
"+N more"), and how the model id is shortened (my call: the part after the last `/`).
