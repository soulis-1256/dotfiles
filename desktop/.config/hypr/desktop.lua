-- Desktop-Specific Hyprland Overrides
-- Loaded automatically when stowed from the 'desktop' package.

-- Dedicated Workspace Bindings for Desktop displays
for i = 1, 9 do
	hl.workspace_rule({ workspace = tostring(i), monitor = "DP-1" })
end
hl.workspace_rule({ workspace = "1", monitor = "DP-1", default = true })
hl.workspace_rule({ workspace = "10", monitor = "DP-2", default = true, persistent = true, gaps_in = 0, gaps_out = 0 })

-- 1. Autostart Zen Browser on Workspace 1
hl.on("hyprland.start", function()
	hl.exec_cmd("[workspace 1 silent] zen-browser")
	hl.dispatch(hl.dsp.focus({ workspace = "1" }))
end)

-- 2. Send Discord to Workspace 10 on the secondary portrait monitor
hl.window_rule({
	match = { class = "^(discord)$" },
	workspace = "10 silent",
	no_initial_focus = true,
	no_shadow = true,
	no_dim = true,
})

-- 3. Picture-in-Picture on Desktop
-- When the secondary portrait monitor (DP-2) is active alongside another monitor,
-- send PiP to Workspace 10 at the bottom of DP-2. When only one monitor is active
-- (e.g. DP-2 is turned off), keep PiP on the current workspace at the bottom right.
-- Size and position are applied proportionally on window.open by fit_pip_window() in hyprland.lua.
local PIP_LAYOUT_DUAL = {
	max_w = 965,
	max_h = 543, -- bump (e.g. 760) for taller portrait PiP while keeping 16:9 at 965x543
	margin_bottom = 84, -- 1920 - 46 (bar) - 84 = 1790 bottom edge
}

local PIP_LAYOUT_SINGLE = {
	max_w = 800,
	max_h = 450,
	margin_right = 16,
	margin_bottom = 16,
}

local pip_ws10_rule = hl.window_rule({
	name = "desktop-pip-ws10",
	match = { title = ".*[Pp]icture[- ][iI]n[- ][pP]icture.*" },
	workspace = "10 silent",
	no_initial_focus = true,
})

local function has_secondary_pip_monitor(excluded_name)
	local active = 0
	local has_dp2 = false
	for _, m in ipairs(hl.get_monitors() or {}) do
		local ok, enabled, is_mirror, name = pcall(function()
			return m.enabled, m.is_mirror, m.name
		end)
		if ok and enabled and not is_mirror and name ~= excluded_name then
			active = active + 1
			if name == "DP-2" then
				has_dp2 = true
			end
		end
	end
	return active > 1 and has_dp2
end

local function sync_pip_mode(excluded_name)
	local use_secondary = has_secondary_pip_monitor(excluded_name)
	pip_ws10_rule:set_enabled(use_secondary)
	_G.pip_layout = use_secondary and PIP_LAYOUT_DUAL or PIP_LAYOUT_SINGLE
end

sync_pip_mode()
hl.on("hyprland.start", function()
	sync_pip_mode()
end)
hl.on("monitor.added", function()
	sync_pip_mode()
end)
hl.on("monitor.removed", function(mon)
	local ok, name = pcall(function()
		return mon and mon.name
	end)
	sync_pip_mode(ok and name or nil)
end)
hl.on("monitor.layout_changed", function()
	sync_pip_mode()
end)

-- 4. Pin all games to primary monitor DP-1 on Desktop and tag them as game content
--    so misc.vrr = 3 (fullscreen_game) engages VRR even for XWayland/Proton games
--    that don't advertise wp_content_type_v1 natively.
hl.window_rule({
	match = { class = "^(steam_app_.*|.*\\.exe.*|gamescope)$" },
	monitor = "DP-1",
	content = "game",
})
hl.window_rule({
	match = { class = "^(steam_proton|fortniteclient-win64-shipping\\.exe)$", title = "^(Fortnite.*)$" },
	monitor = "DP-1",
	content = "game",
})
-- Keep GTA 6 (PengVIn) at fixed 180 Hz: long VRR + 3x FSR MFG sessions build up
-- temporary IPS polarity bias (triggering save-screen / low-Hz flicker), while
-- PengVIn's MAILBOX swapchain already avoids tearing without VRR.
hl.window_rule({
	match = { class = "^(pengvin-title)$" },
	monitor = "DP-1",
	no_vrr = true,
})

-- 5. Dux Settings / Loupe placement is handled monitor-agnostically by
--    dms/float-placement.lua (main monitor = the one holding workspace 1).

-- 6. Disable Auto-HDR switching on fullscreen (DP-1 runs 8-bit SDR; Auto-HDR
--    triggers the 10-bit WCG warning on Brave Vulkan/WebGPU and breaks warm/night colors)
hl.config({
	render = {
		cm_auto_hdr = 0,
	},
})

