#!/bin/bash
# System-level tweaks. Run with:  sudo ~/dotfiles/system/install.sh
#  1. Limine boot menu: 10 s countdown in DictatorOS colours, entries DictatorOS,
#     Windows 1 and Windows 2 (DictatorOS is one line, no kernel tree);
#     no Snapshots submenu; Limine first in
#     the firmware boot order.
#  2, 3. (removed: Omarchy 4.6 draws the boot splash and the login screen itself)
#  4. Chromium: block YouTube notifications, Claude extension, minimal toolbar,
#     AI features off.  5. Battery: stop charging at ~80%.
#  6. No automatic sleep (lid close ignored).  6b. Miracast firewall rules.
#  6c. Bluetooth fix for the RTL8852BD (needs Lenovo's driver .exe in ~/Downloads).
#  6d. Agent desktops (desktop-mcp): ydotool can write to /dev/uinput (your user only).
#  7. A pacman hook re-applies all of this after relevant updates (root-owned copy).
# Safe to re-run (e.g. after an `omarchy update` that resets anything).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo"; exit 1; }

# Run from the pacman hook after updates: do nothing if all is still in place.
if [[ ${1:-} == --from-hook ]]; then
  ok=1
  [[ -f /etc/chromium/policies/managed/dotfiles.json ]] || ok=0
  [[ -f /etc/chromium/policies/managed/minimal.json && -f /etc/chromium/policies/managed/claude.json ]] || ok=0
  [[ -f /etc/udev/rules.d/90-dotfiles-battery.rules ]] || ok=0
  [[ -f /etc/systemd/logind.conf.d/dotfiles-lid.conf ]] || ok=0
  ! command -v ufw >/dev/null || ufw status | grep -q 'miracast-rtsp' || ok=0
  grep -q '^interface_branding: DictatorOS' /boot/limine.conf 2>/dev/null || ok=0
  grep -q '^/+\?DictatorOS$' /boot/limine.conf 2>/dev/null || ok=0
  for win in "Windows 1|2e9498e0-b9be-4682-8990-82ce3384b6f9" "Windows 2|f1ce4f0a-d1de-4739-9935-179251042b54"; do
    lsblk -no PARTUUID | grep -qx "${win##*|}" || continue
    grep -qx "/${win%%|*}" /boot/limine.conf 2>/dev/null || ok=0
  done
  ! systemctl is-enabled -q limine-snapper-sync.service 2>/dev/null || ok=0
  (( ok )) && { echo "dotfiles: system settings intact"; exit 0; }
  echo "dotfiles: re-applying system settings reset by the update"
fi

BOOT_TIMEOUT="${BOOT_TIMEOUT:-10}"   # seconds before booting the default entry
BOOT_MENU="${BOOT_MENU:-shown}"      # "hidden" = quiet (tap a key at power-on to see it)

# Rounded password box (matches the 8px window rounding and red theme).
# rounded_box <out.png> <width> <height> <border-colour>
rounded_box() {
  magick -size "$2x$3" xc:none -fill '#0a0a0a' -stroke "$4" -strokewidth 2 \
    -draw "roundrectangle 1,1 $(($2-2)),$(($3-2)) 8,8" "$1"
}

