--!strict
--[[
	@class CoreGuiEnabler.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local CoreGuiEnabler = require("CoreGuiEnabler")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ObservableSpy = require("ObservableSpy")
local PlayerMock = require("PlayerMock")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local maid = Maid.new()

	local player = maid:Add(PlayerMock.new({ UserId = 66123001 }))
	player.Parent = Workspace
	maid:Add(PlayerMock.setMockedLocalPlayer(player))

	local controller = {
		maid = maid,
		player = player,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("CoreGuiEnabler.Disable", function()
	it("records the disable on the mocked local player and restores on enable", function()
		local controller = setup()
		local key = {}

		CoreGuiEnabler:Disable(key, Enum.CoreGuiType.Backpack)
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.Backpack)).toBe(
			false
		)

		CoreGuiEnabler:Enable(key, Enum.CoreGuiType.Backpack)
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.Backpack)).toBe(
			true
		)

		controller:Destroy()
	end)

	it("keeps the state disabled while any key still holds it", function()
		local controller = setup()
		local keyA = {}
		local keyB = {}

		CoreGuiEnabler:Disable(keyA, Enum.CoreGuiType.Health)
		CoreGuiEnabler:Disable(keyB, Enum.CoreGuiType.Health)

		CoreGuiEnabler:Enable(keyA, Enum.CoreGuiType.Health)
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.Health)).toBe(
			false
		)
		expect(CoreGuiEnabler:IsEnabled(Enum.CoreGuiType.Health)).toBe(false)

		CoreGuiEnabler:Enable(keyB, Enum.CoreGuiType.Health)
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.Health)).toBe(
			true
		)
		expect(CoreGuiEnabler:IsEnabled(Enum.CoreGuiType.Health)).toBe(true)

		controller:Destroy()
	end)

	it("returns a cleanup callback that re-enables the state", function()
		local controller = setup()

		local cleanup = CoreGuiEnabler:Disable({}, Enum.CoreGuiType.PlayerList)
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.PlayerList)).toBe(
			false
		)

		cleanup()
		expect(PlayerMock.readLookup(controller.player, "StarterGui.SetCoreGuiEnabled", Enum.CoreGuiType.PlayerList)).toBe(
			true
		)

		controller:Destroy()
	end)

	it("errors on an unknown state", function()
		local controller = setup()

		expect(function()
			CoreGuiEnabler:Disable({}, "never_added_state")
		end).toThrow()

		controller:Destroy()
	end)
end)

describe("CoreGuiEnabler.ObserveIsEnabled", function()
	it("emits the current state immediately and again on change", function()
		local controller = setup()
		local key = {}

		local seen =
			controller.maid:Add(ObservableSpy.new(CoreGuiEnabler:ObserveIsEnabled(Enum.CoreGuiType.EmotesMenu)))

		CoreGuiEnabler:Disable(key, Enum.CoreGuiType.EmotesMenu)
		CoreGuiEnabler:Enable(key, Enum.CoreGuiType.EmotesMenu)

		expect(seen.Values).toEqual({ true, false, true })

		controller:Destroy()
	end)
end)
