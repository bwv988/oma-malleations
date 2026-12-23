-- 4-finger swipe to switch virtual desktops, macOS-style.
--
-- Omarchy's default binds 4 fingers to move the active window and to
-- fullscreen. Unset the left/right ones first (Hyprland rejects a second
-- gesture on the same fingers and direction), then bind them to workspace
-- switching. Empty workspaces are included so the swipe behaves like macOS
-- Mission Control paging.

hl.gesture({ fingers = 4, direction = "left", action = "unset" })
hl.gesture({ fingers = 4, direction = "right", action = "unset" })

hl.gesture({ fingers = 4, direction = "left", action = function() hl.dispatch(hl.dsp.focus({ workspace = "r+1" })) end })
hl.gesture({ fingers = 4, direction = "right", action = function() hl.dispatch(hl.dsp.focus({ workspace = "r-1" })) end })
