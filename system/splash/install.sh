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
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo"; exit 1; }

here=$(dirname "$(readlink -f "$0")")
lib=/usr/local/lib/dotfiles/splash
target=/usr/share/omarchy/default/splash/ui/Splash.qml
marker=/etc/dotfiles-splash
font=/usr/share/fonts/TTF/JetBrainsMono-ExtraLight.ttf
hook=/etc/initcpio/install/dictatoros-splash
dropin=/etc/mkinitcpio.conf.d/zz-dotfiles-splash.conf
pachook=/etc/pacman.d/hooks/zz-dotfiles-splash.hook

sum() { sha256sum "$1" | cut -d' ' -f1; }
rebuild() { if command -v limine-mkinitcpio >/dev/null; then limine-mkinitcpio; else mkinitcpio -P; fi; }

mode=${1:-status}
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
    install -D -m 644 -o root -g root "$here/Splash.qml" "$lib/Splash.qml"
    install -D -m 644 -o root -g root "$here/Splash.stock-4.6.0.qml" "$lib/Splash.stock.qml"
    install -D -m 755 -o root -g root "$here/install.sh" "$lib/install.sh"
  fi
  current=$(sum "$target")
  if [[ $current == "$(sum "$lib/Splash.qml")" ]]; then
    echo "dotfiles: login and unlock screens already in place"
  elif [[ $current == "$(sum "$lib/Splash.stock.qml")" ]]; then
    install -m 644 -o root -g root "$lib/Splash.qml" "$target"
    echo "dotfiles: DictatorOS login screen installed"
  else
    echo "dotfiles: Omarchy changed its login screen file; the DictatorOS look was NOT applied." >&2
    echo "          Port system/splash/Splash.qml to the new version, then run this again." >&2
    exit 0
  fi
  [[ $mode == reapply ]] && exit 0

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
  if [[ -f $lib/Splash.stock.qml && -f $target && $(sum "$target") == "$(sum "$lib/Splash.qml")" ]]; then
    install -m 644 -o root -g root "$lib/Splash.stock.qml" "$target"
  fi
  rm -f "$marker" "$pachook" "$hook" "$dropin"
  [[ $was == boot ]] && rebuild
  echo "dotfiles: Omarchy's own login and unlock screens restored" ;;
*)
  echo "Usage: sudo $0 [login|boot|remove|status]"; exit 2 ;;
esac