# ── 1. Limine ──────────────────────────────────────────────
for conf in /boot/limine.conf /boot/limine/limine.conf /boot/EFI/limine/limine.conf; do
  [[ -f $conf ]] || continue
  cp "$conf" "$conf.bak.$(date +%s)"
  if grep -q '^timeout:' "$conf"; then
    sed -i "s/^timeout:.*/timeout: $BOOT_TIMEOUT/" "$conf"
  else
    sed -i "1i timeout: $BOOT_TIMEOUT" "$conf"
  fi
  # set_key <key> <value>: replace the global option, or add it at the top.
  set_key() {
    if grep -q "^$1:" "$conf"; then sed -i "s|^$1:.*|$1: $2|" "$conf"; else sed -i "1i $1: $2" "$conf"; fi
  }
  [[ $BOOT_MENU == shown ]] && set_key quiet no || set_key quiet yes
  # DictatorOS colours (from omarchy/themes/red/colors.toml)
  set_key interface_branding DictatorOS
  set_key interface_branding_color e5383b
  set_key interface_help_color 8a5a5d
  set_key interface_help_color_bright e5383b
  set_key backdrop 000000
  set_key term_background 000000
  set_key term_foreground e5383b     # red text; the highlighted entry is drawn inverted (red bar, black text)
  set_key term_palette '0a0a0a;e5383b;d9534f;ff7b54;e5383b;ba181b;c9184a;e8d5d6'
  set_key term_palette_bright '5c1a1e;ff4d4f;f26a6d;ff9a76;ff595e;e01e37;ff4d6d;fff2f2'
  sed -i 's/^# Terminal colors (Tokyo Night palette)/# Terminal colors (DictatorOS red palette)/' "$conf"
  # Menu entry name: Omarchy → DictatorOS (entries are matched by machine-id,
  # and TARGET_OS_NAME below keeps kernel/snapshot updates using the new name).
  sed -i 's|^/\(+\?\)Omarchy$|/\1DictatorOS|' "$conf"
  # Windows installs: chainload each one's own boot manager from its EFI partition.
  # name|EFI partition PARTUUID (skipped on machines without that partition)
  for win in "Windows 1|2e9498e0-b9be-4682-8990-82ce3384b6f9" \
             "Windows 2|f1ce4f0a-d1de-4739-9935-179251042b54"; do
    name=${win%%|*}; guid=${win##*|}
    lsblk -no PARTUUID | grep -qx "$guid" || continue
    # Already listed (perhaps under an older name): make sure it's called $name.
    if grep -qF "guid($guid)" "$conf"; then
      awk -v g="guid($guid)" -v n="/$name" '
        { line[NR] = $0; if ($0 ~ /^\/[^\/]/) head = NR }
        index($0, g) && head { line[head] = n }
        END { for (i = 1; i <= NR; i++) print line[i] }' "$conf" >"$conf.tmp" &&
        cat "$conf.tmp" >"$conf" && rm -f "$conf.tmp"
      continue
    fi
    printf '\n/%s\n    comment: Windows Boot Manager on its own EFI partition (dotfiles)\n    protocol: efi\n    path: guid(%s):/EFI/Microsoft/Boot/bootmgfw.efi\n' \
      "$name" "$guid" >>"$conf"
    echo "Limine: added $name"
  done
  echo "Updated $conf"
done
# Snapshots stay out of the boot menu. Disabling this service is not enough on
# its own: snapper-cleanup and the Snapper plugin also run limine-snapper-sync,
# which re-adds the Snapshots submenu; the limine-flatten post hook (above)
# strips it again every time. (Snapper still takes snapshots.)
systemctl disable --now limine-snapper-sync.service 2>/dev/null || true
# Remove snapshot entries already in the menu: the "Snapshots" submenu and the
# "<n> │ <date>" snapshot entries it also nests under each kernel.
if command -v limine-entry-tool >/dev/null; then
  limine-entry-tool --tree 2>/dev/null | python3 -I -c '
import re, sys
stack, out = [], []
for line in sys.stdin:
    line = line.rstrip("\n")
    m = re.match(r"^((?:[│ ]  )*)(?:[├└]─ )?(.+)$", line)
    if not m or not m.group(2).strip(): continue
    depth = len(m.group(1)) // 3 + (1 if re.search(r"[├└]─ ", line) else 0)
    name = m.group(2).strip()
    stack = stack[:depth] + [name]
    if name == "Snapshots" or re.match(r"^\d+ │ ", name):
        path = "/".join(stack)
        if not any(path.startswith(o + "/") for o in out): out.append(path)
print("\n".join(out))' | while IFS= read -r entry; do
    if [[ -n $entry ]] && limine-entry-tool --remove-entry "$entry" 0 >/dev/null; then
      echo "Limine: removed $entry"
    fi
  done
fi
if [[ -f /etc/default/limine ]]; then
  if grep -q '^TARGET_OS_NAME=' /etc/default/limine; then
    sed -i 's/^TARGET_OS_NAME=.*/TARGET_OS_NAME="DictatorOS"/' /etc/default/limine
  else
    echo 'TARGET_OS_NAME="DictatorOS"' >> /etc/default/limine
  fi
fi

# DictatorOS as one boot line (no kernel tree under it). limine-entry-tool
# rebuilds the tree on every kernel update, so a post hook flattens it again.
HOOK=/etc/boot/hooks/post.d/zz-dotfiles-limine-flatten
install -D -m 755 -o root -g root "$(dirname "$(readlink -f "$0")")/limine-flatten" "$HOOK"
for conf in /boot/limine.conf /boot/limine/limine.conf /boot/EFI/limine/limine.conf; do
  [[ -f $conf ]] && "$HOOK" "$conf"
done

# Firmware boot order: Limine first. Windows moves its boot manager to the top
# every time it starts; windows/install-limine-first.ps1 fixes that from the
# Windows side, and this service re-checks at every Linux boot as a safety net.
if command -v efibootmgr >/dev/null; then
  src="$(dirname "$(readlink -f "$0")")/limine-first"
  [[ $src -ef /usr/local/lib/dotfiles/limine-first ]] || install -D -m 755 -o root -g root "$src" /usr/local/lib/dotfiles/limine-first
  cat >/etc/systemd/system/dotfiles-limine-first.service <<'UNIT'
[Unit]
Description=Keep Limine first in the firmware boot order (DictatorOS)
ConditionPathExists=/sys/firmware/efi

[Service]
Type=oneshot
ExecStart=/usr/local/lib/dotfiles/limine-first

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable dotfiles-limine-first.service >/dev/null 2>&1
  /usr/local/lib/dotfiles/limine-first
fi

# ── 2, 3. Boot splash and login screen ─────────────────────
# Removed for Omarchy 4.6: Plymouth is replaced by omarchy-splash and SDDM by
# greetd, and both take their colours from the theme.

# ── 4. Chromium: block YouTube notifications (all windows and web apps) ──
mkdir -p /etc/chromium/policies/managed
cat >/etc/chromium/policies/managed/dotfiles.json <<'JSON'
{
  "NotificationsBlockedForUrls": ["https://www.youtube.com", "https://youtube.com", "https://m.youtube.com", "https://music.youtube.com"]
}
JSON
echo "Chromium: YouTube notifications blocked"

# Claude extension (from the Chrome Web Store), installed for every profile.
cat >/etc/chromium/policies/managed/claude.json <<'JSON'
{
  "ExtensionSettings": {
    "fcoeoabgfenejglbffodgkkbkcdhcgfn": {
      "installation_mode": "normal_installed",
      "update_url": "https://clients2.google.com/service/update2/crx",
      "toolbar_pin": "default_unpinned"
    }
  }
}
JSON
# Minimal browser: no bookmarks bar, home or cast buttons, no new-tab cards,
# and Google AI Mode / Gemini / Lens switched off.
cat >/etc/chromium/policies/managed/minimal.json <<'JSON'
{
  "BookmarkBarEnabled": false,
  "ShowHomeButton": false,
  "ShowAppsShortcutInBookmarkBar": false,
  "ShowCastIconInToolbar": false,
  "NTPCardsVisible": false,
  "NTPCustomBackgroundEnabled": false,
  "NTPFooterExtensionAttributionEnabled": false,
  "NTPFooterManagementNoticeEnabled": false,
  "AIModeSettings": 1,
  "GeminiSettings": 1,
  "LensOverlaySettings": 1,
  "GenAiDefaultSettings": 2
}
JSON
echo "Chromium: Claude extension, minimal toolbar, AI features off"

# ── 5. Battery: Lenovo Conservation mode (stops charging at ~80%) ─────
# BAT1 offers charge_types "Fast Standard Long_Life"; Long_Life is Lenovo's
# Conservation mode. Set it now and on every boot / battery re-detect. Only on
# "add": writing charge_types emits a "change" uevent, so matching "change" here
# loops forever (upowerd + udev pinned at high CPU).
cat >/etc/udev/rules.d/90-dotfiles-battery.rules <<'RULES'
ACTION=="add", SUBSYSTEM=="power_supply", KERNEL=="BAT*", ATTR{charge_types}=="*Long_Life*", ATTR{charge_types}="Long_Life"
RULES
for b in /sys/class/power_supply/BAT*; do
  [[ -w $b/charge_types ]] && grep -q Long_Life "$b/charge_types" && echo Long_Life >"$b/charge_types"
done
udevadm control --reload-rules
echo "Battery: $(cat /sys/class/power_supply/BAT*/charge_types 2>/dev/null | head -1)"

# ── 6. No automatic sleep: closing the lid does nothing (battery or AC) ──
# Nothing else suspends automatically (Omarchy idle only locks).
mkdir -p /etc/systemd/logind.conf.d
cat >/etc/systemd/logind.conf.d/dotfiles-lid.conf <<'CONF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
IdleAction=ignore
CONF
systemctl kill -s HUP systemd-logind   # reload config without ending the session
echo "Lid close: ignore (no automatic sleep)"

# ── 6b. Miracast (SUPER+P → Cast): open the Wi-Fi Direct link in ufw ──────
# gnome-network-displays casts over a Wi-Fi Direct group that NetworkManager
# addresses from 10.42.0.0/16 (dnsmasq). The TV needs DHCP/DNS from us, then
# connects back to our RTSP server on TCP 7236. Scoped to that subnet only.
if command -v ufw >/dev/null; then
  ufw allow from 10.42.0.0/16 to any port 67 proto udp comment 'miracast-dhcp' >/dev/null
  ufw allow from 10.42.0.0/16 to any port 53 comment 'miracast-dns' >/dev/null
  ufw allow from 10.42.0.0/16 to any port 7236 proto tcp comment 'miracast-rtsp' >/dev/null
  echo "Miracast: firewall open on the Wi-Fi Direct link (10.42.0.0/16)"
fi

# ── 6c. Bluetooth: Realtek RTL8852BD fix (Legion 5 15AHP11) ──────────────
# The radio (USB 0bda:b853) has no firmware in linux-firmware. The fix needs
# Lenovo's Windows Bluetooth driver (.exe), which isn't redistributable, so it
# is looked for in ~/Downloads (or BT_DRIVER=/path/to/driver.exe). Skipped on
# other hardware, when already installed, and when run from the pacman hook
# (kernel updates are handled by the fix's own hook).
bt_chip() { grep -qs b853 /sys/bus/usb/devices/*/idProduct && grep -qs 0bda /sys/bus/usb/devices/*/idVendor; }
if [[ ${1:-} != --from-hook ]] && bt_chip; then
  BT_DIR="$(dirname "$(readlink -f "$0")")/bluetooth-rtl8852bd"
  bt_dkms=$(dkms status -m rtl8852bd-bt -k "$(uname -r)" 2>/dev/null || true)
  if [[ -f /usr/lib/firmware/rtl_bt/rtl8852bd_eco4.bin && $bt_dkms == *installed* ]]; then
    echo "Bluetooth: RTL8852BD fix installed"
  elif [[ -x $BT_DIR/install.sh ]]; then
    drv=${BT_DRIVER:-}
    if [[ -z $drv ]]; then
      dl="$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)/Downloads"
      mapfile -t exes < <(ls -t "$dl"/*.exe 2>/dev/null || true)
      for f in "${exes[@]}"; do
        # The installer stores its name as UTF-16 ("Realtek_BT_8852BE…")
        if LC_ALL=C grep -qaP 'R\x00e\x00a\x00l\x00t\x00e\x00k\x00_\x00B\x00T\x00_\x008\x008\x005\x002\x00B\x00E' "$f"; then drv=$f; break; fi
      done
    fi
    if [[ -n $drv && -f $drv ]]; then
      echo "Bluetooth: installing the RTL8852BD fix from $drv"
      "$BT_DIR/install.sh" "$drv" || echo "Bluetooth: fix failed (see above); everything else continues"
    else
      echo "Bluetooth: RTL8852BD fix not installed. Download the Bluetooth driver for the 83Q7"
      echo "  from pcsupport.lenovo.com into ~/Downloads and re-run, or: BT_DRIVER=/path/to.exe sudo -E $0"
    fi
  fi
fi

# ── 6d. Agent desktops (desktop-mcp): ydotool needs /dev/uinput ─────────
# Load uinput at boot. Give only the installing user write access with an ACL.
# (Adding the user to the "input" group would also let them read every
# keyboard and mouse.) The pacman hook runs without SUDO_USER and keeps the
# rule that is already there.
if [[ -n ${SUDO_USER:-} && $SUDO_USER != root ]]; then
  echo uinput >/etc/modules-load.d/uinput.conf
  cat >/etc/udev/rules.d/80-uinput.rules <<RULES
KERNEL=="uinput", MODE="0660", GROUP="input", OPTIONS+="static_node=uinput", RUN+="/usr/bin/setfacl -m u:$SUDO_USER:rw /dev/uinput"
RULES
  modprobe uinput 2>/dev/null || true
  udevadm control --reload-rules
  udevadm trigger --name-match=uinput 2>/dev/null || true
  echo "Agent desktops: /dev/uinput writable by $SUDO_USER (for ydotool)"
fi

# ── 7. Re-apply all of this automatically after relevant package updates ──
# The hook runs a root-owned copy (never the user-writable file in ~/dotfiles).
self=$(readlink -f "$0"); copy=/usr/local/lib/dotfiles/system-install.sh
if [[ $self != "$copy" ]]; then   # skip when run as the copy (from the hook)
  install -D -m 755 -o root -g root "$self" "$copy"
  install -D -m 755 -o root -g root "$(dirname "$self")/limine-flatten" /usr/local/lib/dotfiles/limine-flatten
  install -D -m 755 -o root -g root "$(dirname "$self")/limine-first" /usr/local/lib/dotfiles/limine-first
fi
mkdir -p /etc/pacman.d/hooks
cat >/etc/pacman.d/hooks/zz-dotfiles-system.hook <<'HOOK'
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = omarchy
Target = limine
Target = limine-*
Target = chromium
Target = systemd

[Action]
Description = Re-applying dotfiles system settings (boot menu, Chromium, battery, lid…)
When = PostTransaction
Exec = /usr/local/lib/dotfiles/system-install.sh --from-hook
HOOK
echo "Auto re-apply after updates: /etc/pacman.d/hooks/zz-dotfiles-system.hook"

echo "System tweaks applied. Reboot to see them."
