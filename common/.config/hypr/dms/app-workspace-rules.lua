-- Workspace and map-focus rules that Dux Shell cannot store.
-- DMS windowrules.lua is rewritten from its rule store, which only has
-- `nofocus` → `no_focus` (window never focusable). These apps need
-- `no_initial_focus` so they land on a silent workspace without stealing
-- the current one, then still accept clicks and keys.

-- Steam client on 8 (silent so it does not steal the active workspace)
hl.window_rule({
	match = { class = "^(steam)$" },
	workspace = "8 silent",
	no_initial_focus = true,
})

-- Unreal Engine on 7
hl.window_rule({
	match = { class = "^([uU]nreal.*)$" },
	workspace = "7 silent",
	no_initial_focus = true,
})

-- Godot on 4
hl.window_rule({
	match = { class = "^([gG]odot.*)$" },
	workspace = "4 silent",
	no_initial_focus = true,
})

-- Epic Games Launcher on 7 (silent so it does not steal the active workspace)
hl.window_rule({
	match = { class = "^(EpicGamesLauncher)$" },
	workspace = "7 silent",
	no_initial_focus = true,
})

-- Spotify as floating centered scratchpad (toggled with Super+S in binds-custom.lua)
hl.window_rule({
	match = { class = "^([sS]potify)$" },
	workspace = "special:spotify silent",
	no_initial_focus = true,
	float = true,
	size = "(monitor_w*0.72) (monitor_h*0.76)",
	center = true,
})

hl.window_rule({
	match = { title = "^(Reflex Saloon Demo.*)$" },
	workspace = "4 silent",
	no_initial_focus = true,
})

-- Games on workspace 9. Map-time workspace/monitor pins do not stick
-- if the client later fullscreen-outputs onto another monitor.
hl.window_rule({
	match = { class = "^(steam_app_.*|.*\\.exe.*)$" },
	immediate = true,
	workspace = "9",
	suppress_event = "fullscreenoutput",
})

-- Fortnite (Epic Games Launcher / Proton — XWayland or native WineWayland) on workspace 9
hl.window_rule({
	match = { class = "^(steam_proton|fortniteclient-win64-shipping\\.exe)$", title = "^(Fortnite.*)$" },
	workspace = "9",
	suppress_event = "fullscreenoutput",
})
-- Temporary workaround for Hyprland multi-monitor pointer-confinement edge-slip
-- bug where fast swipes at the DP-1/DP-2 seam leak cursor/focus onto DP-2:
--   https://github.com/hyprwm/Hyprland/discussions/16614
--   (related: https://github.com/hyprwm/Hyprland/issues/16466)
-- Tagged +fn_lock by hyprland.lua on focus; stripped by Super+0 in binds-custom.lua
-- to focus Discord on DP-2 without leaving ws 9. Remove this rule, the +fn_lock
-- tag in hyprland.lua, and the Super+0 unlock once fixed upstream.
hl.window_rule({
	match = { tag = "fn_lock" },
	stay_focused = true,
})
