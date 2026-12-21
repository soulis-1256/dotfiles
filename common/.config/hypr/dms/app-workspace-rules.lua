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

-- PengVIn Launcher on 6. Games use the separate pengvin-title rule below.
hl.window_rule({
	match = { class = "^(pengvin)$" },
	workspace = "6 silent",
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

-- GTA VI via PengVIn (native Wayland): open silently on workspace 9; fullscreen is
-- applied right after map/overflow by ensure_pengvin_fullscreen() because Hyprland
-- drops pre-map xdg_toplevel.set_fullscreen on silent background workspaces.
hl.window_rule({
	match = { class = "^(pengvin-title)$" },
	immediate = true,
	workspace = "9 silent",
	no_initial_focus = true,
})

-- Fortnite (Epic Games Launcher / Proton — XWayland or native WineWayland) on workspace 9
hl.window_rule({
	match = { class = "^(steam_proton|fortniteclient-win64-shipping\\.exe)$", title = "^(Fortnite.*)$" },
	workspace = "9 silent",
	no_initial_focus = true,
	suppress_event = "fullscreenoutput",
})

-- Multi-game overflow: keep w9 as the primary game workspace, and if a second
-- distinct game opens while w9 is already occupied by another game (e.g.
-- Fortnite + KovaaK's), silently move the newly opened game to the first empty
-- workspace in preferred order so Super+9 <-> Super+6 works even inside the
-- game_locked submap.
local GAME_PRIMARY_WS = 9
local GAME_OVERFLOW_ORDER = { 6, 5, 3, 2, 8, 7, 4, 1 }
local game_overflow_seen = {}

local function win_addr(w)
	if not w or not w.address then
		return nil
	end
	local a = tostring(w.address):lower()
	return a:find("^0x") and a or ("0x" .. a)
end

local function game_identity(w)
	if not w then
		return nil
	end
	local cls = (w.class or w.initial_class or ""):lower()
	local title = (w.title or w.initial_title or ""):lower()
	if (cls == "steam_proton" or cls == "fortniteclient-win64-shipping.exe") and title:match("^fortnite") then
		return "fortnite"
	end
	if cls == "pengvin-title" then
		return "pengvin-title"
	end
	if cls:match("^steam_app_") then
		return cls
	end
	if cls:match("%.exe") then
		return "exe:" .. cls
	end
	return nil
end

local function is_real_game_window(w)
	if not w or not w.mapped or w.hidden then
		return false
	end
	if game_identity(w) == nil then
		return false
	end
	-- Ignore tiny floating helper/splash dialogs (EAC, crash reporters, etc.)
	if w.floating and w.size and (w.size.x < 320 or w.size.y < 240) then
		return false
	end
	return true
end

local function workspace_has_mapped_windows(ws_id)
	for _, c in ipairs(hl.get_workspace_windows(ws_id) or {}) do
		local ok, occupied = pcall(function()
			return c.mapped and not c.hidden
		end)
		if ok and occupied then
			return true
		end
	end
	return false
end

local function pick_game_overflow_workspace()
	for _, ws_id in ipairs(GAME_OVERFLOW_ORDER) do
		if not workspace_has_mapped_windows(ws_id) then
			return ws_id
		end
	end
	return nil
end

local function shell_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function maybe_overflow_game(w)
	if not is_real_game_window(w) then
		return
	end
	local addr = win_addr(w)
	if not addr or game_overflow_seen[addr] then
		return
	end
	local ws = w.workspace
	if not ws or ws.id ~= GAME_PRIMARY_WS then
		return
	end

	local my_id = game_identity(w)
	local other_game_present = false
	for _, c in ipairs(hl.get_workspace_windows(GAME_PRIMARY_WS) or {}) do
		local ok, is_other = pcall(function()
			local c_addr = win_addr(c)
			if not c_addr or c_addr == addr then
				return false
			end
			if not is_real_game_window(c) then
				return false
			end
			if c.pid and w.pid and c.pid == w.pid then
				return false
			end
			return game_identity(c) ~= my_id
		end)
		if ok and is_other then
			other_game_present = true
			break
		end
	end

	game_overflow_seen[addr] = true

	if not other_game_present then
		return
	end

	local target_ws = pick_game_overflow_workspace()
	if not target_ws then
		return
	end

	local was_fullscreen = w.fullscreen == 2 or w.fullscreen == 3 or w.fullscreen == true or my_id == "pengvin-title"
	pcall(function()
		hl.dispatch(hl.dsp.window.move({ workspace = tostring(target_ws), window = w, silent = true }))
	end)
	if was_fullscreen then
		pcall(function()
			hl.dispatch(hl.dsp.window.fullscreen_state({
				window = w,
				internal = 2,
				client = 2,
				action = "set",
			}))
		end)
	end

	local label = (w.title and w.title ~= "") and w.title or (w.class or "Game")
	hl.exec_cmd(
		"dms notify -e -t 3500 -a Hyprland "
			.. shell_quote(label .. " -> Workspace " .. tostring(target_ws))
			.. " "
			.. shell_quote("Workspace " .. tostring(GAME_PRIMARY_WS) .. " already has a game")
	)
end

local pengvin_fs_seen = {}

local function apply_pengvin_fullscreen(addr)
	local live = hl.get_window("address:" .. addr)
	if not live or not live.mapped or live.hidden then
		return false
	end
	if live.fullscreen == 2 or live.fullscreen == 3 or live.fullscreen == true then
		return true
	end
	local ws = live.workspace
	if ws and ws.has_fullscreen then
		return false
	end
	pcall(function()
		hl.dispatch(hl.dsp.window.fullscreen_state({
			window = live,
			internal = 2,
			client = 2,
			action = "set",
		}))
	end)
	return true
end

local function ensure_pengvin_fullscreen(w)
	if not w or not w.mapped or w.hidden then
		return
	end
	if game_identity(w) ~= "pengvin-title" then
		return
	end
	local addr = win_addr(w)
	if not addr or pengvin_fs_seen[addr] then
		return
	end
	pengvin_fs_seen[addr] = true
	hl.timer(function()
		if not apply_pengvin_fullscreen(addr) then
			hl.timer(function()
				apply_pengvin_fullscreen(addr)
			end, { timeout = 300, type = "oneshot" })
		end
	end, { timeout = 50, type = "oneshot" })
end

-- Pre-seed already-open games so config reloads never reshuffle existing sessions.
for _, existing in ipairs(hl.get_windows() or {}) do
	local ok, should_seed = pcall(function()
		return is_real_game_window(existing)
	end)
	if ok and should_seed then
		local a = win_addr(existing)
		if a then
			game_overflow_seen[a] = true
			if game_identity(existing) == "pengvin-title" then
				pengvin_fs_seen[a] = true
			end
		end
	end
end

hl.on("window.open", function(w)
	maybe_overflow_game(w)
	ensure_pengvin_fullscreen(w)
end)
hl.on("window.class", function(w)
	maybe_overflow_game(w)
	ensure_pengvin_fullscreen(w)
end)
hl.on("window.title", maybe_overflow_game)
hl.on("window.close", function(w)
	local a = win_addr(w)
	if a then
		game_overflow_seen[a] = nil
		pengvin_fs_seen[a] = nil
	end
end)

-- VLC runs under XWayland (`-platform xcb`) and spawns frameless child windows
-- (timeline hover tooltip, fullscreen HUD) with class = "vlc" and title = "" / "vlc".
-- Float the main player window only (sized/placed by float-placement.lua), and
-- keep tooltip/HUD windows unblurred, borderless, shadowless, and focus-free.
hl.window_rule({
	match = { class = "^(vlc)$", title = ".*VLC media player$" },
	float = true,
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
