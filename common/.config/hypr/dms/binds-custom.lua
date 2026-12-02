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

-- Whitelisted keybinds active while Fortnite is focused (entered/exited
-- automatically by the Fortnite focus hook in hyprland.lua). Everything else
-- (Super tap, Super+Tab, Super+Q/E/F/W/V/space/L/P, Ctrl+Shift+R, Alt+Tab,
-- Super+LMB/RMB/scroll, etc.) is disabled and passes through.
hl.define_submap("fortnite", function()
	for i = 1, 9 do
		hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = tostring(i) }))
	end
	hl.bind("SUPER + 0", function()
		local w = hl.get_active_window()
		if w then
			pcall(function()
				hl.dispatch(hl.dsp.window.tag({ tag = "-fn_lock", window = w }))
			end)
		end
		hl.dispatch(hl.dsp.focus({ workspace = "10" }))
	end, { description = "Unlock Fortnite and focus Workspace 10" })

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
