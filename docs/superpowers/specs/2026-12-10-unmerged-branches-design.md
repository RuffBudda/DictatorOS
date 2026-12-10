# Unmerged branches in the bar: design

Approved 2026-12-10. Phase 3 of the T3 Omarchy additions.

## Why

To see at a glance which branches are not merged into main on GitHub, across the repos
worked on in T3. Many branches are merged but never deleted (`oryx-vault-import` has 63
local branches, all merged), so a plain branch list buries the few that matter.

## Goals

- A bar count of unmerged branches, with a popup that lists them by repo.
- A graph of one repo's unmerged branches against main.
- Hidden while T3 Code is closed, like the other T3 widgets.

## Non-goals

- No deleting, merging, rebasing or pushing from the widget.
- No GitLab-style lanes drawn in QML.
- No per-repo settings.

## Anti-goals

- Merged branches showing up as unmerged. That would be noise, and noise is what this
  replaces.
- Network calls on every poll.

## Approaches

- **Custom QML graph window.** Closest to GitLab, but the most work to build and to keep
  working. It isn't needed to answer "what is unmerged".
- **Open lazygit.** Shows every branch, so the merged ones bury the unmerged ones. It
  isn't installed either.
- **Chosen: a filtered `git log --graph` in a terminal window** (tiled; this setup has no floating windows). It shows only that
  repo's unmerged branches against the default branch.

## Design

- **Repos:**
  - the `workspace_root` of every T3 project that isn't deleted or archived and is a git
    repo with an `origin` remote (read-only from `~/.t3/userdata/statev2.sqlite`)
  - plus `~/dotfiles`
  - deduplicated by real path
- **Default branch:** `origin/HEAD` if set, otherwise `origin/main`, otherwise
  `origin/master`.
- **Unmerged** means either of these, against that default branch:
  - a local branch with commits not in it (`git cherry` shows a `+`)
  - a remote-only branch (no local branch with the same name) with commits not in it
  - Patch-equal branches (squash merges) count as merged. The default branch itself is
    never listed.
- **Per branch, the helper reports:**
  - repo name and path
  - branch name
  - ahead and behind counts against the default branch
  - where the branch lives: `local` (never pushed), `remote` (GitHub only) or `both`
- **Helper:** `bin/git-unmerged` (stdlib Python, tests in `bin/tests`).
  - `git-unmerged count` prints `{"unmerged":N}`.
  - `git-unmerged list` prints `{"unmerged":N,"repos":[{name,path,default,branches:[...]}]}`.
  - `git-unmerged fetch` runs `git fetch --prune --quiet origin` for each repo in
    parallel, with a 30-second timeout per repo.
  - `git-unmerged graph <path>` prints a coloured `git log --graph --oneline --decorate`
    of the unmerged branches and the default branch, limited to commits since their
    merge bases. It waits for Enter when the output fits on one screen; otherwise it
    pages through `less -R`.
  - Errors print `{"error":...}` and exit 0. Bad arguments exit 2.
  - `GIT_UNMERGED_DB` overrides the database path, and `GIT_UNMERGED_EXTRA` overrides
    the extra repo list (colon-separated), for tests.
- **Plugin:** `abu.git-unmerged`.
  - **Bar:** a branch glyph and the count. Dim at 0. Hidden while T3 is closed (port
    3773 check, as in `abu.t3-orch`). Placed after `abu.t3-orch`, left of the clock.
  - **Polling:**
    - `count` every 60 s
    - `fetch` every 10 min, then `count`
    - `list` while the popup is open
  - **Popup:** "Unmerged branches", grouped by repo. Each row shows:
    - the branch name
    - ↑ahead ↓behind
    - ☁ for GitHub-only or ⚠ for never pushed
  - Clicking a repo or branch row opens a terminal (app id `dictatoros.git-unmerged`) running
    `git-unmerged graph <path>`.
  - The empty state reads "Everything is merged."

## Left to the builder

The glyph choice, the row styling (matching `abu.t3-orch`), and the exact terminal
command (`xdg-terminal-exec`).

Changed after the first build: the user found the `git log --graph` hard to read, so
`graph` printed one block per branch instead. The user then asked for a git-graph style
graph (coloured lanes, round corners), so `graph` now prints a one-line summary per
branch and then `git-graph --model unmerged` of the default branch and the unmerged
ones. The model uses 256-colour indices because the Omarchy theme maps the 16 named
colours to its accent. The per-branch blocks remain as the fallback when git-graph is
missing.
