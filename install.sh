#!/bin/bash
# User-level dotfiles installer. Safe to re-run any time.
# Existing files are backed up to <file>.bak.<timestamp> before being linked.
# For boot/login-screen changes run:  sudo ~/dotfiles/system/install.sh
set -euo pipefail
DOT="$(cd "$(dirname "$0")" && pwd)"
ts=$(date +%s)

link() {  # link <source-in-dotfiles> <target>
  local src="$DOT/$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -L $dst && $(readlink "$dst") == "$src" ]]; then return; fi
  if [[ -e $dst || -L $dst ]]; then mv "$dst" "$dst.bak.$ts"; echo "backed up $dst"; fi
  ln -s "$src" "$dst"; echo "linked $dst"
}

link hypr/bindings.lua                         ~/.config/hypr/bindings.lua
link hypr/monitors.lua                         ~/.config/hypr/monitors.lua
link hypr/input.lua                            ~/.config/hypr/input.lua
link hypr/looknfeel.lua                        ~/.config/hypr/looknfeel.lua
link hypr/hyprland.lua                         ~/.config/hypr/hyprland.lua
link hypr/tiling.lua                           ~/.config/hypr/tiling.lua
link hypr/contain.lua                          ~/.config/hypr/contain.lua
link hypr/shellfix.lua                         ~/.config/hypr/shellfix.lua
link hypr/mic.lua                              ~/.config/hypr/mic.lua
link applications/nwg-displays.desktop          ~/.local/share/applications/nwg-displays.desktop
link applications/vpn-new.desktop               ~/.local/share/applications/vpn-new.desktop
link applications/rmdesk.desktop                ~/.local/share/applications/rmdesk.desktop
link applications/nodeterm.desktop              ~/.local/share/applications/nodeterm.desktop
link applications/opencode.desktop              ~/.local/share/applications/opencode.desktop
link applications/RQuickShare.desktop           ~/.local/share/applications/RQuickShare.desktop
link applications/com.anthropic.Claude.desktop  ~/.local/share/applications/com.anthropic.Claude.desktop
link applications/claude-wo.desktop             ~/.local/share/applications/claude-wo.desktop
link applications/omarchy-agent-claude.desktop  ~/.local/share/applications/omarchy-agent-claude.desktop
link applications/claude-code-wo.desktop        ~/.local/share/applications/claude-code-wo.desktop
link autostart/RQuickShare.desktop              ~/.config/autostart/RQuickShare.desktop
link icons/rmdesk.svg                           ~/.local/share/icons/hicolor/scalable/apps/rmdesk.svg
link icons/hicolor/256x256/apps/nodeterm.png    ~/.local/share/icons/hicolor/256x256/apps/nodeterm.png
link icons/hicolor/256x256/apps/opencode.png    ~/.local/share/icons/hicolor/256x256/apps/opencode.png
link hypr/xdph.conf                            ~/.config/hypr/xdph.conf
# Command-line tools kept by mise. Not named config.toml here: mise would read it as a project config.
link mise/global.toml                          ~/.config/mise/config.toml
# Outfit for the bar, menus and notifications; Geist Mono for terminals (both installed by apps.sh).
link fontconfig/60-dictatoros-fonts.conf       ~/.config/fontconfig/conf.d/60-dictatoros-fonts.conf
if [[ $(fc-list "GeistMono Nerd Font") ]]; then
  for f in ~/.config/{alacritty/alacritty.toml,ghostty/config,foot/foot.ini}; do
    if [[ -f $f ]]; then sed --follow-symlinks -i 's/JetBrainsMono Nerd Font/GeistMono Nerd Font/' "$f"; fi
  done
