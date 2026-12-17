--!strict
--[[
	@class IdleServiceClient.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local IdleServiceClient = require("IdleServiceClient")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PlayerMock = require("PlayerMock")
local ServiceBag = require("ServiceBag")
local StepUtils = require("StepUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local function setup()
	local maid = Maid.new()

	local serviceBag = maid:Add(ServiceBag.new())

	local player = maid:Add(PlayerMock.new({ UserId = 90061001 }))
	player.Parent = Workspace
	maid:GiveTask(PlayerMock.setMockedLocalPlayer(player))

	local idleServiceClient: IdleServiceClient.IdleServiceClient = serviceBag:GetService(IdleServiceClient) :: any
	serviceBag:Init()
	serviceBag:Start()

	local function spawnCharacter(): BasePart
		local character = PlayerMock.loadMinimalCharacterAsync(player)
		local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart
		rootPart.Anchored = false
		return rootPart
	end

	local function waitForSample(): ()
		local steppedSignal = StepUtils.getSteppedSignal()
		steppedSignal:Wait()
		steppedSignal:Wait()
	end

	local controller = {
		player = player,
		idleServiceClient = idleServiceClient,
		spawnCharacter = spawnCharacter,
		waitForSample = waitForSample,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("IdleServiceClient", function()
	it("is not idle without a character", function()
		JestUtils.useFakeTimers()
		local controller = setup()

		jest.advanceTimersByTime(1000)

		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(false)

		controller:Destroy()
	end)

	it("goes idle after standing still for half a second", function()
		JestUtils.useFakeTimers()
		local controller = setup()

		controller.spawnCharacter()
		controller.waitForSample()

		jest.advanceTimersByTime(499)
		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(false)

		jest.advanceTimersByTime(1)
		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(true)

		controller:Destroy()
	end)

	it("stays active while moving and goes idle once it stops", function()
		JestUtils.useFakeTimers()
		local controller = setup()

		local rootPart = controller.spawnCharacter()
		rootPart.AssemblyLinearVelocity = Vector3.new(16, 0, 0)
		controller.waitForSample()

		jest.advanceTimersByTime(1000)
		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(false)

		rootPart.AssemblyLinearVelocity = Vector3.zero
		controller.waitForSample()

		jest.advanceTimersByTime(500)
		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(true)

		controller:Destroy()
	end)

	it("stops being idle when the character is removed", function()
		JestUtils.useFakeTimers()
		local controller = setup()

		controller.spawnCharacter()
		controller.waitForSample()
		jest.advanceTimersByTime(500)
		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(true)

		PlayerMock.removeCharacter(controller.player)

		expect(controller.idleServiceClient:IsHumanoidIdle()).toBe(false)

		controller:Destroy()
	end)
end)
