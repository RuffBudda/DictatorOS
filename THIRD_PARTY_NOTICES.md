# Third-party notices

DictatorOS is MIT-licensed (see `LICENSE`). Some files are adapted from other
projects and keep their original licenses:

| Path | Based on | License |
|---|---|---|
| `omarchy/plugins/abu.agents`, `abu.clock`, `abu.lock`, `abu.notifications`, `abu.tray`, `abu.workspaces` | Built-in plugins of [Omarchy](https://github.com/basecamp/omarchy), Copyright (c) David Heinemeier Hansson | MIT |
| `omarchy/plugins/abu.openvpn` | [omarchy-openvpn-plugin](https://github.com/rmarchei/omarchy-openvpn-plugin), Copyright (c) 2026 rmarchei (its `LICENSE` is kept in that folder) | MIT |
| `packages/gnome-network-displays/` (PKGBUILD + `fix-autofree-crash.patch`) | [GNOME Network Displays](https://gitlab.gnome.org/GNOME/gnome-network-displays) and its AUR package | GPL-3.0-or-later (the patch is a change to GPL code and is distributed under the same license) |
| `hypr/*.lua` | Starting points copied from Omarchy's user config templates | MIT |

Third-party plugins that are only *installed* (not included here) are listed in
the README under "Third-party plugins"; their own licenses apply.
