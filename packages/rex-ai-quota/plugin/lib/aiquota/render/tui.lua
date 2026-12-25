-- Draws the view model (model.lua) into a Rex terminal frame.
--
-- This is the only module that knows about cells and rex.tui. A renderer for
-- native graphical blocks would take the same view model and replace it.
local M = {}

local style = rex.tui.style

local PALETTE = {
	track = "#3a3a3c",
	dim = "#8e8e93",
	marker = "#f5f5f7",
	warning = "#ffd60a",
	critical = "#ff453a",
}

local EIGHTHS = { "▏", "▎", "▍", "▌", "▋", "▊", "▉" }
local LOGO_WIDTH = 12
local LOGO_ROWS = 6
local GUTTER = 3

-- rex.tui.style builds a new style object per call; draws happen every
-- second, so reuse them.
local styles = {}
local function cached(fg, bg, bold)
	local key = tostring(fg) .. "|" .. tostring(bg) .. "|" .. tostring(bold)
	local s = styles[key]
	if not s then
		s = style({ fg = fg, bg = bg, bold = bold or nil })
		styles[key] = s
	end
	return s
end

local dim = cached(PALETTE.dim)

local function state_color(state, accent)
	return PALETTE[state] or accent
end

-- Spans for a bar `width` cells wide, filled to `fraction` with ⅛-cell
-- steps. `pace` (0..1) puts a marker where the fill would end if the quota
-- were spent evenly across the window: fill past the marker means headroom,
-- fill short of it means burning faster than time passes.
function M.bar_cells(width, fraction, pace)
	local units = math.floor(width * 8 * math.max(0, math.min(1, fraction)) + 0.5)
	local marker
	if pace then
		marker = math.min(width - 1, math.floor(width * math.max(0, math.min(1, pace))))
	end
	local cells = {}
	for i = 0, width - 1 do
		local covered = math.max(0, math.min(8, units - i * 8))
		local cell
		if i == marker then
			cell = { glyph = "│", fg = "marker", bg = covered >= 4 and "fill" or "track" }
		elseif covered == 8 then
			cell = { glyph = " ", bg = "fill" }
		elseif covered == 0 then
			cell = { glyph = " ", bg = "track" }
		else
			cell = { glyph = EIGHTHS[covered], fg = "fill", bg = "track" }
		end
		cells[#cells + 1] = cell
	end
	return cells
end

local function bar_spans(width, fraction, pace, fill)
	local colors = { fill = fill, track = PALETTE.track, marker = PALETTE.marker }
	local spans, run, run_key = {}, {}, nil
	local function flush()
		if #run > 0 then
			local fg, bg = run_key:match("^(.-)|(.*)$")
			spans[#spans + 1] = cached(colors[fg], colors[bg])(table.concat(run))
			run = {}
		end
	end
	for _, cell in ipairs(M.bar_cells(width, fraction, pace)) do
		local key = tostring(cell.fg) .. "|" .. cell.bg
		if key ~= run_key then
			flush()
			run_key = key
		end
		run[#run + 1] = cell.glyph
	end
	flush()
	return spans
end

local function draw_logo(frame, x, y, mask, color)
	local ink = cached(color)
	for row = 1, #mask, 2 do
		local top, bottom = mask[row], mask[row + 1] or ""
		local cells = {}
		for col = 1, #top do
			local t, b = top:sub(col, col) == "#", bottom:sub(col, col) == "#"
			cells[#cells + 1] = t and b and "█" or t and "▀" or b and "▄" or " "
		end
		frame:print(x, y + (row - 1) / 2, ink(table.concat(cells)))
	end
end

local function ago(seconds)
	seconds = math.max(0, math.floor(seconds))
	if seconds < 60 then
		return seconds .. "s ago"
	elseif seconds < 3600 then
		return math.floor(seconds / 60) .. "m ago"
	end
	return math.floor(seconds / 3600) .. "h ago"
end

local function draw_header(frame, status, now)
	local note
	if status.fetched_at then
		note = dim("  ·  updated " .. ago(now - status.fetched_at))
	elseif status.busy_until or not status.error then
		note = dim("  ·  loading…")
	end
	frame:print(2, 1, cached(nil, nil, true)("AI quota"), note or "")
	if status.error then
		local text = rex.text.truncate("⚠ " .. status.error, math.max(10, frame.width - 4))
		frame:print(2, 2, cached(PALETTE.critical)(text))
	end
end

local function label_width(view)
	local width = 0
	for _, provider in ipairs(view.providers) do
		for _, window in ipairs(provider.windows) do
			width = math.max(width, rex.text.width(window.label))
		end
	end
	return math.min(width, 16)
end

-- Fixed-width tail: " 73% left  ↻ 4d 20h".
local TAIL = 22

local function draw_window(frame, x, y, width, labels, window, accent)
	local color = state_color(window.state, accent)
	local bar_width = width - labels - 1 - TAIL
	local spans = { dim(rex.text.pad(rex.text.truncate(window.label, labels), labels) .. " ") }
	if bar_width >= 6 then
		for _, span in
			ipairs(bar_spans(bar_width, window.remaining / 100, window.elapsed and 1 - window.elapsed, color))
		do
			spans[#spans + 1] = span
		end
	end
	spans[#spans + 1] = cached(PALETTE[window.state], nil, true)(string.format(" %3d%%", window.remaining))
	spans[#spans + 1] = dim(" left  ↻ " .. window.countdown)
	frame:print(x, y, unpack(spans))
end

local function draw_provider(frame, y, provider, logos, labels)
	local with_logo = frame.width >= 60 and logos[provider.id]
	local x = with_logo and 2 + LOGO_WIDTH + GUTTER or 2
	local width = frame.width - x - 1
	if with_logo then
		draw_logo(frame, 2, y, logos[provider.id], provider.accent)
	end

	local title = { cached(provider.accent, nil, true)(provider.title) }
	if provider.plan then
		title[#title + 1] = dim("  " .. provider.plan)
	end
	if (provider.accounts or 0) > 1 then
		title[#title + 1] = dim(string.format("  ·  best of %d accounts", provider.accounts))
	end
	frame:print(x, y, unpack(title))

	if provider.error then
		frame:print(x, y + 1, cached(PALETTE.critical)(rex.text.truncate(provider.error, width)))
	end
	for i, window in ipairs(provider.windows) do
		draw_window(frame, x, y + i, width, labels, window, provider.accent)
	end

	local rows = 1 + math.max(#provider.windows, provider.error and 1 or 0)
	return with_logo and math.max(rows, LOGO_ROWS) or rows
end

-- view: model.build's result. status: source.snapshot(). logos: id -> mask.
function M.draw(frame, view, status, logos, now)
	-- Cuts return their two frames in screen order, top to bottom.
	local body, footer = frame:cut_bottom(1)
	footer:hints({ { key = "r", label = "refresh" } })

	draw_header(body, status, now)
	local y = status.error and 4 or 3
	local labels = label_width(view)
	for _, provider in ipairs(view.providers) do
		if y > body.height then
			break
		end
		y = y + draw_provider(body, y, provider, logos, labels) + 1
	end
end

return M
