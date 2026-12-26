--!strict
--[[
	@class Rx.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Observable = require("Observable")
local Rx = require("Rx")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("Rx.combineLatest({})", function()
	local observe = Rx.combineLatest({})
	local externalResult

	it("should execute immediately", function()
		local sub = observe:Subscribe(function(result)
			externalResult = result
		end)

		expect(externalResult).toEqual(expect.any("table"))
		sub:Destroy()
	end)
end)

describe("Rx.combineLatest({ value = 5 })", function()
	local observe = Rx.combineLatest({ value = 5 })
	local externalResult

	it("should execute immediately", function()
		local sub = observe:Subscribe(function(result)
			externalResult = result
		end)

		expect(externalResult).toEqual(expect.any("table"))
		expect(externalResult.value).toEqual(5)
		sub:Destroy()
	end)
end)

describe("Rx.combineLatest({ value = Rx.of(5) })", function()
	local observe = Rx.combineLatest({ value = Rx.of(5) })
	local externalResult

	it("should execute immediately", function()
		local sub = observe:Subscribe(function(result)
			externalResult = result
		end)

		expect(externalResult).toEqual(expect.any("table"))
		expect(externalResult.value).toEqual(5)
		sub:Destroy()
	end)
end)

local REFUSED_DEFER_DEPTH = 81
local RECOVERY_SECONDS = 0.2

local function setup()
	local maid = Maid.new()
	local subscriptions: { any } = {}
	local emitted = {}

	local controller = {
		emitted = emitted,
		source = Observable.new(function(sub)
			table.insert(subscriptions, sub)
			return nil
		end),
	}

	function controller.fire(_self, value: number)
		for _, subscription in subscriptions do
			subscription:Fire(value)
		end
	end

	function controller.record(_self, observable)
		return maid:Add(observable:Subscribe(function(value)
			table.insert(emitted, value)
		end))
	end

	function controller.callAtRefusedDepth(_self, callback: () -> ())
		local hasRun = false
		local function step(depth: number)
			if depth == REFUSED_DEFER_DEPTH then
				hasRun = true
				callback()
			else
				task.defer(step, depth + 1)
			end
		end

		task.delay(0, step, 1)
		task.wait(RECOVERY_SECONDS)
		expect(hasRun).toBe(true)
	end

	function controller.combineValueDefer(_self, source): any
		return Rx.combineLatestDefer({ value = source }):Pipe({
			Rx.map(function(state)
				return state.value
			end) :: any,
		})
	end

	function controller.Destroy(_self)
		maid:DoCleaning()
	end

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("Rx.combineLatestDefer", function()
	it("should emit once with the latest values", function()
		local controller = setup()
		controller:record(controller:combineValueDefer(controller.source))

		controller:fire(1)
		controller:fire(2)
		task.wait()

		expect(controller.emitted).toEqual({ 2 })
	end)

	it("should recover when the engine refuses the defer", function()
		local controller = setup()
		controller:record(controller:combineValueDefer(controller.source))

		controller:callAtRefusedDepth(function()
			controller:fire(1)
		end)
		expect(controller.emitted).toEqual({ 1 })

		controller:fire(2)
		task.wait()
		expect(controller.emitted).toEqual({ 1, 2 })
	end)

	it("should recover refused defers in order", function()
		local controller = setup()
		for index = 1, 5 do
			controller:record(controller:combineValueDefer(controller.source):Pipe({
				Rx.map(function()
					return index
				end) :: any,
			}))
		end

		controller:callAtRefusedDepth(function()
			controller:fire(1)
		end)

		expect(controller.emitted).toEqual({ 1, 2, 3, 4, 5 })
	end)

	it("should emit once through chained defers after a refusal", function()
		local controller = setup()
		controller:record(
			controller:combineValueDefer(controller:combineValueDefer(controller:combineValueDefer(controller.source)))
		)

		for value = 1, 3 do
			controller:callAtRefusedDepth(function()
				controller:fire(value)
			end)
		end

		expect(controller.emitted).toEqual({ 1, 2, 3 })
	end)

	it("should not emit a refused defer after being destroyed", function()
		local controller = setup()
		local sub = controller:record(controller:combineValueDefer(controller.source))

		controller:callAtRefusedDepth(function()
			controller:fire(1)
			sub:Destroy()
		end)

		expect(controller.emitted).toEqual({})
	end)
end)

describe("Rx.throttleDefer", function()
	it("should recover when the engine refuses the defer", function()
		local controller = setup()
		controller:record(controller.source:Pipe({ Rx.throttleDefer() :: any }))

		controller:callAtRefusedDepth(function()
			controller:fire(1)
			controller:fire(2)
		end)
		expect(controller.emitted).toEqual({ 2 })

		controller:fire(3)
		task.wait()
		expect(controller.emitted).toEqual({ 2, 3 })
	end)
end)

describe("Rx.onlyAfterDefer", function()
	it("should recover when the engine refuses the defer", function()
		local controller = setup()

		controller:callAtRefusedDepth(function()
			controller:record(controller.source:Pipe({ Rx.onlyAfterDefer() :: any }))
		end)
		controller:fire(1)

		expect(controller.emitted).toEqual({ 1 })
	end)
end)

describe("Rx.combineLatest with an observable that fails while subscribing", function()
	it("should fail once without erroring for combineLatest", function()
		local fired, failed = 0, 0
		local sub = Rx.combineLatest({ Rx.failed("Failed"), Rx.of(1) }):Subscribe(function()
			fired += 1
		end, function()
			failed += 1
		end)

		expect(fired).toEqual(0)
		expect(failed).toEqual(1)

		sub:Destroy()
	end)

	it("should fail once without erroring for combineLatestDefer", function()
		local fired, failed = 0, 0
		local sub = Rx.combineLatestDefer({ Rx.failed("Failed"), Rx.of(1) }):Subscribe(function()
			fired += 1
		end, function()
			failed += 1
		end)

		expect(fired).toEqual(0)
		expect(failed).toEqual(1)

		sub:Destroy()
	end)
end)
