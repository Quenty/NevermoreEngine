--!strict
--[[
	@class ImmediateScheduler.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local ImmediateCoreUtils = require("ImmediateCoreUtils")
local ImmediateScheduler = require("ImmediateScheduler")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local maid = Maid.new()

	local controller = {
		maid = maid,
		scheduler = maid:Add(ImmediateScheduler.new()),
		newRuntime = function(): ImmediateCoreUtils.ImmediateRuntime
			local serviceBag = maid:Add(ServiceBag.new())
			return maid:Add(ImmediateCoreUtils.createImmediateRuntime(serviceBag, function(_path: string)
				return nil
			end))
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("ImmediateScheduler.RegisterSystem disposer", function()
	it("unregisters only while the same table is still registered", function()
		local controller = setup()
		local scheduler = controller.scheduler
		local firstDestroyed = 0
		local secondDestroyed = 0
		local first = {
			name = "alpha",
			system = function() end,
			Destroy = function()
				firstDestroyed += 1
			end,
		}
		local second = {
			name = "alpha",
			system = function() end,
			Destroy = function()
				secondDestroyed += 1
			end,
		}

		local disposeFirst = scheduler:RegisterSystem(first)
		scheduler:RegisterSystem(second)

		expect(firstDestroyed).toEqual(1)
		expect(secondDestroyed).toEqual(0)

		disposeFirst()

		expect(firstDestroyed).toEqual(1)
		expect(secondDestroyed).toEqual(0)

		scheduler:Destroy()
		expect(secondDestroyed).toEqual(1)

		controller:Destroy()
	end)
end)

describe("ImmediateScheduler.Destroy", function()
	it("completes without recursion and destroys registered systems once", function()
		local controller = setup()
		local scheduler = controller.scheduler
		local destroyed = 0
		scheduler:RegisterSystem({
			name = "alpha",
			system = function() end,
			Destroy = function()
				destroyed += 1
			end,
		})

		scheduler:Destroy()
		expect(destroyed).toEqual(1)

		controller:Destroy()
	end)

	it("can tick before destroy", function()
		local controller = setup()
		local scheduler = controller.scheduler
		local rt = controller.newRuntime()
		local ran = 0
		scheduler:RegisterSystem({
			name = "alpha",
			system = function()
				ran += 1
			end,
		})
		scheduler:Tick(rt)
		expect(ran).toEqual(1)
		scheduler:Destroy()

		controller:Destroy()
	end)
end)
