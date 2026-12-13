-- Floating app placement — monitor-agnostic, no hardcoded outputs or sizes.
--
-- "Main monitor" = whichever monitor currently holds workspace 1. Workspace 1
-- is persistent, so it always exists; if its monitor goes away Hyprland moves
-- it to a remaining monitor, which then becomes "main" automatically.
--
-- On open, listed app windows are moved to the main monitor's *shown*
-- workspace (not the focused one), sized as a percentage of that monitor's
-- usable area (minus bars) keeping each app's aspect ratio, then centered so
-- they can never straddle two monitors.
--
-- Only top-level app windows are handled; modal dialogs stay with their parent.

hl.workspace_rule({ workspace = "1", persistent = true })

local MAIN_WORKSPACE = "1"
local DEFAULT_RATIO = 11 / 7

-- Landscape: height is the driver, width capped. Portrait: width is the driver,
-- height capped.
local LANDSCAPE_H = 0.65
local LANDSCAPE_MAX_W = 0.90
local PORTRAIT_W = 0.90
local PORTRAIT_MAX_H = 0.65

-- class: Lua pattern against the lowercased class. title: optional Lua pattern
-- (case-sensitive). ratio: optional width/height, defaults to DEFAULT_RATIO.
local APPS = {
	{ class = "^vlc$", title = "VLC media player$" },
	{ class = "^org%.gnome%.loupe$" },
	{ class = "^org%.gnome%.nautilus$" },
	{ class = "^dev%.duxlabs%.files$" },
	{ class = "^dolphin$" },
	{ class = "^org%.kde%.dolphin$" },
	{ class = "^thunar$" },
	{ class = "^nemo$" },
	{ class = "^caja$" },
	{ class = "^pcmanfm" },
	{ class = "^krusader$" },
	{ class = "^konqueror$" },
	{ class = "^dev%.duxlabs%.shell$", title = "^Settings$" },
	{ class = "^com%.danklinux%.dms$", title = "^Settings$" },
	{ class = "^org%.localsend%.localsend_app$", ratio = 1100 / 720 },
	{ class = "^localsend_app$", ratio = 1100 / 720 },
	{ class = "^localsend$", ratio = 1100 / 720 },
}

-- Tag modal dialogs so the handler can leave them next to their parent.
hl.window_rule({ match = { modal = true }, tag = "+float-placement-skip" })

local function nonempty(a, b)
	if a and a ~= "" then
		return a
	end
	return b or ""
end

local function find_app(w)
	local cls = nonempty(w.class, w.initial_class):lower()
	local title = nonempty(w.title, w.initial_title)
	for _, app in ipairs(APPS) do
		if cls:match(app.class) and (not app.title or title:match(app.title)) then
			return app
		end
	end
	return nil
end

local function has_tag(w, tag)
	local tags = w.tags
	if type(tags) == "string" then
		return tags:find(tag, 1, true) ~= nil
	end
	if type(tags) == "table" then
		for _, t in pairs(tags) do
			if type(t) == "string" and t:find(tag, 1, true) then
				return true
			end
		end
	end
	return false
end

-- Logical usable area: scale and rotation applied, reserved (bars) removed.
local function usable_area(m)
	local s = (m.scale and m.scale > 0) and m.scale or 1
	local mw, mh = m.width / s, m.height / s
	if ((tonumber(m.transform) or 0) % 2) == 1 then
		mw, mh = mh, mw
	end
	local r = type(m.reserved) == "table" and m.reserved or {}
	local left, top = r.left or 0, r.top or 0
	local right, bottom = r.right or 0, r.bottom or 0
	return m.x + left, m.y + top, mw - left - right, mh - top - bottom
end

local function fit_size(aw, ah, ratio)
	local w, h
	if aw >= ah then
		h = ah * LANDSCAPE_H
		w = h * ratio
		if w > aw * LANDSCAPE_MAX_W then
			w = aw * LANDSCAPE_MAX_W
			h = w / ratio
		end
	else
		w = aw * PORTRAIT_W
		h = w / ratio
		if h > ah * PORTRAIT_MAX_H then
			h = ah * PORTRAIT_MAX_H
			w = h * ratio
		end
	end
	return math.floor(w + 0.5), math.floor(h + 0.5)
end

local function place(w)
	if not w or not w.floating then
		return
	end
	if w.workspace and w.workspace.special then
		return
	end
	if has_tag(w, "float-placement-skip") then
		return
	end
	local app = find_app(w)
	if not app then
		return
	end

	local main_ws = hl.get_workspace(MAIN_WORKSPACE)
	local m = main_ws and main_ws.monitor
	if not m then
		return
	end

	local shown = m.active_workspace
	if shown and shown.id and (not w.workspace or w.workspace.id ~= shown.id) then
		hl.dispatch(hl.dsp.window.move({ workspace = shown.id, window = w }))
	end

	local ax, ay, aw, ah = usable_area(m)
	local nw, nh = fit_size(aw, ah, app.ratio or DEFAULT_RATIO)
	hl.dispatch(hl.dsp.window.resize({ x = nw, y = nh, relative = false, window = w }))
	hl.dispatch(hl.dsp.window.move({
		x = math.floor(ax + (aw - nw) / 2),
		y = math.floor(ay + (ah - nh) / 2),
		relative = false,
		window = w,
	}))
end

hl.on("window.open", function(w)
	pcall(place, w)
end)
