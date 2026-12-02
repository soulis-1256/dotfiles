-- Custom keybinds with Lua closures / helpers protected from DMS Settings UI serialization
-- (DMS rewrites dms/binds-user.lua from its shortcut store, which cannot serialize Lua functions)

local function addr_of(w)
	if not w or not w.address then
		return nil
	end
	local a = tostring(w.address):lower()
	if a:find("^0x") then
		return a
	end
	return "0x" .. a
end

local function alt_tab(back)
	local ws = hl.get_active_workspace()
	local ws_id = ws and ws.id
	local prev_addr = addr_of(hl.get_active_window())
	if back then
		hl.dispatch(hl.dsp.window.cycle_next({ next = false }))
	else
		hl.dispatch(hl.dsp.window.cycle_next())
	end
	local w = hl.get_active_window()
	if not w or addr_of(w) == prev_addr then
		-- cycle_next often no-ops when the other window is under an
		-- xdg-maximized client. Pick another mapped window on this workspace.
		for _, c in ipairs(hl.get_windows() or {}) do
			local ok, take = pcall(function()
				return c.mapped and not c.hidden and not c.pinned
					and c.workspace and c.workspace.id == ws_id
					and addr_of(c) ~= prev_addr
			end)
			if ok and take then
				w = c
				pcall(function()
					hl.dispatch(hl.dsp.focus({ window = w }))
				end)
				break
			end
		end
	end
	if not w then
		return
	end
	pcall(function()
		hl.dispatch(hl.dsp.focus({ window = w }))
		hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = w }))
	end)
end

hl.unbind("ALT + SHIFT + TAB")
hl.bind("ALT + SHIFT + TAB", function()
	alt_tab(true)
end, { description = "Switch to previous window" })

hl.unbind("ALT + TAB")
hl.bind("ALT + TAB", function()
	alt_tab(false)
end, { description = "Switch to next window" })

local function toggle_floating()
	hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
end

hl.unbind("SUPER + F")
hl.bind("SUPER + F", toggle_floating, { description = "Toggle floating" })

hl.unbind("SUPER + SHIFT + T")
hl.bind("SUPER + SHIFT + T", toggle_floating, { description = "Toggle floating" })

-- Discord shortcuts
hl.bind("F22", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "G", window = "class:^(discord)$" }), { description = "Discord start streaming" })
hl.bind("F23", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "D", window = "class:^(discord)$" }), { description = "Discord toggle deafen" })
hl.bind("F24", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "M", window = "class:^(discord)$" }), { description = "Discord toggle mute" })
hl.bind("CTRL + Control_L", hl.dsp.exec_cmd("hyprctl dispatch 'hl.dsp.send_shortcut({ mods = \"CTRL + SHIFT\", key = \"M\", window = \"class:^(discord)$\" })'"), { release = true, description = "Discord toggle mute" })

local function unlock_fortnite()
	local active = hl.get_active_window()
	if active then
		pcall(function()
			hl.dispatch(hl.dsp.window.tag({ tag = "-fn_lock", window = active }))
		end)
	end
	for _, c in ipairs(hl.get_windows() or {}) do
		local cls = (c.class or c.initial_class or ""):lower()
		if cls == "steam_proton" or cls == "fortniteclient-win64-shipping.exe" then
			pcall(function()
				hl.dispatch(hl.dsp.window.tag({ tag = "-fn_lock", window = c }))
			end)
		end
	end
end

