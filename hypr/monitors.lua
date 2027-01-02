-- Scale, resolution and arrangement are set from the monitor panel in the top
-- bar, as are refresh rate and rotation, and saved for each monitor in
-- ~/.local/state/omarchy/monitors/settings. This file is for what the panel
-- doesn't cover, and it loads after Omarchy's defaults. A choice made in the
-- panel still wins for that monitor, unless the panel's choices are switched
-- off below.
--
-- See https://wiki.hypr.land/Configuring/Basics/Monitors/
-- List current monitors and supported resolutions with: hyprctl monitors all

-- Ignore the monitor panel's saved choices, so this file alone sets every
-- monitor, such as to keep the same setup in your dotfiles across machines.
-- The panel's changes then last only until Hyprland reloads. With the panel
-- off, match a monitor by its description rather than the port it's in:
-- hl.monitor({ output = "desc:Dell Inc. DELL U2723QE", mode = "preferred", position = "auto", scale = 1.5 })
-- omarchy_monitor_panel_settings = false

-- Scale every monitor without a choice of its own (Omarchy picks "auto").
-- hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.6 })

-- GTK and XWayland scale, a whole number (Omarchy sets 2 until a scale is
-- chosen in the panel, then follows the lowest monitor scale).
-- hl.env("GDK_SCALE", "1")

-- Keep a monitor off, such as the phantom output an Apple 6K XDR can show.
-- hl.monitor({ output = "DP-3", disabled = true })

-- Run a mode the panel doesn't offer: a resolution below 1080p or of another
-- shape, a fast rate at a resolution other than the current one, or a scale
-- outside its presets.
-- hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "auto", scale = 1.5 })

-- 10-bit color.
-- hl.monitor({ output = "DP-2", mode = "preferred", position = "auto", scale = 1, bitdepth = 10 })

-- Variable refresh rate (0 = off, 1 = always, 2 = fullscreen only, 3 = fullscreen games/video).
-- hl.config({ misc = { vrr = 2 } })

-- Kept from your earlier monitors.lua, which is saved as monitors.lua.bak.1796490366.
-- Windows that came from another screen (e.g. Chromium/WhatsApp at 100%) can
-- keep drawing at that screen's scale after a plug or unplug. A reload re-sends
-- every monitor's scale to every window. Omarchy's monitor-workspaces.lua puts
-- the workspaces back on their screens; this only fixes the scale.
for _, event in ipairs({ "monitor.added", "monitor.removed" }) do
  hl.on(event, function() hl.exec_cmd("sleep 0.5; hyprctl reload") end)
end

-- Per-screen settings from Display settings (nwg-displays): arrangement,
-- scale, rotation, resolution. Overrides the generic line above.
local displays = os.getenv("HOME") .. "/dotfiles/hypr/displays.lua"
local df = io.open(displays, "r")
if df then
  df:close()
  dofile(displays)
end

-- SUPER+P layout from the Display Switcher plugin. Hyprland 0.57 can end a
-- mirror only with a reload, so the plugin writes its layout to this file and
-- reloads. The file applies only while the same screens are connected, and
-- returns true when it did. It lives in $XDG_RUNTIME_DIR, so it resets on reboot.
local runtime = os.getenv("XDG_RUNTIME_DIR") or ""
local switcher = runtime .. "/display-switcher/layout.lua"
local switched = false
local sf = io.open(switcher, "r")
if sf then
  sf:close()
  local ok, applied = pcall(dofile, switcher)
  switched = ok and applied == true
end

-- The old SUPER+P override (written by ~/dotfiles/bin/display-mode, the backup).
local display_mode = runtime .. "/display-mode.lua"
local f = io.open(display_mode, "r")
if switched then
  if f then f:close() end
elseif f then
  f:close()
  dofile(display_mode)
else
  -- No SUPER+P choice yet (or the screen was unplugged since, which clears it):
  -- duplicate the laptop panel on every connected external screen. A mirror
  -- owns no workspaces, so plugging and unplugging never moves any.
  -- Connector names come from DRM, e.g. /sys/class/drm/card1-HDMI-A-1 -> HDMI-A-1.
  local internal, externals = nil, {}
  local p = io.popen('for s in /sys/class/drm/card*-*/status; do [ "$(cat "$s")" = connected ] && basename "${s%/status}"; done 2>/dev/null')
  for conn in (p and p:read("a") or ""):gmatch("[^\n]+") do
    local name = conn:gsub("^card%d+%-", "")
    if name:match("^eDP%-") or name:match("^LVDS%-") or name:match("^DSI%-") then
      internal = internal or name
    elseif name:match("^[%w._-]+$") then
      table.insert(externals, name)
    end
  end
  if p then p:close() end
  if internal then
    for _, e in ipairs(externals) do
      hl.monitor({ output = e, mode = "preferred", position = "auto", scale = "auto", mirror = internal })
    end
  end
end