fi
link omarchy/shell.json                        ~/.config/omarchy/shell.json
link omarchy/extensions/omarchy-menu.jsonc      ~/.config/omarchy/extensions/omarchy-menu.jsonc
link omarchy/branding/about.txt                ~/.config/omarchy/branding/about.txt
link omarchy/branding/screensaver.txt          ~/.config/omarchy/branding/screensaver.txt
link omarchy/hooks/theme-set.d/black-background ~/.config/omarchy/hooks/theme-set.d/black-background
link omarchy/hooks/post-update.d/dotfiles-check.hook ~/.config/omarchy/hooks/post-update.d/dotfiles-check.hook
link omarchy/plugins/abu.notifications         ~/.config/omarchy/plugins/abu.notifications
link omarchy/plugins/abu.alttab              ~/.config/omarchy/plugins/abu.alttab
link omarchy/plugins/abu.taskview            ~/.config/omarchy/plugins/abu.taskview
[[ -d ~/Projects/omarchy-spotlight ]] && ln -sfn ~/Projects/omarchy-spotlight ~/.config/omarchy/plugins/io.github.ruffbudda.spotlight  # Spotlight runs from its own repo
link omarchy/plugins/abu.desktop-osd         ~/.config/omarchy/plugins/abu.desktop-osd
link omarchy/plugins/abu.workspaces          ~/.config/omarchy/plugins/abu.workspaces
link omarchy/plugins/abu.tray                ~/.config/omarchy/plugins/abu.tray
link omarchy/plugins/abu.clock               ~/.config/omarchy/plugins/abu.clock
link omarchy/plugins/abu.lock                ~/.config/omarchy/plugins/abu.lock
link omarchy/plugins/abu.github-graph        ~/.config/omarchy/plugins/abu.github-graph
link omarchy/plugins/abu.openvpn             ~/.config/omarchy/plugins/abu.openvpn
[[ -d ~/Projects/omarchy-sticky-notes ]] && ln -sfn ~/Projects/omarchy-sticky-notes ~/.config/omarchy/plugins/io.github.ruffbudda.sticky-notes  # sticky notes run from their own repo
link omarchy/plugins/abu.wallpaper-fade      ~/.config/omarchy/plugins/abu.wallpaper-fade
[[ -d ~/Projects/omarchy-print-jobs ]] && ln -sfn ~/Projects/omarchy-print-jobs ~/.config/omarchy/plugins/io.github.ruffbudda.print-jobs  # print jobs run from their own repo
[[ -d ~/Projects/omarchy-display-switcher ]] && ln -sfn ~/Projects/omarchy-display-switcher ~/.config/omarchy/plugins/io.github.ruffbudda.display-switcher  # Super+P display switcher runs from its own repo
link omarchy/plugins/abu.telegram-away      ~/.config/omarchy/plugins/abu.telegram-away
link omarchy/plugins/abu.t3-orch            ~/.config/omarchy/plugins/abu.t3-orch
link omarchy/plugins/abu.needs-you         ~/.config/omarchy/plugins/abu.needs-you
link omarchy/plugins/abu.git-unmerged       ~/.config/omarchy/plugins/abu.git-unmerged
# Telegram: Claude's Stop hook, its formatter and the reply listener. Credentials stay in ~/.config/telegram-notify.env.
link claude/hooks/telegram-notify.sh            ~/.claude/hooks/telegram-notify.sh
link claude/hooks/telegram-format.py            ~/.claude/hooks/telegram-format.py
link claude/hooks/telegram-listener.py          ~/.claude/hooks/telegram-listener.py
# abu.agents is generated: Omarchy's agents panel without "Make something cool".
"$DOT/bin/agents-panel-clone" --check || "$DOT/bin/agents-panel-clone" || echo "abu.agents was not refreshed (see above)"
[[ -d $DOT/omarchy/plugins/abu.agents ]] && link omarchy/plugins/abu.agents ~/.config/omarchy/plugins/abu.agents
# Red icons for apps outside Omarchy's icon set, and no install suggestions in the launcher.
"$DOT/bin/icons-red" >/dev/null 2>&1 || echo "icons-red failed"
"$DOT/bin/menu-hide-installs" --check || echo "Omarchy has new install suggestions: run bin/menu-hide-installs and commit"
# One OpenCode in the launcher (applications/opencode.desktop), not Omarchy 4.6's second one.
rm -f ~/.local/share/applications/omarchy-agent-opencode.desktop ~/.local/share/applications/omarchy-agent-pi.desktop
link omarchy/plugins/abu.downloads           ~/.config/omarchy/plugins/abu.downloads
link omarchy/plugins/abu.optimizer            ~/.config/omarchy/plugins/abu.optimizer
link omarchy/plugins/abu.agent-desk           ~/.config/omarchy/plugins/abu.agent-desk
[[ -d ~/Projects/omarchy-alarm ]] && ln -sfn ~/Projects/omarchy-alarm ~/.config/omarchy/plugins/io.github.ruffbudda.alarm  # the alarm runs from its own repo
link omarchy/themes/red                      ~/.config/omarchy/themes/red
link fastfetch/config.jsonc                    ~/.config/fastfetch/config.jsonc
link bin/fetch                                ~/.local/bin/fetch
link bin/fetch                                ~/.local/bin/neofetch
link bin/crown                                ~/.local/bin/crown
link bin/needs-you                            ~/.local/bin/needs-you
link bin/downloads-host                       ~/.local/bin/downloads-host
link bin/t3-window                            ~/.local/bin/t3-window
link bin/telegram-away                        ~/.local/bin/telegram-away
link bin/t3-orch                              ~/.local/bin/t3-orch
link bin/git-unmerged                         ~/.local/bin/git-unmerged
link bin/t3-archive-plan                      ~/.local/bin/t3-archive-plan
link bin/t3-clear-cache                       ~/.local/bin/t3-clear-cache
link git-graph/models/unmerged.toml             ~/.config/git-graph/models/unmerged.toml

