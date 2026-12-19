-- Keep only your personal keybinding overrides here. Add new bindings with
-- o.bind or replace defaults with o.rebind.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding. o.rebind takes the same arguments as o.bind.
-- This example replaces the default file manager with Flea.
-- o.rebind("SUPER + SHIFT + F", "File manager", { launch = "flea" })

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })

-- EVE Online theme: Super+Tab opens the frosty Photon Overview switcher
-- (replaces the default "Next workspace"; pressing again cycles rows).
o.rebind("SUPER + TAB", "EVE Overview", "omarchy-shell -q shell summon nunix.eveoverview '{\"advance\":true}'")

-- EVE Online UX shortcuts on unused SUPER+ALT+letter combos, so Omarchy's
-- original bindings stay untouched.
o.bind("SUPER + ALT + O", "EVE Overview", "omarchy-shell -q shell summon nunix.eveoverview '{}'")
o.bind("SUPER + ALT + J", "EVE Local [Jita] chat", "omarchy-shell notifications showHistory")
o.bind("SUPER + ALT + M", "EVE Star Map", "omarchy-shell -q shell summon nunix.evestarmap '{}'")
o.bind("SUPER + ALT + E", "EVE UX settings", "omarchy-shell -q shell summon nunix.evesettings '{}'")

-- omageeko (21K6S0A00C): MX thumb wheel cycles this monitor's workspaces 1-10,
-- wrapping around, plus one free workspace (see docs/touchpad-and-mouse.md).
-- These capture horizontal scrolling everywhere; use "SUPER + mouse_left" /
-- "SUPER + mouse_right" instead to keep it in apps.
o.bind("mouse_left", "Previous workspace (carousel)", "omarchy-hyprland-workspace-carousel left")
o.bind("mouse_right", "Next workspace (carousel)", "omarchy-hyprland-workspace-carousel right")

-- omageeko (21K6S0A00C): swap the workspace's two columns in one go (a split
-- column and a single window trade sides). Replaces Omarchy's group focus on
-- these keys; Super + Alt + Tab and Super + Alt + wheel still cycle a group.
o.rebind("SUPER + CTRL + LEFT", "Swap columns", "omarchy-hyprland-window-swap-columns left")
o.rebind("SUPER + CTRL + RIGHT", "Swap columns", "omarchy-hyprland-window-swap-columns right")

-- omageeko (21K6S0A00C): screenshot like Trigger › Capture › Screenshot (and PRINT),
-- replacing the Google Maps web app Omarchy now puts on this key:
-- drag a rectangle (or snap to a window), then copy/save/edit
o.rebind("SUPER + SHIFT + S", "Screenshot", "omarchy-capture-screenshot")

-- omageeko (21K6S0A00C): reset the workspace's splits to even halves (columns,
-- then rows inside them) after resizing; the key is \| on the US layout
o.bind("SUPER + backslash", "Even out window splits", "omarchy-hyprland-window-equalize-splits")

-- omageeko (21K6S0A00C): restart the desktop shell (bar, menus, panels), as
-- `omarchy restart shell` / Update › Process › Shell, e.g. after a Qt update.
-- Moved off Super + Shift + K (now Kit) and over Omarchy's Herdr keybindings menu
o.rebind("SUPER + CTRL + K", "Restart shell", "omarchy-restart-shell")

-- Kit (Knowledge Inference Tool) in a badged terminal (agent-window); pressing
-- the key again focuses the running window instead of starting a second one
o.bind("SUPER + SHIFT + K", "Kit", "agent-window --focus kit")

-- OpenCode on the local Qwen4 server, badged like Kit; replaces Obsidian's key
o.rebind("SUPER + SHIFT + O", "OpenCode (Qwen4)", "agent-window --focus opencode")

-- omageeko (21K6S0A00C): clipboard history (Omarchy's themed clipboard panel,
-- also on Super+Ctrl+V and the bar's clipboard icon): pick an entry to paste it
o.bind("SUPER + SHIFT + V", "Clipboard manager", { panel = "omarchy.clipboard" })

-- Autoclicker (~/.local/bin/autoclicker): start/stop left-clicking at the
-- cursor; opens the window first if it isn't running
o.bind("SUPER + SHIFT + T", "Autoclicker start/stop", "autoclicker --toggle")

-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.rebind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end

-- Swap the default agent key and ChatGPT: the agent is used more, so it gets
-- the easier Super + Shift + A and launches whatever `omarchy default agent`
-- names; ChatGPT moves to the old agent key
o.rebind("SUPER + SHIFT + A", "Agent", "omarchy-agent")
o.rebind("SUPER + SHIFT + CTRL + A", "ChatGPT", { webapp = "https://chatgpt.com" })

-- Rex: open (or focus) the Rex Rune terminal client (attaches to the Rex server).
-- Same command as the Rex menu/app entry.
o.bind("SUPER + SHIFT + R", "Rex", "omarchy-launch-or-focus dev.shuv.rex-rune -- /home/nunix/.local/bin/rex-rune")
