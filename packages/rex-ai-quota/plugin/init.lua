-- Rex block plugin: a dashboard of AI coding-plan quotas.
--
-- Declared in init.lua, with this folder linked beside it as ai-quota:
--
--   rex.plugin{ name = "ai-quota", module = "ai-quota", settings = {
--     api_url = ..., interval = 30, curl = "/path/to/curl",
--     providers = { { id = "claude", title = "Claude", accent = "#d97757" }, ... },
--   } }
--
-- The dotfiles' Rex module fills the settings from ai-quota-popup/shared.nix.

-- Rex searches only the config folder for modules, so add this plugin's lib.
-- The chunk is named relative to that folder, which package.path starts with.
local root = package.path:match("^([^;]+)/%?%.lua")
local here = root .. "/" .. debug.getinfo(1, "S").source:match("^@?(.*)/[^/]*$")
package.path = here .. "/lib/?.lua;" .. package.path

local model = require("aiquota.model")
local source = require("aiquota.source")
local tui = require("aiquota.render.tui")
local logos = require("aiquota.logos")

local settings = rex.settings or {}
local FETCH = {
	curl = settings.curl or "curl",
	url = assert(settings.api_url, "ai-quota: settings.api_url is required"),
	interval = tonumber(settings.interval) or 30,
}
local PROVIDERS = settings.providers or {}

local function refresh(block, force)
	if source.refresh(FETCH, force) then
		block:redraw()
	end
end

rex.block_type({
	name = "com.whexy.ai-quota.dashboard",
	title = "AI quota",
	description = "Claude and Codex plan quotas, with reset countdowns",

	create = function(block)
		-- Countdowns and "updated … ago" move every second; fetches happen only
		-- once the interval has passed, shared by every open dashboard.
		block:every(1, function()
			refresh(block, false)
			block:redraw()
		end)
		block:after(0, function()
			refresh(block, false)
		end)
		return {}
	end,

	draw = function(block, frame)
		local status = source.snapshot()
		local now = rex.time.now()
		tui.draw(frame, model.build(status.doc, PROVIDERS, now), status, logos, now)
	end,

	keys = {
		r = function(block)
			refresh(block, true)
		end,
	},
})