chmod +x "$DOT"/bin/*

# Downloads in the bar: the downloads-bridge extension talks to bin/downloads-host.
NMH=~/.config/chromium/NativeMessagingHosts
mkdir -p "$NMH"
sed "s#@HOST_PATH@#$HOME/.local/bin/downloads-host#" "$DOT/chromium/NativeMessagingHosts/dev.abu.downloads.json" >"$NMH/dev.abu.downloads.json"

# ── Agent desktops (desktop-mcp): an MCP server for Claude, Codex and OpenCode ──
# Packages come from apps.sh; /dev/uinput access from system/install.sh (6d).
MCP="$DOT/desktop-mcp/server.js"
chmod +x "$DOT/desktop-mcp/bin/desktop-mcp-ctl"
if command -v npm >/dev/null; then
  if [[ ! -d $DOT/desktop-mcp/node_modules ]]; then
    npm ci --prefix "$DOT/desktop-mcp" --omit=dev --no-audit --no-fund --silent \
      && echo "desktop-mcp: dependencies installed" || echo "desktop-mcp: npm ci failed (offline?)"
  fi
  # Claude Code
  if command -v claude >/dev/null; then
    if ! claude mcp get desktop 2>/dev/null | grep -qF "$MCP"; then
      claude mcp remove desktop -s user >/dev/null 2>&1 || true
      claude mcp add --scope user desktop -e DESKTOP_MCP_LABEL=Claude -- node "$MCP" >/dev/null \
        && echo "desktop-mcp: registered with Claude Code"
    fi
  fi
  # Codex (~/.codex/config.toml) and OpenCode (~/.config/opencode/opencode.json)
  python3 -I - "$MCP" <<'PY5'
import json, os, re, sys
mcp = sys.argv[1]
p = os.path.expanduser("~/.codex/config.toml")
if os.path.isdir(os.path.dirname(p)):
    s = open(p).read() if os.path.exists(p) else ""
    # Drop any old [mcp_servers.desktop] / [mcp_servers.desktop.env] tables.
    s = re.sub(r'(?ms)^\[mcp_servers\.desktop(\.env)?\]\n.*?(?=^\[|\Z)', "", s).rstrip() + "\n"
    s += ('\n[mcp_servers.desktop]\ncommand = "node"\nargs = [%s]\nstartup_timeout_sec = 20\n'
          'tool_timeout_sec = 60\n\n[mcp_servers.desktop.env]\nDESKTOP_MCP_LABEL = "Codex"\n' % json.dumps(mcp))
    old = open(p).read() if os.path.exists(p) else None
    if old != s:
        open(p, "w").write(s); print("desktop-mcp: registered with Codex")
p = os.path.expanduser("~/.config/opencode/opencode.json")
if os.path.isdir(os.path.dirname(p)):
    d = json.load(open(p)) if os.path.exists(p) else {"$schema": "https://opencode.ai/config.json"}
    want = {"type": "local", "command": ["node", mcp], "environment": {"DESKTOP_MCP_LABEL": "OpenCode"}}
    servers = d.setdefault("mcp", {}).setdefault("servers", {})  # OpenCode v2 layout
    if servers.get("desktop") != want:
        servers["desktop"] = want
        json.dump(d, open(p, "w"), indent=2); print("desktop-mcp: registered with OpenCode")
PY5
fi

# ── Project folders: every code repository lives in ~/Projects ──
# T3 Code always creates new projects in ~/.t3/projects and has no setting for
# it, so that path becomes a link to ~/Projects.
mkdir -p ~/Projects
if [[ -d ~/.t3 && ! -L ~/.t3/projects ]]; then
  if [[ ! -e ~/.t3/projects ]] || rmdir ~/.t3/projects 2>/dev/null; then
    ln -s ~/Projects ~/.t3/projects && echo "T3 Code: new projects go to ~/Projects"
  else
    echo "T3 Code: ~/.t3/projects is not empty; move its folders to ~/Projects, then re-run"
  fi
fi

# ── Agent skills: one shared folder (~/.agents/skills) for every coding agent ──
# Claude Code gets its skills from the Claude account sync. The other agents
# (Codex, Cursor, OpenCode, Gemini, Grok) do not, so the portable ones are copied
# to ~/.agents/skills and linked into each agent's own folder. They are copies,
# because the sync folders are renamed on every sync; to refresh one, delete
# its folder in ~/.agents/skills and re-run this script.
SKILLS=~/.agents/skills
mkdir -p "$SKILLS"
# Not shared: skills that need Claude's own apps and tools, and using-superpowers,
# which makes an agent check for skills on every turn instead of doing its task.
SKILLS_SKIP=" built-in-browser chrome-browser computer-use docs google-workspace import-memory"
SKILLS_SKIP+=" morning deep-research using-superpowers diagnosing-superpowers "
share_skills() {  # share_skills <folder that holds skill folders>
  local dir name
  for dir in "$1"/*/; do
    name=$(basename "$dir")
    [[ -f $dir/SKILL.md && $SKILLS_SKIP != *" $name "* && ! -e $SKILLS/$name ]] || continue
    cp -r "$dir" "$SKILLS/$name" && echo "agent skill: $name"
  done
}
sync=$(ls -dt ~/.claude/skills/synced/*/ 2>/dev/null | head -1)          # newest account sync
[[ -n $sync ]] && share_skills "${sync%/}"
sp=$(ls -dt ~/.claude/plugins/synced/*/*/skills/brainstorming 2>/dev/null | head -1)  # Superpowers plugin
[[ -n $sp ]] && share_skills "$(dirname "$sp")"
if command -v omakit >/dev/null && [[ ! -e $SKILLS/omakit ]]; then omakit skill install >/dev/null; fi
[[ -d $SKILLS/omakit && -d ~/.claude ]] && mkdir -p ~/.claude/skills && ln -sfn "$SKILLS/omakit" ~/.claude/skills/omakit
# Private agent rules (Claude, Codex, OpenCode). Skipped without access to the repo.
RULES=~/Projects/agent-rules
if [[ ! -d $RULES ]] && command -v gh >/dev/null && gh repo view RuffBudda/agent-rules >/dev/null 2>&1; then
  mkdir -p ~/Projects && gh repo clone RuffBudda/agent-rules "$RULES" || echo "agent rules: download failed, skipped"
