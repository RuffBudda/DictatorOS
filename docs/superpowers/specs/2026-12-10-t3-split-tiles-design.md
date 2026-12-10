# T3 threads in split tiles

## Why
I work in several T3 Code threads at once: I type into some and watch others. T3 shows one
thread per window. Hyprland is already the split-screen system on this desktop (decree 1), so
each thread gets its own tile instead of a split inside T3.

## Goals
- A key opens the thread I am looking at in a new tile beside it.
- A second key opens a picker of recent threads, and the choice opens in a new tile.
- Every tile is a full, live T3: you can type, steer, stop and approve in each one.
- Tiles look and tile like the other DictatorOS windows: no title bar, red and black, the T3
  "Omarchy" theme.
- The T3 sidebar is hidden in tiles by default. The main T3 window keeps its own sidebar state.
- Everything lives in this repo and `install.sh` sets it up.

## Non-goals
A split inside one T3 window (this needs a fork of T3). Mobile. Threads on linked machines.
Speed work on T3.

## Anti-goals
- Floating windows, or a tile that takes focus when I did not ask for it.
- A second T3 server, or anything that listens on more than `127.0.0.1`.
- A change to T3 itself, or anything that a T3 update breaks without warning.

## Approaches
1. **Each thread in its own window, tiled by Hyprland (selected).** T3 serves its full interface
   at `http://127.0.0.1:3773`, and each thread has its own URL:
   `/<environmentId>/<threadId>`. No fork, and updates do not break it. Each tile costs memory,
   and each has its own sidebar (hidden by default, see below).
2. **A split inside T3 (fork).** One sidebar and shared focus, but I must maintain a fork of a
   project that releases every few days and refuses outside features. Rejected for now. Look at
   it again if approach 1 annoys me after a week.
3. **T3's right panel** (`sideThreadOpenTarget: "panel"`). It exists today, but shows only two
   threads in a narrow panel. Rejected.

## Design
- **`bin/t3-tile`**, linked to `~/.local/bin/t3-tile` by `install.sh`.
  - `t3-tile <threadId | thread URL | t3-thread:// link>` opens that thread in a new tile.
  - `t3-tile` without an argument uses the thread reference on the clipboard. T3's
    "copy thread reference" (`mod+shift+c`) puts it there.
  - `t3-tile --pick` shows recent threads (title, project) in fzf in a terminal tile. The
    choice opens in a new tile. (Walker is not installed on Omarchy 4.6, and the shell has no
    generic picker. A shell plugin can replace fzf later.) The list comes from a read-only
    query of `~/.t3/userdata/statev2.sqlite`, because the `t3` CLI only lists one project's
    threads.
  - It builds `http://127.0.0.1:3773/<environmentId>/<threadId>`. The environment id comes from
    `~/.t3/userdata/environment-id`.
  - It opens the URL with `omarchy-launch-webapp`-style Chromium `--app`, with its own profile
    (`--user-data-dir=~/.local/state/t3-tiles`) and its own window class.
- **Own browser profile.** T3 keeps the sidebar state in localStorage, which all windows of one
  profile share. Hide the sidebar once in a tile (`mod+b`); every tile then keeps it hidden,
  and the main window is not changed. If T3 asks this profile to sign in, that happens once.
- **Keys** in `hypr/bindings.lua`: one for "this thread in a new tile", one for the picker. The
  builder picks free keys from `omarchy menu keybindings --print` and lists them in the README.
- **Window rules** in `hypr/tiling.lua`: the tile class tiles and gets no title bar, as the other
  web apps do.
- **README**: a decree-style line and the keys.

## Checks before building (the builder does these first)
1. Does a plain browser window at `127.0.0.1:3773` need a sign-in or pairing (`t3 pair`)?
2. What exactly does "copy thread reference" put on the clipboard?
3. Which source lists recent threads across all projects for the picker: the `t3` CLI, or a
   read-only query of `statev2.sqlite`? Prefer the CLI, because the database layout can change.
4. Does the same thread open in two windows at once without problems?
5. How much memory does one tile use?

## Left to the builder
The key choices, the window class name, the Walker layout of the picker, and a test in
`bin/tests` for the URL building.

## Later phases (each gets its own design)
2. An orchestration view (thread → delegates → model → status), with a Telegram on/off
   switch for each thread. The Telegram hook now lives in `~/.claude/hooks`; that phase moves
   it into this repo.
3. A GitLab-style branch graph that compares local branches with GitHub.
