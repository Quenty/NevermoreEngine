--!strict
--[[
	@class ImmediateHotReloadInstall.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ImmediateCoreUtils = require("ImmediateCoreUtils")
local ImmediateHotReloadInstall = require("ImmediateHotReloadInstall")
local ImmediateScheduler = require("ImmediateScheduler")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ServiceBag = require("ServiceBag")
local StepUtils = require("StepUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local FIXTURES = script.Parent.fixtures

local PLAY_SERVER: ImmediateHotReloadInstall.PlayContext = {
	isStudioPlay = true,
	isServer = true,
}

local PLAY_CLIENT: ImmediateHotReloadInstall.PlayContext = {
	isStudioPlay = true,
	isServer = false,
}

type Runtime = ImmediateCoreUtils.ImmediateRuntime<{ [string]: any }>

local function setup()
	local maid = Maid.new()

	local controller
	controller = {
		maid = maid,
		_rootNameCounter = 0,

		cloneFixture = function(fixtureName: string, canonicalName: string, parent: Instance): ModuleScript
			local fixture = FIXTURES:FindFirstChild(fixtureName)
			assert(fixture and fixture:IsA("ModuleScript"), `missing fixture {fixtureName}`)
			local copy = fixture:Clone()
			copy.Name = canonicalName
			copy.Parent = parent
			return copy
		end,

		addLoader = function(parent: Instance)
			controller.cloneFixture("loader", "loader", parent)
		end,

		newFolder = function(): Instance
			return maid:Add(Instance.new("Folder"))
		end,

		newRuntime = function(): (Runtime, ImmediateScheduler.ImmediateScheduler)
			local scheduler = maid:Add(ImmediateScheduler.new())
			local serviceBag = maid:Add(ServiceBag.new())
			local rt = maid:Add(ImmediateCoreUtils.createImmediateRuntime(serviceBag, function(_path: string)
				return nil
			end, {} :: { [string]: any }))
			return rt, scheduler
		end,

		getSystemsByName = function(scheduler: ImmediateScheduler.ImmediateScheduler): { [string]: any }
			return (scheduler :: any)._systemsByName
		end,

		installLive = function(
			systems: Instance,
			playContext: ImmediateHotReloadInstall.PlayContext
		): (Runtime, ImmediateScheduler.ImmediateScheduler)
			local rt, scheduler = controller.newRuntime()
			local installer = ImmediateHotReloadInstall.install(systems, playContext)
			installer(rt, scheduler)
			StepUtils.deferWait()
			return rt, scheduler
		end,

		newLiveSystemsUnderReplicatedStorage = function(): (Instance, Instance)
			controller._rootNameCounter = (controller._rootNameCounter :: number) + 1

			local root = controller.newFolder()
			root.Name = `ImmediateHR_{controller._rootNameCounter}`
			local systems: Instance = Instance.new("Folder")
			systems.Name = "systems"
			systems.Parent = root
			controller.addLoader(systems)
			root.Parent = ReplicatedStorage
			return root, systems
		end,

		newShadowRoot = function(rootName: string, fixtureName: string): Instance
			local shadowRoot = controller.newFolder()
			shadowRoot.Name = rootName
			local shadowSystems: Instance = Instance.new("Folder")
			shadowSystems.Name = "systems"
			shadowSystems.Parent = shadowRoot
			controller.addLoader(shadowSystems)
			controller.cloneFixture(fixtureName, "sys_ok", shadowSystems)
			shadowRoot.Parent = ServerScriptService
			return shadowRoot
		end,

		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("ImmediateHotReloadInstall outside Studio play", function()
	it("delegates to RegisterDescendantModuleScripts", function()
		local controller = setup()
		local systems = controller.newFolder()
		controller.addLoader(systems)
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.newRuntime()
		local installer = ImmediateHotReloadInstall.install(systems, {
			isStudioPlay = false,
			isServer = true,
		})
		installer(rt, scheduler)

		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)
		expect(controller.getSystemsByName(scheduler).sys_ok.system).toEqual(expect.any("function"))

		controller:Destroy()
	end)
end)

describe("ImmediateHotReloadInstall live loading", function()
	it("registers via an execution clone on first load", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)

		local sawExecutionClone = false
		for _, child in systems:GetChildren() do
			if string.sub(child.Name, 1, 4) == "_HR_" then
				sawExecutionClone = true
				expect(child:GetAttribute("HotReloaded")).toEqual(true)
			end
		end
		expect(sawExecutionClone).toEqual(true)

		rt.blackboard.version = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.version).toEqual(1)

		controller:Destroy()
	end)

	it("replaces the same scheduler name and Destroy()s the previous system once", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local first = controller.cloneFixture("sys_counted", "sys_counted", systems)

		local _rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		local counted = controller.getSystemsByName(scheduler).sys_counted
		expect(counted).never.toEqual(nil)

		first:Destroy()
		controller.cloneFixture("sys_counted", "sys_counted", systems)
		StepUtils.deferWait()

		expect(counted.getDestroyCount()).toEqual(1)
		expect(controller.getSystemsByName(scheduler).sys_counted).never.toEqual(counted)

		controller:Destroy()
	end)

	it("normalizes explicit names and retires the previous name on change", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local first = controller.cloneFixture("sys_named", "sys_named", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).custom).never.toEqual(nil)
		expect(controller.getSystemsByName(scheduler).sys_named).toEqual(nil)

		first:Destroy()
		controller.cloneFixture("sys_named_v2", "sys_named", systems)
		StepUtils.deferWait()

		expect(controller.getSystemsByName(scheduler).custom).toEqual(nil)
		expect(controller.getSystemsByName(scheduler).custom2).never.toEqual(nil)

		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("named_v2")

		controller:Destroy()
	end)

	it("rejects a duplicate scheduler name and keeps the first registration", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_dup_a", "sys_dup_a", systems)

		local _rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sharedName).never.toEqual(nil)

		controller.cloneFixture("sys_dup_b", "sys_dup_b", systems)
		StepUtils.deferWait()

		expect(controller.getSystemsByName(scheduler).sharedName).never.toEqual(nil)
		expect(controller.getSystemsByName(scheduler).sys_dup_b).toEqual(nil)

		controller:Destroy()
	end)

	it("keeps the previous version when a candidate fails, then recovers", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local first = controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)

		first:Destroy()
		local failing = controller.cloneFixture("sys_fail", "sys_ok", systems)
		StepUtils.deferWait()

		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)
		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok")

		failing:Destroy()
		controller.cloneFixture("sys_ok_v2", "sys_ok", systems)
		StepUtils.deferWait()

		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok_v2")

		controller:Destroy()
	end)

	it("unregisters when the canonical module is removed", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local first = controller.cloneFixture("sys_ok", "sys_ok", systems)

		local _rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)

		first:Destroy()
		StepUtils.deferWait()

		expect(controller.getSystemsByName(scheduler).sys_ok).toEqual(nil)

		controller:Destroy()
	end)

	it("ignores a stale yielding require after a newer revision", function()
		JestUtils.useFakeTimers()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local first = controller.cloneFixture("sys_yield", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sys_ok).toEqual(nil)

		first:Destroy()
		controller.cloneFixture("sys_ok_v2", "sys_ok", systems)
		StepUtils.deferWait()
		jest.runOnlyPendingTimers()

		local executionCloneCount = 0
		for _, child in systems:GetChildren() do
			if string.sub(child.Name, 1, 4) == "_HR_" then
				executionCloneCount += 1
			end
		end
		expect(executionCloneCount).toEqual(1)

		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok_v2")

		controller:Destroy()
	end)

	it("does not treat HotReloaded canonicals as ineligible", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		local module = controller.cloneFixture("sys_ok", "sys_ok", systems)
		module:SetAttribute("HotReloaded", true)

		local _rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)

		controller:Destroy()
	end)

	it("does not register execution-clone instances as canonical systems", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local _rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		local names = {}
		for name in controller.getSystemsByName(scheduler) do
			table.insert(names, name)
		end
		expect(#names).toEqual(1)
		expect(names[1]).toEqual("sys_ok")

		controller:Destroy()
	end)
end)

