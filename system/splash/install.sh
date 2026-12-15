#!/bin/bash
# DictatorOS look for Omarchy's login screen and disk-unlock screen (4.6+):
# the lock screen's thin red clock and red stars, no logo, no box.
#
#   sudo ~/dotfiles/system/splash/install.sh login    # login screen only (test this first: log out)
#   sudo ~/dotfiles/system/splash/install.sh boot     # login screen + disk-unlock screen (rebuilds the boot image)
#   sudo ~/dotfiles/system/splash/install.sh remove   # back to Omarchy's own screens
#   sudo ~/dotfiles/system/splash/install.sh status
#
# Both screens draw one file, /usr/share/omarchy/default/splash/ui/Splash.qml
# (package omarchy-settings). This replaces it with Splash.qml from this folder.
# It only does so when the installed file is the exact Omarchy version this
# copy was made from; after an Omarchy update that changes the file, it leaves
# Omarchy's version in place and tells you, so a login can never break on a
# mismatch. If the screen fails to draw at boot, Omarchy asks for the disk
# password on the text console instead.
#
# Two more parts of the same look:
#  - Logo.qml, which Omarchy's startup cover draws between the unlock or login
#    screen and the desktop: the same clock instead of the Omarchy logo.
#  - shutdown.png, which Plymouth and the shell show on shutdown and reboot:
#    the DictatorOS crown. Omarchy writes this file again at each theme
#    change, so a systemd path unit puts the crown back.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo"; exit 1; }

here=$(dirname "$(readlink -f "$0")")
lib=/usr/local/lib/dotfiles/splash
ui=/usr/share/omarchy/default/splash/ui
target=$ui/Splash.qml
files=(Splash Logo)
shutdown=/var/lib/omarchy/login/shutdown.png
unit=/etc/systemd/system/dotfiles-shutdown-logo
marker=/etc/dotfiles-splash
font=/usr/share/fonts/TTF/JetBrainsMono-ExtraLight.ttf
hook=/etc/initcpio/install/dictatoros-splash
dropin=/etc/mkinitcpio.conf.d/zz-dotfiles-splash.conf
pachook=/etc/pacman.d/hooks/zz-dotfiles-splash.hook

sum() { sha256sum "$1" | cut -d' ' -f1; }
rebuild() { if command -v limine-mkinitcpio >/dev/null; then limine-mkinitcpio; else mkinitcpio -P; fi; }

