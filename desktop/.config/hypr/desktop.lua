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
	hl.exec_cmd("[workspace 1] zen-browser")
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

-- 3. Picture-in-Picture on Desktop (send to secondary portrait monitor DP-2 on Workspace 10)
-- Size and position are applied proportionally on window.open by fit_pip_window() in hyprland.lua.
hl.window_rule({
	match = { title = ".*[Pp]icture[- ][iI]n[- ][pP]icture.*" },
	float = true,
	pin = true,
	workspace = "10",
})

_G.pip_layout = {
	max_w = 965,
	max_h = 543, -- bump (e.g. 760) for taller portrait PiP while keeping 16:9 at 965x543
	margin_bottom = 84, -- 1920 - 46 (bar) - 84 = 1790 bottom edge
}

-- 4. Pin all games to primary monitor DP-1 on Desktop
hl.window_rule({
	match = { class = "^(steam_app_.*|.*\\.exe.*)$" },
	monitor = "DP-1",
})
hl.window_rule({
	match = { class = "^(steam_proton|fortniteclient-win64-shipping\\.exe)$", title = "^(Fortnite.*)$" },
	monitor = "DP-1",
})

-- 5. Pin Dux Settings to primary monitor DP-1 on Desktop
hl.window_rule({
	match = { class = "^(dev\\.duxlabs\\.shell|com\\.danklinux\\.dms)$", title = "^(Settings)$" },
	monitor = "DP-1",
})

-- 6. Pin Loupe Image Viewer to primary monitor DP-1 on Desktop
hl.window_rule({
	match = { class = "^(org\\.gnome\\.Loupe)$" },
	monitor = "DP-1",
})

-- 7. Disable Auto-HDR switching on fullscreen (DP-1 runs 8-bit SDR; Auto-HDR
--    triggers the 10-bit WCG warning on Brave Vulkan/WebGPU and breaks warm/night colors)
hl.config({
	render = {
		cm_auto_hdr = 0,
	},
})

