#!/bin/bash
# App selection on top of a fresh Omarchy install. Safe to re-run.
# Prompts for sudo for package changes (run it in a terminal).
set -euo pipefail

# ── Packages to remove ─────────────────────────────────────
REMOVE_PKGS=(
  # apps
  kdenlive obs-studio pinta xournalpp cliamp aether
  localsend gliff superwhisper-bin owe disktree-bin yt-dlp
  flea                      # the file manager is Omarchy's Files (Folio, Super+E)
  libreoffice-fresh         # the office suite is ONLYOFFICE (onlyoffice-bin, below)
  fantasi flowtunes         # Omarchy 4.6 local-model apps (images, music): not in use
  pi-coding-agent           # Omarchy 4.6 Pi agent: not in use
  # terminal / developer extras
  tobi-try lazygit ttfx     # (herdr stays: Omarchy starts its server at login)
  ruby rubygems mariadb-libs postgresql-libs
  # Chinese/Japanese/Korean input add-ons (the fcitx5 core stays: Omarchy uses it
  # for Shift+CapsLock compose sequences)
  fcitx5-chewing fcitx5-chinese-addons fcitx5-hangul fcitx5-mozc fcitx5-table-extra
  # hardware helpers this laptop doesn't need
  asdcontrol qemu-user-static-binfmt
)
# Intel microcode is only useless on AMD CPUs; keep it anywhere else.
grep -q AuthenticAMD /proc/cpuinfo && REMOVE_PKGS+=(intel-ucode)

# ── Packages to add ────────────────────────────────────────
ADD_PKGS=(claude-desktop fwupd blender speedtest-cli  # claude-desktop comes from the omarchy repo
          libqalculate                               # sums in Spotlight (abu.spotlight)
          gtk4-layer-shell python-gobject python-opengl python-cairo)  # screensaver (bin/red-rain)
AUR_PKGS=(stremio windterm-bin chiaki-ng onlyoffice-bin)  # built from the AUR with yay

# Agent desktops (desktop-mcp): nested sway desktops, pointer/keyboard control,
# OCR and accessibility for credential redaction, Node.js for the server.
AGENT_PKGS=(sway ydotool grim wtype wl-clipboard tesseract tesseract-data-eng
            python-gobject at-spi2-core nodejs npm)

# rmdesk (reMarkable app) runtime libraries
RMDESK_PKGS=(pyside6 python-paramiko python-keyring python-opencv python-numpy
             python-requests python-websocket-client python-pytest python-pytest-qt)

# Fonts: Office metric-compatible (Calibri → Carlito, Cambria → Caladea,
# Arial/Times/Courier → Liberation + Croscore) and common Google/web fonts.
FONT_PKGS=(
  ttf-carlito ttf-caladea ttf-liberation ttf-croscore ttf-dejavu
  ttf-roboto ttf-roboto-mono ttf-opensans ttf-lato ttf-montserrat ttf-nunito
  ttf-fira-sans ttf-fira-mono ttf-fira-code ttf-ubuntu-font-family ttf-droid
  inter-font ttf-ibm-plex adobe-source-sans-fonts adobe-source-serif-fonts
  adobe-source-code-pro-fonts ttf-sourcecodepro-nerd noto-fonts-extra
  ttf-anonymous-pro ttf-inconsolata ttf-cascadia-code ttf-jetbrains-mono ttf-hack
  otf-geist-mono-nerd
  gnu-free-fonts tex-gyre-fonts ttf-bitstream-vera ttf-cormorant otf-libertinus
  ttf-linux-libertine
)

# Add first, and mark rmdesk's libraries as explicitly installed, so the
# removals below can't take them out as orphaned dependencies.
omarchy-pkg-add "${ADD_PKGS[@]}" "${RMDESK_PKGS[@]}" "${AGENT_PKGS[@]}" "${FONT_PKGS[@]}"
sudo pacman -D --asexplicit "${RMDESK_PKGS[@]}" "${AGENT_PKGS[@]}" >/dev/null
omarchy-pkg-aur-add "${AUR_PKGS[@]}"
omarchy-pkg-drop "${REMOVE_PKGS[@]}"

# Superwhisper leaves a daemon and settings behind after the package is gone.
pkill -x superwhisper 2>/dev/null || true
rm -rf ~/.config/superwhisper ~/.local/share/superwhisper ~/.cache/superwhisper

# ── WindTerm: keep profiles in ~/.config, hide systemd OSC 3008 escapes ──
# The package's profiles.config points at the read-only install dir, so saving fails.
WT_CFG=/usr/lib/windterm/profiles.config
if [[ -f $WT_CFG ]] && ! grep -q '/.config/windterm' "$WT_CFG"; then
  mkdir -p ~/.config/windterm
  printf '{\n    "path" : "%s"\n}\n' "$HOME/.config/windterm" | sudo tee "$WT_CFG" >/dev/null