describe("ImmediateHotReloadInstall shadow publication", function()
	it("discovers a late shadow tree and replaces live canonicals", function()
		local controller = setup()
		local root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_SERVER)
		expect(controller.getSystemsByName(scheduler).sys_ok).never.toEqual(nil)
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok")

		controller.newShadowRoot(root.Name, "sys_ok_v2")
		StepUtils.deferWait()
		StepUtils.deferWait()

		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok_v2")

		controller:Destroy()
	end)

	it("rebinds when the shadow folder is replaced", function()
		local controller = setup()
		local root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_SERVER)

		local firstShadowRoot = controller.newShadowRoot(root.Name, "sys_ok")
		StepUtils.deferWait()

		firstShadowRoot:Destroy()
		controller.newShadowRoot(root.Name, "sys_ok_v2")
		StepUtils.deferWait()
		StepUtils.deferWait()

		rt.blackboard.from = nil
		scheduler:Tick(rt)
		expect(rt.blackboard.from).toEqual("ok_v2")

		controller:Destroy()
	end)

	it("mirrorShadow is a no-op when the live folder is not under ReplicatedStorage", function()
		local controller = setup()
		local systems = controller.newFolder()
		controller.addLoader(systems)
		local cleanup = ImmediateHotReloadInstall.mirrorShadow(systems, PLAY_SERVER)
		cleanup()

		controller:Destroy()
	end)
end)

describe("ImmediateHotReloadInstall cleanup", function()
	it("runtime-first cleanup unregisters systems", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		rt.Destroy()
		expect(controller.getSystemsByName(scheduler).sys_ok).toEqual(nil)
		scheduler:Destroy()

		controller:Destroy()
	end)

	it("scheduler-first cleanup does not error", function()
		local controller = setup()
		local _root, systems = controller.newLiveSystemsUnderReplicatedStorage()
		controller.cloneFixture("sys_ok", "sys_ok", systems)

		local rt, scheduler = controller.installLive(systems, PLAY_CLIENT)
		scheduler:Destroy()
		rt.Destroy()

		controller:Destroy()
	end)
end)
