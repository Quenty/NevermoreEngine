--!strict
--[[
	@class AggregatorConfigUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local AggregatorConfigUtils = require("AggregatorConfigUtils")
local Jest = require("Jest")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("AggregatorConfigUtils.createAggregatorConfig", function()
	it("fills in defaults", function()
		expect(AggregatorConfigUtils.createAggregatorConfig({ debugName = "Spec" })).toEqual({
			debugName = "Spec",
			maxBatchSize = 200,
			batchDelaySeconds = 0.1,
			minSendIntervalSeconds = 0,
		})
	end)

	it("keeps what it was given", function()
		local config = AggregatorConfigUtils.createAggregatorConfig({
			debugName = "Spec",
			maxBatchSize = 50,
			batchDelaySeconds = 0.5,
			minSendIntervalSeconds = 2,
		})

		expect(config.maxBatchSize).toEqual(50)
		expect(config.batchDelaySeconds).toEqual(0.5)
		expect(config.minSendIntervalSeconds).toEqual(2)
	end)

	it("rejects a bad value", function()
		expect(function()
			AggregatorConfigUtils.createAggregatorConfig({ debugName = "Spec", maxBatchSize = 0 })
		end).toThrow("Bad maxBatchSize")
		expect(function()
			AggregatorConfigUtils.createAggregatorConfig({ debugName = "Spec", minSendIntervalSeconds = -1 })
		end).toThrow("Bad minSendIntervalSeconds")
	end)
end)
