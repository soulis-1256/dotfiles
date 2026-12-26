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

-- Free Ctrl+Shift+R for browser hard-reload (overrides DMS workspace-rename in binds.lua)
hl.unbind("CTRL + SHIFT + R")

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

-- Discord shortcuts: Mute & Deafen go through Discord's StatusNotifierItem DBusMenu
-- (discord-voice-toggle) instead of send_shortcut so Hyprland never switches Wayland
-- keyboard focus away from games (avoiding wl_keyboard.leave dropping held W/Shift/etc.).
local discord_voice_toggle = (os.getenv("HOME") or "/home/soulis") .. "/.local/bin/discord-voice-toggle"

local function toggle_discord_voice(action)
	local dc = find_discord()
	if not dc then
		return
	end
	local pid = dc.pid and tostring(math.floor(dc.pid)) or ""
	hl.exec_cmd(discord_voice_toggle .. " " .. action .. (pid ~= "" and (" " .. pid) or ""))
end

local function bind_discord_shortcuts()
	hl.bind("F22", hl.dsp.send_shortcut({ mods = "CTRL + SHIFT", key = "G", window = "class:^(discord)$" }), { description = "Discord start streaming" })
	hl.bind("F23", function()
		toggle_discord_voice("deafen")
	end, { description = "Discord toggle deafen" })
	hl.bind("F24", function()
		toggle_discord_voice("mute")
	end, { description = "Discord toggle mute" })
end

bind_discord_shortcuts()

-- Left Ctrl tap -> toggle Discord mute (works globally and in the game_locked submap).
-- Handled via input.keyboard.key instead of hl.bind("CTRL + Control_L", ..., { release = true })
-- because Hyprland's CBind::matches rejects modifier-only binds whenever ANY other key
-- (e.g. W/Shift/Space while gaming) is already held before Control_L is pressed.
-- Any key or modifier pressed BEFORE Control_L (even if released while Control_L is down)
-- still triggers mute on release, while any NEW key pressed AFTER Control_L (e.g. Ctrl+C/V/T)
-- marks the press as a normal Ctrl chord and suppresses mute.
local LCTRL_KEYCODE = 37 -- evdev KEY_LEFTCTRL (29) + 8
local lctrl_down = false
local lctrl_used_as_chord = false

hl.on("input.keyboard.key", function(keycode, _time_ms, state)
	if keycode == LCTRL_KEYCODE then
		if state == 1 then
			lctrl_down = true
			lctrl_used_as_chord = false
		elseif state == 0 then
			local should_toggle = lctrl_down and not lctrl_used_as_chord
			lctrl_down = false
			lctrl_used_as_chord = false
			if should_toggle then
				toggle_discord_voice("mute")
			end
		end
	elseif state == 1 and lctrl_down then
		lctrl_used_as_chord = true
	end
end)

-- Treat Ctrl+Left-Click (e.g. opening links in terminals/browsers) as a Ctrl
-- chord so releasing Left Ctrl afterwards doesn't toggle Discord mute.
-- NOTE: If Hyprland adds a mouse button event to hl.on() (like input.keyboard.key),
-- this can be moved off hl.bind() into that listener instead.
hl.bind("CTRL + mouse:272", function()
	if lctrl_down then
		lctrl_used_as_chord = true
	end
end, { non_consuming = true, transparent = true })

local spotify_transitioning = false
local spotify_swallow_active = false
local saved_swallow_focus_click = false

-- Only swallow focus-changing clicks while the Spotify scratchpad is visible,
-- so clicking outside Spotify closes it without firing a click into the
-- background window (game, browser, Discord). Defer restoring the option by
-- 1 tick so Hyprland finishes processMouseDownNormal with swallowing enabled.
local function sync_spotify_swallow_click()
	local is_open = special_workspace_monitor("special:spotify") ~= nil
	if is_open and not spotify_swallow_active then
		local cur = hl.get_config("input:swallow_focus_click")
		saved_swallow_focus_click = (cur == true or cur == 1)
		hl.config({ input = { swallow_focus_click = true } })
		spotify_swallow_active = true
	elseif not is_open and spotify_swallow_active then
		hl.timer(function()
			if not special_workspace_monitor("special:spotify") and spotify_swallow_active then
				hl.config({ input = { swallow_focus_click = saved_swallow_focus_click } })
				spotify_swallow_active = false
			end
		end, { timeout = 1, type = "oneshot" })
	end
end

