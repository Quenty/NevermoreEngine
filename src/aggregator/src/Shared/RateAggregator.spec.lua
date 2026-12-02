--!strict
--[[
	@class RateAggregator.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")
local RateAggregator = require("RateAggregator")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local QUEUE_DRAIN_MS = 1000

local function setup()
	local maid = Maid.new()
	maid:GiveTask(JestUtils.useFakeTimers())

	local controller
	controller = {
		maid = maid,
		queryCount = 0,
		isQueryFailing = false,
		rateAggregator = nil :: any,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	controller.rateAggregator = maid:Add(RateAggregator.new(function(value: number)
		controller.queryCount += 1

		if controller.isQueryFailing then
			return Promise.rejected("Query failed")
		end
		return Promise.resolved(value * 2)
	end))

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("RateAggregator.Promise", function()
	it("returns the same promise for a value requested twice", function()
		local controller = setup()

		local promise = controller.rateAggregator:Promise(1)
		expect(controller.rateAggregator:Promise(1)).toBe(promise)

		jest.advanceTimersByTime(QUEUE_DRAIN_MS)
		expect(PromiseTestUtils.awaitFulfilled(promise)).toEqual(2)
		expect(controller.queryCount).toEqual(1)

		controller:Destroy()
	end)

	it("queries a value again after its query failed", function()
		local controller = setup()
		controller.isQueryFailing = true

		local failedPromise = controller.rateAggregator:Promise(1)
		jest.advanceTimersByTime(QUEUE_DRAIN_MS)
		PromiseTestUtils.awaitRejected(failedPromise)

		controller.isQueryFailing = false
		local retryPromise = controller.rateAggregator:Promise(1)
		jest.advanceTimersByTime(QUEUE_DRAIN_MS)

		expect(PromiseTestUtils.awaitFulfilled(retryPromise)).toEqual(2)
		expect(controller.queryCount).toEqual(2)

		controller:Destroy()
	end)
end)
