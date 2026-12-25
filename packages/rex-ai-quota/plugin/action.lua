-- The ai_quota action for the configuration file: toggles a dashboard beside
-- the focused pane.
--
--   require("ai-quota.action")
--   rex.bind("shift+cmd+a", "ai_quota")
--
-- The action runs on the client's server (the app's own on macOS) but creates
-- the block on the server that owns the session. A server without this
-- plugin refuses the flavor, and the action reports that instead of
-- borrowing the block from another host.
local FLAVOR = "com.whexy.ai-quota.dashboard"

local function window_of(blocks, block_id)
	for _, block in ipairs(blocks) do
		if block.block_id == block_id then
			return block.window_id
		end
	end
end

rex.action({
	name = "ai_quota",
	title = "Toggle AI Quota",
	description = "Show or hide the Claude and Codex quota dashboard beside the focused pane",
	run = function(ctx)
		local listed, err = rex.session.list_blocks({})
		if err ~= nil then
			error(err, 0)
		end
		local blocks = listed.blocks or {}
		local window = ctx.block_id and window_of(blocks, ctx.block_id)

		local closed = false
		for _, block in ipairs(blocks) do
			if block.flavor == FLAVOR and (window == nil or block.window_id == window) then
				rex.block(block.block_id):close({})
				closed = true
			end
		end
		if closed then
			return { closed = true }
		end

		local created, create_err = rex.session.new_split({
			anchor_id = ctx.block_id,
			direction = "horizontal",
			side = "after",
			ratio = 0.6,
			layout = rex.layout.block({ flavor = FLAVOR }),
		})
		if create_err ~= nil then
			if tostring(create_err):find("flavor", 1, true) then
				error("AI quota isn't available on this server", 0)
			end
			error(create_err, 0)
		end
		return { block_id = created.block_ids[1] }
	end,
})
