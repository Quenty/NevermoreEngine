--!strict
--[[
	@class Aggregator.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Aggregator = require("Aggregator")
local AggregatorConfigUtils = require("AggregatorConfigUtils")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local BATCH_DELAY_MS = 100

local function setup(config: (string | AggregatorConfigUtils.PartialAggregatorConfig)?)
	local maid = Maid.new()
	maid:GiveTask(JestUtils.useFakeTimers())

	local controller
	controller = {
		maid = maid,
		queryList = {} :: { { number } },
		missingIdSet = {} :: { [number]: true },
		isQueryFailing = false,
		pendingQuery = nil :: Promise.Promise<any>?,
		aggregator = nil :: any,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	controller.aggregator = maid:Add(Aggregator.new(config or "AggregatorSpec", function(idList: { number })
		local sortedIdList = table.clone(idList)
		table.sort(sortedIdList)
		table.insert(controller.queryList, sortedIdList)

		if controller.isQueryFailing then
			return Promise.rejected("Query failed")
		end
		if controller.pendingQuery then
			return controller.pendingQuery
		end

		local resultList = {}
		for _, id in idList do
			if not controller.missingIdSet[id] then
				table.insert(resultList, { Id = id })
			end
		end
		return Promise.resolved(resultList)
	end))

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("Aggregator.Promise", function()
	it("sends requests made together as one query", function()
		local controller = setup()

		local firstPromise = controller.aggregator:Promise(1)
		local secondPromise = controller.aggregator:Promise(2)
		expect(#controller.queryList).toEqual(0)

		jest.advanceTimersByTime(BATCH_DELAY_MS)

		expect(controller.queryList).toEqual({ { 1, 2 } })
		expect(PromiseTestUtils.awaitFulfilled(firstPromise)).toEqual({ Id = 1 })
		expect(PromiseTestUtils.awaitFulfilled(secondPromise)).toEqual({ Id = 2 })

		controller:Destroy()
	end)

	it("returns the same promise for an id requested twice", function()
		local controller = setup()

		local promise = controller.aggregator:Promise(1)
		expect(controller.aggregator:Promise(1)).toBe(promise)

		jest.advanceTimersByTime(BATCH_DELAY_MS)
		expect(#controller.queryList).toEqual(1)

		controller:Destroy()
	end)

	it("queries an id again after its query failed", function()
		local controller = setup()
		controller.isQueryFailing = true

		local failedPromise = controller.aggregator:Promise(1)
		jest.advanceTimersByTime(BATCH_DELAY_MS)
		PromiseTestUtils.awaitRejected(failedPromise)

		controller.isQueryFailing = false
		local retryPromise = controller.aggregator:Promise(1)
		jest.advanceTimersByTime(BATCH_DELAY_MS)

		expect(retryPromise).never.toBe(failedPromise)
		expect(PromiseTestUtils.awaitFulfilled(retryPromise)).toEqual({ Id = 1 })
		expect(#controller.queryList).toEqual(2)

		controller:Destroy()
	end)

	it("queries an id again after it was missing from the result", function()
		local controller = setup()
		controller.missingIdSet[1] = true

		local failedPromise = controller.aggregator:Promise(1)
		jest.advanceTimersByTime(BATCH_DELAY_MS)
		PromiseTestUtils.awaitRejected(failedPromise)

		controller.missingIdSet[1] = nil
		local retryPromise = controller.aggregator:Promise(1)
		jest.advanceTimersByTime(BATCH_DELAY_MS)

		expect(PromiseTestUtils.awaitFulfilled(retryPromise)).toEqual({ Id = 1 })
		expect(#controller.queryList).toEqual(2)

		controller:Destroy()
	end)

	it("sends a full batch at once", function()
		local controller = setup({ debugName = "AggregatorSpec", maxBatchSize = 2 })

		controller.aggregator:Promise(1)
		controller.aggregator:Promise(2)

		expect(controller.queryList).toEqual({ { 1, 2 } })

		controller:Destroy()
	end)

	it("waits the interval, scaled by how full the last batch was, and sends one batch each time", function()
		local controller = setup({
			debugName = "AggregatorSpec",
			maxBatchSize = 2,
			minSendIntervalSeconds = 1,
		})

		controller.aggregator:Promise(1)
		jest.advanceTimersByTime(BATCH_DELAY_MS)
		expect(controller.queryList).toEqual({ { 1 } })

		for id = 2, 4 do
			controller.aggregator:Promise(id)
		end

		jest.advanceTimersByTime(499)
		expect(#controller.queryList).toEqual(1)

		jest.advanceTimersByTime(1)
		expect(#controller.queryList).toEqual(2)
		expect(#controller.queryList[2]).toEqual(2)

		jest.advanceTimersByTime(999)
		expect(#controller.queryList).toEqual(2)

		jest.advanceTimersByTime(1)
		expect(#controller.queryList).toEqual(3)
		expect(#controller.queryList[3]).toEqual(1)

		controller:Destroy()
	end)

	it("waits for a throttled query to settle before sending the next", function()
		local controller = setup({
			debugName = "AggregatorSpec",
			maxBatchSize = 2,
			minSendIntervalSeconds = 1,
		})
		local pendingQuery = Promise.new()
		controller.pendingQuery = pendingQuery

		controller.aggregator:Promise(1)
		controller.aggregator:Promise(2)
		expect(#controller.queryList).toEqual(1)

		controller.pendingQuery = nil
		controller.aggregator:Promise(3)
		jest.advanceTimersByTime(5000)
		expect(#controller.queryList).toEqual(1)

		pendingQuery:Resolve({ { Id = 1 }, { Id = 2 } })
		jest.advanceTimersByTime(999)
		expect(#controller.queryList).toEqual(1)

		jest.advanceTimersByTime(1)
		expect(controller.queryList[2]).toEqual({ 3 })

		controller:Destroy()
	end)

	it("rejects requests still waiting to be sent when destroyed", function()
		local controller = setup()

		local promise = controller.aggregator:Promise(1)
		controller.aggregator:Destroy()

		expect(promise:IsRejected()).toEqual(true)
		expect(#controller.queryList).toEqual(0)

		controller:Destroy()
	end)
end)
