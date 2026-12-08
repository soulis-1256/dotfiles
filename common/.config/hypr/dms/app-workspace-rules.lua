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

-- Games on workspace 9 (silent so they do not steal focus or switch workspaces).
-- Map-time workspace/monitor pins do not stick if the client later
-- fullscreen-outputs onto another monitor.
hl.window_rule({
	match = { class = "^(steam_app_.*|.*\\.exe.*)$" },
	immediate = true,
	workspace = "9 silent",
	no_initial_focus = true,
	suppress_event = "fullscreenoutput",
})

-- Fortnite (Epic Games Launcher / Proton — XWayland or native WineWayland) on workspace 9
hl.window_rule({
	match = { class = "^(steam_proton|fortniteclient-win64-shipping\\.exe)$", title = "^(Fortnite.*)$" },
	workspace = "9 silent",
	no_initial_focus = true,
	suppress_event = "fullscreenoutput",
})

-- VLC runs under XWayland (`-platform xcb`) and spawns frameless child windows
-- (timeline hover tooltip, fullscreen HUD) with class = "vlc" and title = "" / "vlc".
-- Scope the floating 1100x700 size to the main player window only, and keep
-- tooltip/HUD windows unblurred, borderless, shadowless, and focus-free.
hl.window_rule({
	match = { class = "^(vlc)$", title = ".*VLC media player$" },
	float = true,
	size = { 1100, 700 },
})
hl.window_rule({
	match = { class = "^(vlc)$", title = "^([vV][lL][cC])?$" },
	float = true,
	no_blur = true,
	no_shadow = true,
	no_anim = true,
	no_initial_focus = true,
	border_size = 0,
	rounding = 0,
})
