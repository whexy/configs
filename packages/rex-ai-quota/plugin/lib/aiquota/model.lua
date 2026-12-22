-- Turns a quota API document into the view model every renderer draws.
--
-- Pure: no Rex calls, no I/O, and the time comes in as an argument, so plain
-- Lua 5.1 runs it in tests. The rules follow summary.jq in the dotfiles'
-- ai-quota-popup package, which the status bars use, so the block and the
-- bars agree on which account and window matter.
local M = {}

-- Seconds since the epoch for a UTC "YYYY-MM-DDTHH:MM:SS[.fff]Z" stamp.
-- os.time would read the fields as local time.
function M.parse_time(text)
	if type(text) ~= "string" then
		return nil
	end
	local y, mo, d, h, mi, s = text:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	if not y or not text:match("Z$") then
		return nil
	end
	y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
	-- Days from civil, Howard Hinnant's algorithm.
	if mo <= 2 then
		y = y - 1
	end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	local days = era * 146097 + doe - 719468
	return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(s)
end

local SPANS = { daily = 86400, weekly = 604800, monthly = 2592000 }
local UNITS = { minute = 60, hour = 3600, day = 86400, week = 604800 }

local function span(meter)
	if (meter.duration_seconds or 0) > 0 then
		return meter.duration_seconds
	end
	local label = meter.label:lower()
	if SPANS[label] then
		return SPANS[label]
	end
	if label:match("^weekly ") then
		return SPANS.weekly
	end
	local n, unit = label:match("^(%d+)-(%a+)$")
	if n and UNITS[unit] then
		return tonumber(n) * UNITS[unit]
	end
	return math.huge
end

-- "5-hour" -> "5h", "weekly fable" -> "Weekly fable", "90-minute" -> "90m".
function M.window_label(label)
	local lower = label:lower()
	for name in pairs(SPANS) do
		if lower == name then
			return name:sub(1, 1):upper() .. name:sub(2)
		end
	end
	if lower:match("^weekly ") then
		return "Weekly " .. label:sub(8)
	end
	local n = label:match("^(%d+)-hour$")
	if n then
		return n .. "h"
	end
	n = label:match("^(%d+)-minute$")
	if n then
		n = tonumber(n)
		return n % 60 == 0 and (n / 60) .. "h" or n .. "m"
	end
	return label
end

-- Matches summary.jq: "h:mm" under 48 hours, then "Nd Hh".
function M.countdown(seconds)
	if seconds == nil then
		return "—"
	end
	if seconds <= 0 then
		return "now"
	end
	seconds = math.floor(seconds)
	local hours = math.floor(seconds / 3600)
	if hours >= 48 then
		return string.format("%dd %dh", math.floor(hours / 24), hours % 24)
	end
	return string.format("%d:%02d", hours, math.floor((seconds % 3600) / 60))
end

function M.state(remaining)
	if remaining <= 20 then
		return "critical"
	elseif remaining <= 50 then
		return "warning"
	end
	return "ok"
end

local function used(meter)
	return meter.pct or meter.percent or 0
end

-- The code-review pool never blocks normal work, so it is left out.
local function coding(account)
	local out = {}
	for _, meter in ipairs(account.meters or {}) do
		if not meter.label:lower():match("^review") then
			out[#out + 1] = meter
		end
	end
	return out
end

local function window(meter, now)
	local remaining = math.max(0, math.min(100, 100 - used(meter)))
	local reset_at = M.parse_time(meter.reset_at)
	local reset_in = reset_at and reset_at - now or meter.reset_in
	local length = span(meter)
	local elapsed
	if reset_in and length ~= math.huge then
		elapsed = math.max(0, math.min(1, 1 - reset_in / length))
	end
	return {
		label = M.window_label(meter.label),
		remaining = remaining,
		reset_in = reset_in,
		countdown = M.countdown(reset_in),
		-- Share of the window already gone; at an even pace, remaining quota
		-- would be 1 - elapsed.
		elapsed = elapsed,
		state = M.state(remaining),
		span = length,
	}
end

local function by_span(a, b)
	if span(a) ~= span(b) then
		return span(a) < span(b)
	end
	return a.label < b.label
end

local function provider_view(spec, record, now)
	local view = { id = spec.id, title = spec.title, accent = spec.accent, windows = {} }
	if not record then
		view.state, view.error = "error", "not in the quota report"
		return view
	end

	-- The best account is the one whose most-exhausted window has the most
	-- left: burning one account to zero costs nothing while another has room.
	local best, best_binding, healthy, first_error = nil, nil, 0, nil
	for _, account in ipairs(record.accounts or {}) do
		local meters = coding(account)
		if account.error then
			first_error = first_error or (account.name or "account") .. ": " .. tostring(account.error)
		elseif #meters > 0 then
			healthy = healthy + 1
			local binding = 0
			for _, meter in ipairs(meters) do
				binding = math.max(binding, used(meter))
			end
			if not best or binding < best_binding then
				best, best_binding = account, binding
			end
		end
	end

	if not best then
		view.state, view.error = "error", first_error or "no usable coding-quota windows"
		return view
	end

	local meters = coding(best)
	table.sort(meters, by_span)
	for _, meter in ipairs(meters) do
		view.windows[#view.windows + 1] = window(meter, now)
	end
	view.plan = best.plan
	view.account = best.name
	view.accounts = healthy
	view.remaining = math.max(0, 100 - best_binding)
	view.state = M.state(view.remaining)
	return view
end

-- doc: the decoded API document, or nil. specs: the providers to show, as
-- { id, title, accent, aliases? }. now: seconds since the epoch.
function M.build(doc, specs, now)
	local records = {}
	for _, record in ipairs(doc and doc.providers or {}) do
		records[record.provider] = record
	end
	local providers = {}
	for _, spec in ipairs(specs) do
		local record = records[spec.id]
		for _, alias in ipairs(spec.aliases or {}) do
			record = record or records[alias]
		end
		providers[#providers + 1] = provider_view(spec, record, now)
	end
	return { updated_at = doc and M.parse_time(doc.updated_at), providers = providers }
end

return M
