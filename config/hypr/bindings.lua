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
-- o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, { panel = "omarchy.emojis" })

-- Run now (~/Develop/oma-malleations, ~/.local/bin/omarun): the Windows+R box.
-- omarun summons the Omarchy menu's input mode, runs what you type detached,
-- and gets out of the way. Pressing the key again while the box is open closes
-- it. Neither key was bound before: SUPER + CTRL + R and SUPER + CTRL + ALT + R
-- are the reminder bindings, and they are untouched.
o.bind("SUPER + R", "Run now", "omarun")
o.bind("SUPER + SHIFT + R", "Run again", "omarun --history")

-- The menu's About/System slots now hold FluxFM and FluxFM Channels (see
-- config/omarchy/extensions/omarchy-menu.jsonc), so the stock System submenu
-- lives at route "power" instead of "system". Point the two stock system-menu
-- keys at it; without this they would open the FluxFM channel list.
o.rebind("SUPER + ESCAPE", "System menu", { menu = "power" })
o.rebind("XF86PowerOff", "Power menu", { menu = "power" }, { locked = true })

-- Fan control (~/Develop/oma-malleations, /usr/local/bin/fancontrol). Every
-- simpler SUPER+modifier+EQUAL/MINUS combination is already Omarchy's window
-- resize, so the free symmetric +/- pair is SUPER + CTRL + ALT + EQUAL/MINUS.
-- From auto, + takes manual control at maximum (a guaranteed increase) and -
-- takes the quietest safe manual level; - at that floor writes auto. SUPER +
-- CTRL + ALT + 0 hands the fan straight back to the embedded controller.
-- The absolute path matters: /usr/bin/fancontrol is lm_sensors' tool. The
-- keybinding must never fall through to it if the oma-malleations copy is
-- missing; a missing /usr/local/bin/fancontrol is a clean failure instead.
o.bind("SUPER + CTRL + ALT + EQUAL", "Fan faster", "/usr/local/bin/fancontrol up")
o.bind("SUPER + CTRL + ALT + MINUS", "Fan slower", "/usr/local/bin/fancontrol down")
o.bind("SUPER + CTRL + ALT + 0", "Fan auto", "/usr/local/bin/fancontrol auto")

-- Virtual desktops on CTRL + ALT + LEFT/RIGHT, the way most desktops do it.
-- Omarchy already switches workspaces with SUPER + TAB / SUPER + SHIFT + TAB,
-- and these use the same "m+1"/"m-1" dispatcher, so they walk the focused
-- monitor's own workspaces 1-10 (default/hypr/monitor-workspaces.lua) instead
-- of jumping to a global number. CTRL + ALT + LEFT/RIGHT was free: SUPER +
-- ALT + LEFT/RIGHT is move-window-into-group, SUPER + SHIFT + ALT + LEFT/RIGHT
-- is move-workspace-to-monitor, and SUPER + SHIFT + CTRL + LEFT/RIGHT is
-- move-window-to-monitor. Checked with `omarchy menu keybindings --print`.
o.bind("CTRL + ALT + RIGHT", "Next desktop", hl.dsp.focus({ workspace = "m+1" }))
o.bind("CTRL + ALT + LEFT", "Previous desktop", hl.dsp.focus({ workspace = "m-1" }))