fi
[[ -x $RULES/install.sh ]] && { "$RULES/install.sh" || echo "agent rules: install failed, skipped"; }
# Grok reads ~/.agents/skills itself; the others get one link for each skill.
for agent_dir in ~/.codex ~/.cursor ~/.config/opencode ~/.gemini; do
  [[ -d $agent_dir ]] || continue
  mkdir -p "$agent_dir/skills"
  for dir in "$SKILLS"/*/; do
    name=$(basename "$dir")
    [[ -e $agent_dir/skills/$name || -L $agent_dir/skills/$name ]] || ln -s "$SKILLS/$name" "$agent_dir/skills/$name"
  done
done

# ── Idle clean-up: stop test servers and Docker after 2 hours without activity ──
# bin/agent-idle-stop runs every 10 minutes. To keep something running, add a
# line to ~/.config/agent-idle-stop/keep (see the script).
UNITS=~/.config/systemd/user
mkdir -p "$UNITS"
cat >"$UNITS/agent-idle-stop.service" <<UNIT
[Unit]
Description=Stop test servers and Docker containers after 2 hours without activity

[Service]
Type=oneshot
ExecStart=$DOT/bin/agent-idle-stop
UNIT
cat >"$UNITS/agent-idle-stop.timer" <<'UNIT'
[Unit]
Description=Check every 10 minutes for idle test servers and containers

[Timer]
OnBootSec=10min
OnUnitActiveSec=10min

[Install]
WantedBy=timers.target
UNIT
systemctl --user daemon-reload 2>/dev/null && systemctl --user enable --now agent-idle-stop.timer >/dev/null 2>&1 || true

# ── HTML files open like links: in Chromium on the current workspace ──
# (omarchy-overrides/bin/omarchy-launch-browser)
xdg-mime default omarchy-browser.desktop text/html || true

# ── Red icons for new apps: run bin/icons-red after each app install ──
# Waits for pacman to finish, so the new app's icon is on disk.
cat >"$UNITS/icons-red.service" <<UNIT
[Unit]
Description=Make red icons for newly installed apps

[Service]
Type=oneshot
ExecStartPre=-/usr/bin/timeout 600 /bin/bash -c 'sleep 3; while [ -e /var/lib/pacman/db.lck ]; do sleep 1; done'
ExecStart=$DOT/bin/icons-red
UNIT
cat >"$UNITS/icons-red.path" <<'UNIT'
[Unit]
Description=Watch for newly installed apps

[Path]
PathChanged=/usr/share/applications
PathChanged=%h/.local/share/applications

[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload 2>/dev/null && systemctl --user enable --now icons-red.path >/dev/null 2>&1 || true

# ── Telegram reply listener: routes Telegram replies back to T3 threads ──
listener_unit=$(cat <<UNIT
[Unit]
Description=Forward Telegram replies to T3 Code threads as prompts
After=network-online.target

[Service]
ExecStart=$DOT/claude/hooks/telegram-listener.py
Environment=PATH=%h/.local/bin:/usr/local/bin:/usr/bin:/bin
Restart=always
RestartSec=10

[Install]
WantedBy=default.target
UNIT
)
# Restart the listener only when its unit changed, not on every run.
if [[ "$(cat "$UNITS/telegram-claude-listener.service" 2>/dev/null)" != "$listener_unit" ]]; then
  printf '%s\n' "$listener_unit" >"$UNITS/telegram-claude-listener.service"
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable telegram-claude-listener.service >/dev/null 2>&1 || true
  systemctl --user try-restart telegram-claude-listener.service 2>/dev/null || true
  echo "updated telegram-claude-listener.service"
fi

# ── Chromium: tabs on the left + black search-only new tab page ──
# (Colours come from the Red theme's chromium.theme; policies from system/install.sh.)
FLAGS=~/.config/chromium-flags.conf
if [[ -f $FLAGS ]]; then
  # Omarchy's yt-dlp extension needs yt-dlp, which apps.sh removes.
  sed -i 's#,/usr/share/omarchy/default/chromium/extensions/yt-dlp##' "$FLAGS"
  grep -q '^--enable-features=' "$FLAGS" || echo '--enable-features=VerticalTabs' >>"$FLAGS"
  sed -i '/^--enable-features=/{/VerticalTabs/!s/$/,VerticalTabs/}' "$FLAGS"
  grep -q '^--load-extension=' "$FLAGS" || echo "--load-extension=$DOT/chromium/blank-newtab" >>"$FLAGS"
  grep -q "$DOT/chromium/blank-newtab" "$FLAGS" || sed -i "s#^--load-extension=.*#&,$DOT/chromium/blank-newtab#" "$FLAGS"
  grep -q "$DOT/chromium/outlook-red" "$FLAGS" || sed -i "s#^--load-extension=.*#&,$DOT/chromium/outlook-red#" "$FLAGS"
  grep -q "$DOT/chromium/downloads-bridge" "$FLAGS" || sed -i "s#^--load-extension=.*#&,$DOT/chromium/downloads-bridge#" "$FLAGS"
  echo "Chromium flags: vertical tabs, new tab page"
fi
# Turn vertical tabs on in the profile (only while Chromium is closed, as it
# rewrites its Preferences file on exit).
PREFS=~/.config/chromium/Default/Preferences
if [[ -f $PREFS ]] && ! pgrep -x chromium >/dev/null; then
  python3 -I - "$PREFS" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
d.setdefault("vertical_tabs", {})["enabled"] = True
ntp = d.setdefault("ntp", {})
ntp["shortcust_visible"] = False          # (sic) Chromium's pref name
ntp["animated_doodles_enabled"] = False
json.dump(d, open(p, "w"), separators=(",", ":"))
PY
  echo "Chromium: vertical tabs on"
fi

# ── Obsidian: "Ask the Vault" (local AI over your notes, via Ollama) ──
# Linked into every vault Obsidian knows about, and enabled there.
if [[ -f ~/.config/obsidian/obsidian.json ]]; then
  while IFS= read -r vault; do
    [[ -d $vault/.obsidian ]] || continue
    mkdir -p "$vault/.obsidian/plugins"
    ln -sfn "$DOT/obsidian/vault-ask" "$vault/.obsidian/plugins/dictatoros-vault-ask"
    python3 -I - "$vault/.obsidian/community-plugins.json" <<'PY2'
import json, os, sys
p = sys.argv[1]; d = json.load(open(p)) if os.path.exists(p) else []
if "dictatoros-vault-ask" not in d: d.append("dictatoros-vault-ask")
json.dump(d, open(p, "w"))
PY2
    # Heading colours snippet (enabled in appearance.json)
    mkdir -p "$vault/.obsidian/snippets"
    ln -sfn "$DOT/obsidian/snippets/dictatoros-headings.css" "$vault/.obsidian/snippets/dictatoros-headings.css"
    python3 -I - "$vault/.obsidian/appearance.json" <<'PY3'
import json, os, sys
p = sys.argv[1]; d = json.load(open(p)) if os.path.exists(p) else {}
s = d.get("enabledCssSnippets") or []
if "dictatoros-headings" not in s: s.append("dictatoros-headings")
d["enabledCssSnippets"] = s
json.dump(d, open(p, "w"), indent=2)
PY3
    # Pasted images go to Attachments/ (hidden in the file explorer by the snippet)
    python3 -I - "$vault/.obsidian/app.json" <<'PY4'
import json, os, sys
p = sys.argv[1]; d = json.load(open(p)) if os.path.exists(p) else {}
d.setdefault("attachmentFolderPath", "Attachments")
json.dump(d, open(p, "w"), indent=2)
PY4
    echo "Obsidian: Ask the Vault + heading colours in $vault"
  done < <(jq -r '.vaults | values[].path' ~/.config/obsidian/obsidian.json 2>/dev/null)
fi

# ── WHOOP rings (OmaWhoop shell plugin, from its own repo) ──
# Reinstalled if missing; the sign-in in ~/.config/whoop survives, so the rings
# come back on their own. First time only: run its whoop-auth (see README).
if command -v omarchy >/dev/null; then
  if [[ ! -d ~/.config/omarchy/plugins/ruffbudda.whoop ]]; then
    omarchy plugin add https://github.com/RuffBudda/OmaWhoop.git --enable --yes \
      && echo "WHOOP rings plugin installed" || echo "WHOOP rings plugin: install failed (offline?)"
  elif ! omarchy plugin list 2>/dev/null | grep -q '^ruffbudda.whoop .*enabled'; then
    omarchy plugin enable ruffbudda.whoop >/dev/null && echo "WHOOP rings plugin enabled"
  fi
  # Same distance from the edge as the windows (gaps_out in hypr/looknfeel.lua).
  if [[ ! -f ~/.config/whoop/widget.json ]]; then
    mkdir -p ~/.config/whoop && printf '{ "offsetX": -5, "offsetY": -5 }\n' > ~/.config/whoop/widget.json
  fi
  [[ -f ~/.config/whoop/tokens.json ]] || echo "WHOOP: not signed in yet; run ~/.config/omarchy/plugins/ruffbudda.whoop/scripts/whoop-auth"
fi

# ── Bluetooth (Legion 5 15AHP11): the RTL8852BD radio needs a root-level fix ──
if grep -qs b853 /sys/bus/usb/devices/*/idProduct && [[ ! -f /usr/lib/firmware/rtl_bt/rtl8852bd_eco4.bin ]]; then
  echo "Bluetooth: not set up. Put Lenovo's Bluetooth driver (.exe) in ~/Downloads, then: sudo ~/dotfiles/system/install.sh"