local function close_spotify_scratchpad(open_mon, keep_window)
	if not open_mon then
		return
	end
	spotify_transitioning = true
	pcall(function()
		open_mon:set_special_workspace(nil)
	end)
	if special_workspace_monitor("special:spotify") then
		if not open_mon.focused then
			pcall(function()
				hl.dispatch(hl.dsp.focus({ monitor = open_mon.name }))
			end)
		end
		hl.dispatch(hl.dsp.workspace.toggle_special("spotify"))
		if keep_window and not is_spotify(keep_window) then
			pcall(function()
				hl.dispatch(hl.dsp.focus({ window = keep_window }))
			end)
		end
	end
	spotify_transitioning = false
	sync_spotify_swallow_click()
end

local function open_spotify_scratchpad(sp)
	spotify_transitioning = true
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
	spotify_transitioning = false
	sync_spotify_swallow_click()
end

hl.on("workspace.special_active", sync_spotify_swallow_click)
sync_spotify_swallow_click()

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
		close_spotify_scratchpad(open_mon)
		return
	end

	if sp then
		open_spotify_scratchpad(sp)
		return
	end

	launch_or_raise_spotify()
end

-- Auto-dismiss the Spotify scratchpad when a window outside it takes focus
-- (works seamlessly with input:special_fallthrough = true + follow_mouse = 2).
hl.on("window.active", function(w)
	if spotify_transitioning or not w or is_spotify(w) then
		return
	end
	if w.workspace and w.workspace.name == "special:spotify" then
		return
	end
	local open_mon = special_workspace_monitor("special:spotify")
	if open_mon then
		close_spotify_scratchpad(open_mon, w)
	end
end)

-- Keep special:spotify strictly Spotify-only: if any other app spawns while
-- the scratchpad is open, move it to the monitor's regular workspace and close
-- the scratchpad so it never gets trapped or breaks special_fallthrough.
local function evict_from_spotify_scratchpad(w)
	if not w or is_spotify(w) then
		return
	end
	local cls = w.class or w.initial_class or ""
	if cls == "" then
		return
	end
	if not (w.workspace and w.workspace.name == "special:spotify") then
		return
	end
	local open_mon = special_workspace_monitor("special:spotify") or w.monitor or focused_monitor()
	local target_ws = open_mon and open_mon.active_workspace
	if not target_ws then
		return
	end
	spotify_transitioning = true
	pcall(function()
		hl.dispatch(hl.dsp.window.move({ workspace = tostring(target_ws.id), window = w }))
	end)
	close_spotify_scratchpad(open_mon, w)
	pcall(function()
		hl.dispatch(hl.dsp.focus({ window = w }))
	end)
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

hl.on("window.open", function(w)
	maybe_open_new_spotify(w)
	evict_from_spotify_scratchpad(w)
end)
hl.on("window.class", function(w)
	maybe_open_new_spotify(w)
	evict_from_spotify_scratchpad(w)
end)

local function focus_discord()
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

hl.bind("SUPER + S", toggle_spotify, { description = "Toggle Spotify scratchpad" })

-- Spotify-only volume controls (global + game_locked submap)
local spotify_vol = (os.getenv("HOME") or "/home/soulis") .. "/.local/bin/spotify-volume"
local SPOTIFY_VOL_STEP = 5
local SPOTIFY_FLUSH_MS = 40
local spotify_pending_delta = 0
local spotify_flush_armed = false

local function dispatch_spotify_volume(delta)
	if delta == 0 then
		return
	end
	local arg = (delta > 0) and ("+" .. tostring(delta)) or tostring(delta)
	hl.exec_cmd(spotify_vol .. " " .. arg)
end

local function flush_spotify_volume()
	if spotify_pending_delta ~= 0 then
		local delta = spotify_pending_delta
		spotify_pending_delta = 0
		dispatch_spotify_volume(delta)
		hl.timer(flush_spotify_volume, { timeout = SPOTIFY_FLUSH_MS, type = "oneshot" })
	else
		spotify_flush_armed = false
	end
end

-- Leading-edge + short-cadence coalescing: notch #1 applies immediately (0ms delay),
-- and rapid subsequent notches batch into a single invocation every SPOTIFY_FLUSH_MS.
local function queue_spotify_volume(delta)
	if not spotify_flush_armed then
		spotify_flush_armed = true
		dispatch_spotify_volume(delta)
		hl.timer(flush_spotify_volume, { timeout = SPOTIFY_FLUSH_MS, type = "oneshot" })
	else
		spotify_pending_delta = spotify_pending_delta + delta
	end
end

hl.unbind("SUPER + mouse_up")
hl.unbind("SUPER + mouse_down")
hl.unbind("SUPER + CTRL + mouse_up")
hl.unbind("SUPER + CTRL + mouse_down")
hl.unbind("SUPER + code:20")
hl.unbind("SUPER + code:21")
hl.unbind("SUPER + minus")
hl.unbind("SUPER + equal")
hl.unbind("SUPER + SHIFT + minus")
hl.unbind("SUPER + SHIFT + equal")