fi
# WindTerm prints systemd's prompt context escapes as raw text; no-op the hooks there.
if ! grep -q '__systemd_osc_context_ps0() { :; }' ~/.bashrc; then
  cat >> ~/.bashrc <<'BASHRC'

# WindTerm doesn't understand systemd's OSC 3008 context escapes and prints them raw,
# so turn the hooks from /etc/profile.d/80-systemd-osc-context.sh into no-ops there.
if [[ $(</proc/$PPID/comm) == WindTerm ]]; then
  __systemd_osc_context_precmdline() { :; }
  __systemd_osc_context_ps0() { :; }
fi
BASHRC
fi

# ── Google Fonts not packaged in Arch (from github.com/google/fonts) ──
GOOGLE_FONTS=(raleway playfairdisplay merriweather poppins worksans crimsontext oswald
              ptsans ptserif rubik mulish dmsans karla barlow quicksand josefinsans
              librebaskerville ebgaramond lora spacegrotesk manrope bebasneue archivo
              outfit nunitosans firasans sourcesans3 notosans)
GF_DIR=~/.local/share/fonts/google
if [[ -z $(ls -A "$GF_DIR" 2>/dev/null) ]]; then
  tmp=$(mktemp -d)
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/google/fonts.git "$tmp/gf"
  git -C "$tmp/gf" sparse-checkout set "${GOOGLE_FONTS[@]/#/ofl/}"
  mkdir -p "$GF_DIR"
  find "$tmp/gf/ofl" -name '*.ttf' -exec cp {} "$GF_DIR/" \;
  rm -rf "$tmp"
  fc-cache -f >/dev/null
  echo "Google Fonts: $(ls "$GF_DIR" | wc -l) files in $GF_DIR"
fi

# ── Web apps ───────────────────────────────────────────────
REMOVE_WEBAPPS=(Basecamp X Discord HEY "Google Contacts" "Google Maps" "Google Messages" "Google Photos"
                Word PowerPoint Excel SharePoint OneDrive)
for app in "${REMOVE_WEBAPPS[@]}"; do
  [[ -f ~/.local/share/applications/$app.desktop ]] && OMARCHY_REMOVE_NOTIFY=false omarchy-webapp-remove "$app"
done

# Keep Omarchy's WhatsApp and Zoom launchers (copied in if missing).
for app in WhatsApp Zoom; do
  src="/usr/share/omarchy/applications/$app.desktop"
  if [[ -f $src && ! -f ~/.local/share/applications/$app.desktop ]]; then
    cp "$src" ~/.local/share/applications/ && echo "added web app $app"
  fi
done

ICONS=https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png
add_webapp() {  # add_webapp <name> <url> <icon>
  [[ -f ~/.local/share/applications/$1.desktop ]] && return
  omarchy-webapp-install "$1" "$2" "$ICONS/$3.png"
  echo "added web app $1"
}
add_webapp Outlook    "https://outlook.office.com/mail/"          microsoft-outlook
add_webapp "Outlook Calendar" "https://outlook.office.com/calendar/" microsoft-365
add_webapp Teams     "https://teams.microsoft.com/v2/"           microsoft-teams
update-desktop-database ~/.local/share/applications &>/dev/null || true

# ── rmdesk (reMarkable 2 desktop app), used by ~/dotfiles/bin/rmdesk ──
[[ -d ~/Work/rmdesk ]] || { mkdir -p ~/Work && git clone -q https://github.com/RuffBudda/rmdesk.git ~/Work/rmdesk; }
[[ -x ~/.local/share/rmdesk/venv/bin/python ]] || ~/Work/rmdesk/scripts/setup-venv.sh

# ── Omakit (audit and revert Omarchy customisations), built from source ──
# A new third-party project, so it stays on the commit that was read and tested
# (v0.1.0). Its build tools (cmake, Qt 6) are part of stock Omarchy.
OMAKIT_REF=80dddcc5668504c4eeb20db3885215e28814ba36
if ! command -v omakit >/dev/null; then
  [[ -d ~/Projects/omakit ]] || { mkdir -p ~/Projects && git clone -q https://github.com/MattyGPT/omakit.git ~/Projects/omakit; }
  if git -C ~/Projects/omakit checkout -q "$OMAKIT_REF" && ~/Projects/omakit/bin/build >/dev/null \
     && cmake --install ~/Projects/omakit/build --prefix ~/.local >/dev/null; then
    echo "Omakit installed (run ~/dotfiles/install.sh to give its skill to the agents)"
  else
    echo "Omakit: build failed; see ~/Projects/omakit"
  fi
fi

# ── Agent desktops: ydotool daemon (needs /dev/uinput, see system/install.sh 6d) ──
systemctl --user enable --now ydotool.service >/dev/null 2>&1 \
  || echo "ydotool: not started; run sudo ~/dotfiles/system/install.sh, then re-run this script"

echo "Done."
