--!strict
--[[
	@class ServiceBag.FrameBudget.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local FRAME_BUDGET_SECONDS = 0.004
local SERVICE_INIT_COST_SECONDS = 0.003

type ServiceOptions = {
	initCostSeconds: number?,
	initDependencies: { any }?,
}

local function setup()
	local maid = Maid.new()
	maid:GiveTask(JestUtils.useFakeTimers())

	local serviceBag = maid:Add(ServiceBag.new())

	local controller
	controller = {
		maid = maid,
		serviceBag = serviceBag,
		eventList = {} :: { string },
		isStarted = false,
		newService = function(name: string, options: ServiceOptions?): any
			local serviceDefinition = {}
			serviceDefinition.ServiceName = name

			function serviceDefinition.Init(_self, bag: ServiceBag.ServiceBag)
				if options and options.initDependencies then
					for _, dependency in options.initDependencies do
						bag:GetService(dependency)
					end
				end

				if options and options.initCostSeconds then
					jest.advanceTimersByTime(options.initCostSeconds * 1000)
				end

				table.insert(controller.eventList, name .. ".init")
			end

			function serviceDefinition.Start(_self)
				table.insert(controller.eventList, name .. ".start")
			end

			return serviceDefinition
		end,
		newServiceTree = function(): any
			local dependencyList = {}
			for _, name in { "A", "B", "C" } do
				table.insert(
					dependencyList,
					controller.newService(name, { initCostSeconds = SERVICE_INIT_COST_SECONDS } :: ServiceOptions)
				)
			end

			return controller.newService("Root", { initDependencies = dependencyList } :: ServiceOptions)
		end,
		initAndStart = function()
			task.spawn(function()
				serviceBag:Init()
				serviceBag:Start()
				controller.isStarted = true
			end)
		end,
		stepFrame = function()
			jest.runOnlyPendingTimers()
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("ServiceBag.SetInitFrameBudget", function()
	it("waits a frame once the frame's budget is spent, keeping dependencies first", function()
		local controller = setup()
		controller.serviceBag:GetService(controller.newServiceTree())
		controller.serviceBag:SetInitFrameBudget(FRAME_BUDGET_SECONDS)

		controller.initAndStart()

		expect(controller.isStarted).toEqual(false)
		expect(controller.eventList).toEqual({ "A.init", "B.init" })

		controller.stepFrame()

		expect(controller.isStarted).toEqual(true)
		expect(controller.eventList).toEqual({
			"A.init",
			"B.init",
			"C.init",
			"Root.init",
			"Root.start",
			"C.start",
			"B.start",
			"A.start",
		})

		controller:Destroy()
	end)

	it("does everything at once without a budget", function()
		local controller = setup()
		controller.serviceBag:GetService(controller.newServiceTree())

		controller.initAndStart()

		expect(controller.isStarted).toEqual(true)
		expect(#controller.eventList).toEqual(8)

		controller:Destroy()
	end)

	it("still errors when a service yields in its own Init", function()
		local controller = setup()
		local yieldingService = {
			ServiceName = "Yielding",
			Init = function(_self, _bag)
				task.wait()
			end,
		}
		controller.serviceBag:GetService(yieldingService)
		controller.serviceBag:SetInitFrameBudget(FRAME_BUDGET_SECONDS)

		expect(function()
			controller.serviceBag:Init()
		end).toThrow("yielded")

		controller:Destroy()
	end)

	it("can't be set once Init has run", function()
		local controller = setup()
		controller.serviceBag:Init()

		expect(function()
			controller.serviceBag:SetInitFrameBudget(FRAME_BUDGET_SECONDS)
		end).toThrow("Set the budget before Init")

		controller:Destroy()
	end)
end)