local function bind_spotify_volume()
	hl.bind("SUPER + mouse_up", function()
		queue_spotify_volume(SPOTIFY_VOL_STEP)
	end, { locked = true, description = "Spotify volume up" })
	hl.bind("SUPER + mouse_down", function()
		queue_spotify_volume(-SPOTIFY_VOL_STEP)
	end, { locked = true, description = "Spotify volume down" })
	hl.bind("SUPER + code:21", function()
		queue_spotify_volume(SPOTIFY_VOL_STEP)
	end, { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + code:20", function()
		queue_spotify_volume(-SPOTIFY_VOL_STEP)
	end, { locked = true, repeating = true, description = "Spotify volume down" })
	hl.bind("SUPER + SHIFT + code:21", function()
		queue_spotify_volume(SPOTIFY_VOL_STEP)
	end, { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + KP_Add", function()
		queue_spotify_volume(SPOTIFY_VOL_STEP)
	end, { locked = true, repeating = true, description = "Spotify volume up" })
	hl.bind("SUPER + KP_Subtract", function()
		queue_spotify_volume(-SPOTIFY_VOL_STEP)
	end, { locked = true, repeating = true, description = "Spotify volume down" })
end

bind_spotify_volume()

-- Context-aware Super+~ (grave/asciitilde): toggle the Control Center whenever
-- the active workspace holds a real-fullscreen app (even if it hasn't grabbed
-- focus yet or Spotify is open over it); otherwise open Ghostty as usual.
local function is_real_fullscreen(w)
	if not w then
		return false
	end
	local fs = w.fullscreen
	return fs == 2 or fs == 3 or fs == true
end

local function active_workspace_has_fullscreen()
	local active = hl.get_active_window()
	if is_real_fullscreen(active) then
		return true
	end
	local mon = focused_monitor()
	local ws = mon and mon.active_workspace
	if not ws then
		return false
	end
	for _, w in ipairs(hl.get_windows() or {}) do
		if w.workspace and w.workspace.id == ws.id and is_real_fullscreen(w) then
			return true
		end
	end
	return false
end

local function super_tilde_action()
	if active_workspace_has_fullscreen() then
		hl.exec_cmd("dms ipc call control-center toggle")
	else
		-- Ask the running GTK instance over D-Bus. Fall back if activation fails.
		hl.exec_cmd("ghostty +new-window || exec ghostty")
	end
end

hl.unbind("SUPER + grave")
hl.unbind("SUPER + asciitilde")
hl.bind("SUPER + grave", super_tilde_action, { description = "Terminal (or Control Center over fullscreen)" })
hl.bind("SUPER + asciitilde", super_tilde_action, { description = "Terminal (or Control Center over fullscreen)" })

-- Whitelisted keybinds active while any game/app holds a pointer constraint
-- (entered/exited automatically by sync_game_submap in hyprland.lua). Everything
-- else (Super tap, Super+Q/E/F/W/V/space/L/P, Alt+Tab,
-- Super+LMB/RMB, etc.) is ignored while pointer-locked and automatically freed
-- the instant the cursor unlocks (lobby, inventory, Esc menu, desktop).
hl.define_submap("game_locked", function()
	for i = 1, 9 do
		hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = tostring(i) }))
	end
	hl.bind("SUPER + 0", focus_discord, { description = "Focus Discord and move cursor to DP-2" })
	hl.bind("SUPER + S", toggle_spotify, { description = "Toggle Spotify scratchpad" })
	hl.bind("SUPER + TAB", hl.dsp.exec_cmd("dms ipc call hypr toggleOverview"), { description = "Toggle workspace overview" })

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

	bind_discord_shortcuts()

	hl.bind("Print", hl.dsp.exec_cmd("dms screenshot"), { description = "dms screenshot" })

	local game_overlay = (os.getenv("HOME") or "/home/soulis") .. "/.local/bin/dms-game-overlay"
	hl.bind("SUPER + grave", hl.dsp.exec_cmd(game_overlay), { description = "Toggle Game Control Center" })
	hl.bind("SUPER + asciitilde", hl.dsp.exec_cmd(game_overlay), { description = "Toggle Game Control Center" })

	-- Allow Alt+F4 to close constrained games (e.g. Fortnite's fullscreen Wine
	-- window ignores soft WM_DELETE_WINDOW, so use Hyprland's built-in kill).
	hl.bind("ALT + F4", hl.dsp.window.kill(), { description = "Close constrained game" })
end)