fi

# ── Default apps ────────────────────────────────────────────
# Folders and file pickers: Omarchy's Files (Folio), set by Omarchy itself.
# PDFs: use Papers instead of a browser/file-manager fallback.
xdg-mime default org.gnome.Papers.desktop application/pdf 2>/dev/null || true
# ONLYOFFICE draws its own title bar with a shadow margin, which looks like a
# window inside a window when tiled. Use the system frame (Hyprland's border).
oo=~/.config/onlyoffice/DesktopEditors.conf
if [[ -f $oo ]]; then
  grep -q '^titlebar=' "$oo" && sed -i 's/^titlebar=.*/titlebar=system/' "$oo" || sed -i '0,/^\[General\]/s//[General]\ntitlebar=system/' "$oo"
fi
# Office documents open in ONLYOFFICE.
xdg-mime default onlyoffice-desktopeditors.desktop \
  application/vnd.openxmlformats-officedocument.wordprocessingml.document application/msword \
  application/vnd.oasis.opendocument.text application/rtf \
  application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.ms-excel \
  application/vnd.oasis.opendocument.spreadsheet text/csv \
  application/vnd.openxmlformats-officedocument.presentationml.presentation application/vnd.ms-powerpoint \
  application/vnd.oasis.opendocument.presentation 2>/dev/null || true

# Apply now
omarchy-theme-bg-set "$DOT/backgrounds/red-stripes.png" || true
if command -v hyprctl >/dev/null; then
  hyprctl reload >/dev/null && hyprctl configerrors
fi
echo "Done. Run 'omarchy restart shell' if toast changes don't show up."

