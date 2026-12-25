-- lua tests.lua FIXTURE.json   (from this folder; the build runs it with
-- ai-quota-popup's fixture, a report from the same API)
package.path = "plugin/lib/?.lua;" .. package.path

-- render/tui.lua builds styles when it loads; tests only read bar_cells.
rex = { tui = {
	style = function()
		return function(text)
			return text
		end
	end,
} }

local source = require("aiquota.source")
local model = require("aiquota.model")
local tui = require("aiquota.render.tui")

local failures, count = 0, 0
local function test(name, fn)
	count = count + 1
	local ok, err = pcall(fn)
	if not ok then
		failures = failures + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(actual, expected, what)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", what or "value", tostring(expected), tostring(actual)), 2)
	end
end

local function read_json(path)
	local file = assert(io.open(path))
	local text = file:read("*a")
	file:close()
	-- The fixture is plain JSON; a few rewrites make it a Lua table literal.
	text = text:gsub("%[", "{"):gsub("%]", "}"):gsub('"([^"]-)"%s*:', '["%1"]='):gsub("null", "nil")
	return assert(loadstring("return " .. text))()
end

local SPECS = {
	{ id = "claude", title = "Claude", accent = "#d97757" },
	{ id = "codex", title = "Codex", accent = "#10a37f" },
}

test("parse_time reads UTC stamps", function()
	eq(model.parse_time("1970-01-01T00:00:00Z"), 0)
	eq(model.parse_time("2026-12-26T06:00:00Z"), 1798264800)
	eq(model.parse_time("2024-02-29T12:30:15.250Z"), 1709209815)
	eq(model.parse_time("2026-12-26T06:00:00+01:00"), nil, "offset stamps")
end)

test("window labels", function()
	eq(model.window_label("5-hour"), "5h")
	eq(model.window_label("weekly"), "Weekly")
	eq(model.window_label("weekly fable"), "Weekly fable")
	eq(model.window_label("120-minute"), "2h")
	eq(model.window_label("90-minute"), "90m")
end)

test("countdowns", function()
	eq(model.countdown(nil), "—")
	eq(model.countdown(-5), "now")
	eq(model.countdown(3 * 3600 + 7 * 60 + 59), "3:07")
	eq(model.countdown(47 * 3600 + 59 * 60), "47:59")
	eq(model.countdown(100 * 3600), "4d 4h")
end)

test("fixture: windows sorted by span, pace from reset time", function()
	local doc = read_json(assert(arg[1], "usage: lua tests.lua FIXTURE.json"))
	local now = model.parse_time("2026-09-22T22:09:00Z")
	-- The fixture lists its windows by span already.
	local meters = doc.providers[1].accounts[1].meters
	meters[1], meters[3] = meters[3], meters[1]
	local view = model.build(doc, SPECS, now)
	local claude, codex = view.providers[1], view.providers[2]
	eq(claude.plan, "Max plan")
	eq(#claude.windows, 3)
	eq(claude.windows[1].label, "5h")
	eq(claude.windows[1].remaining, 97)
	eq(claude.windows[1].countdown, "4:51")
	-- 4h51m of a 5h window left: 9 minutes, 3%, gone.
	eq(string.format("%.2f", claude.windows[1].elapsed), "0.03")
	eq(codex.windows[2].remaining, 66)
end)

test("best account is the one with the most headroom", function()
	local doc = {
		providers = {
			{
				provider = "codex",
				accounts = {
					{
						name = "a",
						plan = "Plus",
						meters = {
							{ label = "weekly", percent = 90, reset_in = 60 },
							{ label = "5-hour", percent = 5 },
						},
					},
					{
						name = "b",
						plan = "Pro",
						meters = {
							{ label = "weekly", percent = 60, reset_in = 60 },
							{ label = "review", percent = 99 },
						},
					},
					{ name = "c", error = "token expired", meters = {} },
				},
			},
		},
	}
	local codex = model.build(doc, SPECS, 0).providers[2]
	eq(codex.plan, "Pro")
	eq(codex.accounts, 2)
	eq(#codex.windows, 1, "review pool left out")
	eq(codex.windows[1].state, "warning")
	eq(codex.windows[1].countdown, "0:01", "reset_in used without reset_at")
end)

test("states and errors", function()
	eq(model.state(20), "critical")
	eq(model.state(50), "warning")
	eq(model.state(51), "ok")
	local doc = { providers = { { provider = "claude", accounts = { { name = "x", error = "401", meters = {} } } } } }
	local view = model.build(doc, SPECS, 0)
	eq(view.providers[1].error, "x: 401")
	eq(view.providers[2].error, "not in the quota report")
	eq(#model.build(nil, SPECS, 0).providers, 2, "no document yet")
end)

test("bar cells: eighths and pace marker", function()
	local cells = tui.bar_cells(10, 0.55, 0.3)
	local glyphs = {}
	for i, cell in ipairs(cells) do
		glyphs[i] = cell.glyph
	end
	eq(#cells, 10)
	-- 5.5 cells filled: five full, one half, marker over the fill at cell 4.
	eq(table.concat(glyphs), "   │ ▌    ")
	eq(cells[4].bg, "fill", "marker over fill")
	eq(cells[5].bg, "fill")
	eq(cells[7].bg, "track")
	eq(tui.bar_cells(10, 0.2, 1)[10].glyph, "│", "marker stays inside the bar")
	eq(tui.bar_cells(10, 0.2, 0.9)[10].bg, "track", "marker over the track")
end)

test("a request lost with its block does not stop later ones", function()
	local now, started = 1000, 0
	rex.time = {
		now = function()
			return now
		end,
	}
	rex.exec = {
		start = function()
			started = started + 1
			return { wait = coroutine.yield }
		end,
	}
	local config = { curl = "curl", url = "", interval = 30 }
	local function refresh()
		coroutine.wrap(source.refresh)(config, true)
	end
	refresh()
	now = now + 9
	refresh()
	eq(started, 1, "requests while one may still run")
	now = now + 10
	refresh()
	eq(started, 2, "requests after the first is lost")
end)

print(string.format("%d tests, %d failed", count, failures))
os.exit(failures == 0 and 0 or 1)
