-- Fetches the quota API document. The only module that does I/O.
--
-- Every block of the plugin shares one copy, so several open dashboards make
-- one request per interval. refresh() must run where Rex lets a callback wait,
-- such as a timer: handle:wait() suspends only that callback.
local M = {}

local state = {
	doc = nil, -- last document that decoded
	fetched_at = nil, -- when doc arrived
	attempted_at = nil, -- when the last request finished, good or bad
	error = nil, -- why the last attempt failed, cleared by the next success
	busy_until = nil, -- set while a request runs
}

function M.snapshot()
	return state
end

-- Rex drops a waiting callback when its block closes, so a request may never
-- report back. Past curl's own limit it counts as lost.
local MAX_TIME = 10
local LOST_AFTER = MAX_TIME + 5

local function attempt(curl, url)
	local handle = rex.exec.start({
		curl,
		"--fail",
		"--silent",
		"--show-error",
		"--max-time",
		tostring(MAX_TIME),
		url,
	})
	local result = handle:wait()
	if not result.ok then
		local reason = (result.stderr or ""):gsub("%s+$", "")
		return nil, reason ~= "" and reason or ("curl exited with " .. tostring(result.code))
	end
	local ok, doc = pcall(rex.json.decode, result.stdout)
	if not ok or type(doc) ~= "table" or type(doc.providers) ~= "table" then
		return nil, "the quota API answered with something that is not a quota report"
	end
	return doc
end

-- Fetches when the copy is older than config.interval seconds, or always
-- with force. config: { curl, url, interval }. Returns true when it changed
-- the state.
function M.refresh(config, force)
	local now = rex.time.now()
	if state.busy_until and now < state.busy_until then
		return false
	end
	if not force and state.attempted_at and now - state.attempted_at < config.interval then
		return false
	end
	state.busy_until = now + LOST_AFTER
	local doc, err = attempt(config.curl, config.url)
	state.busy_until = nil
	state.attempted_at = rex.time.now()
	if doc then
		state.doc, state.fetched_at, state.error = doc, state.attempted_at, nil
	else
		-- The last good report stays on screen beside the error.
		state.error = err
	end
	return true
end

return M
