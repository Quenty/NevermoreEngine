--!strict
--[[
	@class Binder.AddFrameBudget.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local BinderTestUtils = require("BinderTestUtils")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local StepUtils = require("StepUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local CONSTRUCTOR_COST_MS = 2
local ADD_FRAME_BUDGET_SECONDS = 0.003

describe("Binder.SetAddFrameBudget", function()
	it("builds tagged instances a few per frame", function()
		local controller = BinderTestUtils.setup()
		local binder = controller.addBinder(function(inst)
			jest.advanceTimersByTime(CONSTRUCTOR_COST_MS)
			return { instance = inst }
		end)
		binder:SetAddFrameBudget(ADD_FRAME_BUDGET_SECONDS)
		controller.initServiceBag()
		JestUtils.useFakeTimers()

		for _ = 1, 5 do
			binder:Tag(controller.newInstance())
		end
		StepUtils.deferWait()

		expect(#binder:GetAll()).toEqual(0)

		jest.runOnlyPendingTimers()
		expect(#binder:GetAll()).toEqual(2)

		jest.runOnlyPendingTimers()
		expect(#binder:GetAll()).toEqual(4)

		jest.runOnlyPendingTimers()
		expect(#binder:GetAll()).toEqual(5)

		controller:Destroy()
	end)

	it("skips an instance untagged before its turn", function()
		local controller = BinderTestUtils.setup()
		local constructedInstSet = {}
		local binder = controller.addBinder(function(inst)
			jest.advanceTimersByTime(CONSTRUCTOR_COST_MS)
			constructedInstSet[inst] = true
			return { instance = inst }
		end)
		binder:SetAddFrameBudget(ADD_FRAME_BUDGET_SECONDS)
		controller.initServiceBag()
		JestUtils.useFakeTimers()

		local instList = {}
		for index = 1, 3 do
			instList[index] = controller.newInstance()
			binder:Tag(instList[index])
		end
		StepUtils.deferWait()

		jest.runOnlyPendingTimers()
		expect(#binder:GetAll()).toEqual(2)

		local lastInst = instList[3]
		binder:Untag(lastInst)
		StepUtils.deferWait()
		jest.runOnlyPendingTimers()

		expect(#binder:GetAll()).toEqual(2)
		expect(constructedInstSet[lastInst]).toBeNil()

		controller:Destroy()
	end)

	it("uses the budget it was given", function()
		local controller = BinderTestUtils.setup()
		local binder = controller.addBinder(function(inst)
			jest.advanceTimersByTime(CONSTRUCTOR_COST_MS)
			return { instance = inst }
		end)
		binder:SetAddFrameBudget(0.005)
		controller.initServiceBag()
		JestUtils.useFakeTimers()

		for _ = 1, 5 do
			binder:Tag(controller.newInstance())
		end
		StepUtils.deferWait()

		jest.runOnlyPendingTimers()
		expect(#binder:GetAll()).toEqual(3)

		controller:Destroy()
	end)

	it("can't be set after Start", function()
		local controller = BinderTestUtils.setup()
		local binder = controller.addBinder(BinderTestUtils.noopConstructor)
		controller.initServiceBag()

		expect(function()
			binder:SetAddFrameBudget(ADD_FRAME_BUDGET_SECONDS)
		end).toThrow("Set before Start")

		controller:Destroy()
	end)
end)