local function has_monitor(name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.name == name then
			return m
		end
	end
	return nil
end

local function monitor_logical_size(m)
	if not m then
		return nil, nil
	end
	local ms = (m.scale and m.scale > 0) and m.scale or 1
	local mw, mh = m.width / ms, m.height / ms
	if ((tonumber(m.transform) or 0) % 2) == 1 then
		mw, mh = mh, mw
	end
	return mw, mh
end

local function monitor_center(m)
	local mw, mh = monitor_logical_size(m)
	if not mw then
		return nil, nil
	end
	return math.floor(m.x + mw / 2), math.floor(m.y + mh / 2)
end

local function cursor_on_monitor(p, m)
	local mw, mh = monitor_logical_size(m)
	if not p or not mw then
		return false
	end
	return p.x >= m.x and p.x < (m.x + mw) and p.y >= m.y and p.y < (m.y + mh)
end

local function focused_monitor()
	for _, m in ipairs(hl.get_monitors() or {}) do
		if m.focused then
			return m
		end
	end
	return nil
end

local function move_cursor_to_monitor(m, saved_pos)
	local x, y
	if saved_pos and saved_pos.x and saved_pos.y then
		x, y = math.floor(saved_pos.x), math.floor(saved_pos.y)
	else
		x, y = monitor_center(m)
	end
	if x and y then
		pcall(function()
			hl.dispatch(hl.dsp.cursor.move({ x = x, y = y }))
		end)
	end
end

local function special_workspace_monitor(ws_name)
	for _, m in ipairs(hl.get_monitors() or {}) do
		local sw = m.active_special_workspace
		if sw and sw.name == ws_name then
			return m
		end
	end
	return nil
end

local function is_spotify(w)
	if not w then
		return false
	end
	local cls = (w.class or w.initial_class or ""):lower()
	return cls == "spotify"
end

local function find_spotify()
	for _, c in ipairs(hl.get_windows() or {}) do
		if is_spotify(c) then
			return c
		end
	end
	return nil
end

local function is_discord(w)
	if not w then
		return false
	end
	local cls = (w.class or w.initial_class or ""):lower()
	local title = (w.title or w.initial_title or ""):lower()
	return cls == "discord" and not title:find("updater", 1, true)
end

local function find_discord()
	for _, c in ipairs(hl.get_windows() or {}) do
		if is_discord(c) then
			return c
		end
	end
	return nil
end

local function open_spotify_scratchpad(sp)
	unlock_fortnite()
	if sp then
		if not (sp.workspace and sp.workspace.name == "special:spotify") then
			pcall(function()
				hl.dispatch(hl.dsp.window.move({ workspace = "special:spotify", window = sp, silent = true }))
			end)
		end
		if not sp.floating then
			pcall(function()
				hl.dispatch(hl.dsp.window.float({ action = "toggle", window = sp }))
			end)
		end
	end
	local target_mon = has_monitor("DP-1") or focused_monitor()
	if target_mon and not target_mon.focused then
		pcall(function()
			hl.dispatch(hl.dsp.focus({ monitor = target_mon.name }))
		end)
	end
	if not special_workspace_monitor("special:spotify") then
		hl.dispatch(hl.dsp.workspace.toggle_special("spotify"))
	end
	if sp then
		pcall(function()
			hl.dispatch(hl.dsp.window.center({ window = sp }))
			hl.dispatch(hl.dsp.focus({ window = sp }))
		end)
	end
	if target_mon then
		local p = hl.get_cursor_pos()
		if not cursor_on_monitor(p, target_mon) then
			move_cursor_to_monitor(target_mon)
		end
	end
end

local spotify_open_deadline = 0

local function launch_or_raise_spotify()
	spotify_open_deadline = os.time() + 15
	hl.exec_cmd("sh -c 'if busctl --user call org.mpris.MediaPlayer2.spotify /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2 Raise >/dev/null 2>&1; then exit 0; fi; command -v spotify-launcher >/dev/null && exec spotify-launcher || exec spotify'")
end

local function open_spotify()
	local sp = find_spotify()
	if sp then
		open_spotify_scratchpad(sp)
		return
	end
	launch_or_raise_spotify()
end

local function toggle_spotify()
	local open_mon = special_workspace_monitor("special:spotify")
	local sp = find_spotify()
	if open_mon and sp then
		if not open_mon.focused then
			pcall(function()
				hl.dispatch(hl.dsp.focus({ monitor = open_mon.name }))
			end)
		end
		hl.dispatch(hl.dsp.workspace.toggle_special("spotify"))
		return
	end

	if sp then
		open_spotify_scratchpad(sp)
		return
	end

	launch_or_raise_spotify()
end

-- Exposed for external callers via `hyprctl eval` (DMS tray click, spotify-open .desktop wrapper)
_G.toggle_spotify = toggle_spotify
_G.open_spotify = open_spotify
_G.arm_spotify_open = function()
	spotify_open_deadline = os.time() + 15
end

local function maybe_open_new_spotify(w)
	if spotify_open_deadline > 0 and os.time() <= spotify_open_deadline and is_spotify(w) then
		spotify_open_deadline = 0
		hl.timer(function()
			open_spotify_scratchpad(find_spotify() or w)
		end, { timeout = 50, type = "oneshot" })
	end
end

hl.on("window.open", maybe_open_new_spotify)
hl.on("window.class", maybe_open_new_spotify)

local prev_dp1_cursor = nil

local function focus_discord()
	local dp1 = has_monitor("DP-1")
	if dp1 then
		local p = hl.get_cursor_pos()
		if cursor_on_monitor(p, dp1) then
			prev_dp1_cursor = { x = p.x, y = p.y }
		end
	end

	unlock_fortnite()
	hl.dispatch(hl.dsp.focus({ workspace = "10" }))

	local dc = find_discord()
	if dc then
		pcall(function()
			hl.dispatch(hl.dsp.focus({ window = dc }))
		end)
	else
		hl.exec_cmd("discord")
	end

	local dp2 = has_monitor("DP-2")
	if dp2 then
		move_cursor_to_monitor(dp2)
		-- Re-apply cursor move and Discord focus one tick later in case
		-- WineWayland pointer confinement was releasing on the first tick.
		hl.timer(function()
			local live_dc = find_discord()
			if live_dc then
				pcall(function()
					hl.dispatch(hl.dsp.focus({ window = live_dc }))
				end)
			end
			move_cursor_to_monitor(has_monitor("DP-2"))
		end, { timeout = 15, type = "oneshot" })
	end
end

local function toggle_discord()
	local ws = hl.get_active_workspace()
	if ws and ws.id == 10 then
		local dp1 = has_monitor("DP-1")
		if dp1 then
			hl.dispatch(hl.dsp.focus({ monitor = "DP-1" }))
			move_cursor_to_monitor(dp1, prev_dp1_cursor)
		else
			hl.dispatch(hl.dsp.focus({ monitor = "r" }))
		end
		return
	end
	focus_discord()
end

hl.bind("SUPER + S", toggle_spotify, { description = "Toggle Spotify scratchpad" })
hl.bind("SUPER + D", toggle_discord, { description = "Toggle Discord (Workspace 10)" })

-- Spotify-only volume controls (global + Fortnite submap)
local spotify_vol = (os.getenv("HOME") or "/home/soulis") .. "/.local/bin/spotify-volume"
hl.unbind("SUPER + mouse_up")
hl.unbind("SUPER + mouse_down")
hl.unbind("SUPER + code:20")
hl.unbind("SUPER + code:21")
hl.unbind("SUPER + minus")
hl.unbind("SUPER + equal")
hl.unbind("SUPER + SHIFT + minus")
hl.unbind("SUPER + SHIFT + equal")

local function bind_spotify_volume()
	hl.bind("SUPER + mouse_up", hl.dsp.exec_cmd(spotify_vol .. " +5"), { locked = true, description = "Spotify volume up" })
	hl.bind("SUPER + mouse_down", hl.dsp.exec_cmd(spotify_vol .. " -5"), { locked = true, description = "Spotify volume down" })
	hl.bind("SUPER + code:21", hl.dsp.exec_cmd(spotify_vol .. " +5"), { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + code:20", hl.dsp.exec_cmd(spotify_vol .. " -5"), { locked = true, repeating = true, description = "Spotify volume down" })
	hl.bind("SUPER + SHIFT + code:21", hl.dsp.exec_cmd(spotify_vol .. " +5"), { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + KP_Add", hl.dsp.exec_cmd(spotify_vol .. " +5"), { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + KP_Subtract", hl.dsp.exec_cmd(spotify_vol .. " -5"), { locked = true, repeating = true, description = "Spotify volume down" })
end

bind_spotify_volume()

-- Whitelisted keybinds active while Fortnite is focused (entered/exited
-- automatically by the Fortnite focus hook in hyprland.lua). Everything else
-- (Super tap, Super+Q/E/F/W/V/space/L/P, Ctrl+Shift+R, Alt+Tab,
-- Super+LMB/RMB, etc.) is disabled and passes through.
hl.define_submap("fortnite", function()
	for i = 1, 9 do
		hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = tostring(i) }))
	end
	hl.bind("SUPER + 0", focus_discord, { description = "Unlock Fortnite, focus Discord, and move cursor to DP-2" })
	hl.bind("SUPER + D", toggle_discord, { description = "Toggle Discord (Workspace 10)" })
	hl.bind("SUPER + S", toggle_spotify, { description = "Toggle Spotify scratchpad" })
	hl.bind("SUPER + TAB", function()
		unlock_fortnite()
		hl.exec_cmd("dms ipc call hypr toggleOverview")
	end, { description = "Toggle workspace overview" })

	bind_spotify_volume()

	hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("dms ipc call audio increment 3"), { locked = true, repeating = true })
	hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("dms ipc call audio decrement 3"), { locked = true, repeating = true })
	hl.bind("XF86AudioMute", hl.dsp.exec_cmd("dms ipc call audio mute"), { locked = true })
	hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("dms ipc call audio micmute"), { locked = true })
	hl.bind("XF86AudioPause", hl.dsp.exec_cmd("dms ipc call mpris playPause"), { locked = true })
	hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("dms ipc call mpris playPause"), { locked = true })
	hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("dms ipc call mpris previous"), { locked = true })
	hl.bind("XF86AudioNext", hl.dsp.exec_cmd("dms ipc call mpris next"), { locked = true })
	hl.bind("CTRL + XF86AudioRaiseVolume", hl.dsp.exec_cmd("dms ipc call mpris increment 3"), { locked = true, repeating = true })
	hl.bind("CTRL + XF86AudioLowerVolume", hl.dsp.exec_cmd("dms ipc call mpris decrement 3"), { locked = true, repeating = true })
	hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd([[dms ipc call brightness increment 5 ""]]), { locked = true, repeating = true })
	hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd([[dms ipc call brightness decrement 5 ""]]), { locked = true, repeating = true })

	hl.bind("F22", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "G", window = "class:^(discord)$" }), { description = "Discord start streaming" })
	hl.bind("F23", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "D", window = "class:^(discord)$" }), { description = "Discord toggle deafen" })
	hl.bind("F24", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "M", window = "class:^(discord)$" }), { description = "Discord toggle mute" })
	hl.bind("CTRL + Control_L", hl.dsp.exec_cmd("hyprctl dispatch 'hl.dsp.send_shortcut({ mods = \"CTRL + SHIFT\", key = \"M\", window = \"class:^(discord)$\" })'"), { release = true, description = "Discord toggle mute" })

	hl.bind("Print", hl.dsp.exec_cmd("dms screenshot --no-confirm -d /tmp"), { description = "dms screenshot" })

	local game_overlay = (os.getenv("HOME") or "/home/soulis") .. "/.local/bin/dms-game-overlay"
	hl.bind("SUPER + grave", hl.dsp.exec_cmd(game_overlay), { description = "Toggle Game Control Center" })
	hl.bind("SUPER + asciitilde", hl.dsp.exec_cmd(game_overlay), { description = "Toggle Game Control Center" })

	-- Allow Alt+F4 to close Fortnite (Fortnite's fullscreen Wine window ignores
	-- soft WM_DELETE_WINDOW, so use Hyprland's built-in kill).
	hl.bind("ALT + F4", hl.dsp.window.kill(), { description = "Close Fortnite" })
end)
