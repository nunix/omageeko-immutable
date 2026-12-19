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

-- Kept from your earlier monitors.lua, which is saved as monitors.lua.bak.1797423244.
local omarchy_monitor_scale = "auto"
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = omarchy_monitor_scale })

-- Desk layout, left to right: DP-8 (C27G7) | DP-9 + HDMI-A-1 (Odyssey G9 halves,
-- picture-by-picture), laptop panel centered below DP-9. Positions are explicit:
-- eDP-1 connects before the dock's DP MST outputs, so relative positions
-- (auto-center-*) placed it at 0x0 and shoved DP-9 aside. Omarchy's internal-
-- monitor toggle (SUPER+CTRL+Delete, persistent) still decides whether eDP-1 is on.
--
-- The dock renumbers its DP MST connectors between plugs (DP-8/DP-9 one day,
-- DP-11/DP-12 the next), so match the DP screens by description. Both G9 halves
-- share one description: the desc rule catches the DP half, and the later
-- HDMI-A-1 name rule wins for the HDMI half (Hyprland applies the last match).
--
-- Refresh rates are explicit: both G9 halves report 2560x1440@59.95 as their
-- preferred mode (120 needs 2560x1440@120), and DP-8 (240) + DP-9 (120) exceeds
-- the Lenovo dock's shared DP link bandwidth (the atomic commit is rejected and
-- falls back to 60). DP-8 at 144 leaves room for DP-9 at 120; fix both G9
-- halves at 120 regardless of which MST connector the dock hands out.
hl.monitor({ output = "desc:Samsung Electric Company LC27G7xT H4ZN902129", mode = "2560x1440@144", position = "-2560x0", scale = omarchy_monitor_scale })
hl.monitor({ output = "desc:Samsung Electric Company LS49AG95 HNTW500105", mode = "2560x1440@120", position = "0x0", scale = omarchy_monitor_scale })
hl.monitor({ output = "HDMI-A-1", mode = "2560x1440@120", position = "2560x0", scale = omarchy_monitor_scale })
hl.monitor({ output = "eDP-1", mode = "preferred", position = "320x1440", scale = 1 })

-- Workspaces are per screen since Omarchy 4.5: each one has its own 1-10
-- (default/hypr/monitor-workspaces.lua), so none are pinned here.

local omarchy_gdk_scale = 1
hl.env("GDK_SCALE", tostring(omarchy_gdk_scale))
