--!strict
--[[
	@class Binder.Loading.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Binder = require("Binder")
local BinderTestUtils = require("BinderTestUtils")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Signal = require("Signal")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local NOT_STARTED_WARNING_DELAY_SECONDS = 30

describe("Binder load abandonment", function()
	it("does not bind a class when the instance is removed while the constructor yields", function()
		local controller = BinderTestUtils.setup()

		local entered = Signal.new()
		local resume = Signal.new()
		local constructed = 0

		local binder = controller.addBinder(function(inst)
			constructed += 1
			entered:Fire()
			resume:Wait()
			return { instance = inst }
		end)
		controller.initServiceBag()

		local inst = controller.newInstance()
		binder:Tag(inst)

		-- The constructor may run synchronously on Tag or be deferred; wait until it has entered.
		if constructed == 0 then
			entered:Wait()
		end

		expect(constructed).toEqual(1)
		expect(binder:Get(inst)).toBeNil()

		binder:Untag(inst)
		resume:Fire()

		expect(binder:Get(inst)).toBeNil()
		expect(constructed).toEqual(1)

		controller:Destroy()
	end)
end)

describe("Binder not started warning", function()
	it("warns only once the binder has gone unstarted for the full delay", function()
		local controller = BinderTestUtils.setup()
		JestUtils.useFakeTimers()

		local warnSpy = jest.spyOn(jest.globalEnv, "warn").mockImplementation(function() end)
		controller.maid:GiveTask(function()
			warnSpy.mockRestore()
		end)

		local binder = controller.maid:Add(Binder.new(controller.uniqueTag(), BinderTestUtils.noopConstructor))
		binder:Init()
		local warning = string.format("Binder %q is not loaded. Call :Start() on it!", binder:GetTag())

		jest.advanceTimersByTime(5 * 1000)
		expect(warnSpy).never.toHaveBeenCalledWith(warning)

		jest.advanceTimersByTime((NOT_STARTED_WARNING_DELAY_SECONDS - 5) * 1000)
		expect(warnSpy).toHaveBeenCalledWith(warning)

		controller:Destroy()
	end)
end)