# Put the crown where Omarchy keeps its shutdown picture. The move triggers the
# path unit once more, which then finds the files equal and stops.
crown() {
  [[ -f $lib/shutdown.png && -d ${shutdown%/*} ]] || return 0
  cmp -s "$lib/shutdown.png" "$shutdown" && return 0
  install -m 644 -o root -g root "$lib/shutdown.png" "$shutdown.dotfiles" && mv -fT "$shutdown.dotfiles" "$shutdown"
}

mode=${1:-status}
if [[ $mode == --shutdown-logo ]]; then
  [[ -f $marker ]] && crown
  exit 0
fi
if [[ $mode == --from-hook ]]; then
  [[ -f $marker ]] || exit 0
  mode=reapply
fi

case $mode in
status)
  if [[ ! -f $target ]]; then echo "Omarchy's splash is not installed ($target is missing)"; exit 0; fi
  if [[ -f $lib/Splash.qml && $(sum "$target") == "$(sum "$lib/Splash.qml")" ]]; then
    echo "DictatorOS screens installed: $(cat "$marker" 2>/dev/null || echo login)"
  else
    echo "Omarchy's own screens (marker: $(cat "$marker" 2>/dev/null || echo none))"
  fi
  exit 0 ;;
login|boot|reapply)
  [[ -f $target ]] || { echo "dotfiles: $target is missing; nothing to do"; exit 0; }
  if [[ $mode != reapply ]]; then   # refresh the root-owned copies
    # The stock copy to restore is the installed file when it is not one of
    # ours (an earlier version of ours has neither sum).
    for f in "${files[@]}"; do
      if [[ -f $lib/$f.qml && -f $ui/$f.qml && $(sum "$ui/$f.qml") == "$(sum "$lib/$f.qml")" ]]; then
        install -m 644 -o root -g root "$here/$f.stock-4.6.0.qml" "$ui/$f.qml"
      fi
      install -D -m 644 -o root -g root "$here/$f.qml" "$lib/$f.qml"
      install -D -m 644 -o root -g root "$here/$f.stock-4.6.0.qml" "$lib/$f.stock.qml"
    done
    install -D -m 644 -o root -g root "$here/shutdown.png" "$lib/shutdown.png"
    install -D -m 755 -o root -g root "$here/install.sh" "$lib/install.sh"
  fi
  reinstalled=0
  for f in "${files[@]}"; do
    [[ -f $ui/$f.qml ]] || continue
    current=$(sum "$ui/$f.qml")
    if [[ $current == "$(sum "$lib/$f.qml")" ]]; then
      echo "dotfiles: $f.qml already in place"
    elif [[ $current == "$(sum "$lib/$f.stock.qml")" ]]; then
      install -m 644 -o root -g root "$lib/$f.qml" "$ui/$f.qml"
      echo "dotfiles: DictatorOS $f.qml installed"
      reinstalled=1
    else
      echo "dotfiles: Omarchy changed $f.qml; the DictatorOS version was NOT applied." >&2
      echo "          Port system/splash/$f.qml to the new version, then run this again." >&2
    fi
  done
  crown
  if [[ $mode == reapply ]]; then
    # The boot image copies these files when it is built. An update that brings
    # a new kernel and new Omarchy files builds it while Omarchy's own files are
    # in place, so build it again now that the DictatorOS ones are back.
    if (( reinstalled )) && [[ $(<"$marker") == boot ]]; then
      echo "dotfiles: rebuilding the boot image for the DictatorOS unlock screen"
      rebuild
    fi
    exit 0
  fi

  cat >"$unit.path" <<UNIT
[Unit]
Description=DictatorOS crown on shutdown: watch Omarchy's shutdown picture

[Path]
PathChanged=$shutdown

[Install]
WantedBy=multi-user.target
UNIT
  cat >"$unit.service" <<UNIT
[Unit]
Description=DictatorOS crown on shutdown

[Service]
Type=oneshot
ExecStart=$lib/install.sh --shutdown-logo
UNIT
  systemctl daemon-reload
  systemctl enable --now "${unit##*/}.path" >/dev/null 2>&1 || true

  mkdir -p /etc/pacman.d/hooks
  cat >"$pachook" <<HOOK
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = omarchy-settings

[Action]
Description = Re-applying the DictatorOS login screen
When = PostTransaction
Exec = $lib/install.sh --from-hook
HOOK

  if [[ $mode == boot ]]; then
    [[ -f $font ]] || { echo "Missing $font (pacman -S ttf-jetbrains-mono)"; exit 1; }
    # The boot image carries one font and no timezone. Add the clock's font and
    # the local timezone, so the clock is thin and shows local time.
    cat >"$hook" <<'INITCPIO'
#!/bin/bash
build() {
  local font=/usr/share/fonts/TTF/JetBrainsMono-ExtraLight.ttf zone
  [[ -f $font ]] && add_file "$font"
  zone=$(readlink -f /etc/localtime)
  if [[ -f $zone && $zone == /usr/share/zoneinfo/* ]]; then
    add_file "$zone"
    add_symlink /etc/localtime "$zone"
  fi
}
help() { echo "Adds the DictatorOS clock font and the timezone to the Omarchy boot splash."; }
INITCPIO
    chmod 644 "$hook"
    printf '# DictatorOS: clock font and timezone for the disk-unlock screen.\nHOOKS+=(dictatoros-splash)\n' >"$dropin"
    echo boot >"$marker"
    rebuild
    echo "dotfiles: disk-unlock screen installed. Reboot to see it."
  else
    [[ -f $marker ]] || echo login >"$marker"
    echo "dotfiles: log out to see the login screen. The disk-unlock screen changes at the next boot image rebuild; run '$0 boot' to do it now."
  fi ;;
remove)
  was=$(cat "$marker" 2>/dev/null || true)
  for f in "${files[@]}"; do
    if [[ -f $lib/$f.stock.qml && -f $ui/$f.qml && $(sum "$ui/$f.qml") == "$(sum "$lib/$f.qml")" ]]; then
      install -m 644 -o root -g root "$lib/$f.stock.qml" "$ui/$f.qml"
    fi
  done
  systemctl disable --now "${unit##*/}.path" >/dev/null 2>&1 || true
  rm -f "$marker" "$pachook" "$hook" "$dropin" "$unit.path" "$unit.service"
  systemctl daemon-reload
  # Omarchy's own shutdown picture, in the theme's accent.
  accent=$(sed -n 's/^accent=#//p' /var/lib/omarchy/login/colors 2>/dev/null)
  [[ -n $accent ]] && omarchy-theme-set-splash-icon "$accent" "$shutdown" 2>/dev/null || true
  [[ $was == boot ]] && rebuild
  echo "dotfiles: Omarchy's own login and unlock screens restored" ;;
*)
  echo "Usage: sudo $0 [login|boot|remove|status]"; exit 2 ;;
esac
