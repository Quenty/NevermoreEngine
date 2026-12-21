--!strict
--[[
	@class PlayerSettings.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PlayerMock = require("PlayerMock")
local PlayerSettings = require("PlayerSettings")
local PlayerSettingsUtils = require("PlayerSettingsUtils")
local PromiseTestUtils = require("PromiseTestUtils")
local Remoting = require("Remoting")
local ServiceBag = require("ServiceBag")
local SettingsDataService = require("SettingsDataService")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local DEFAULT_VOLUME = 0.5
local DEFAULT_INTERACT_KEY = Enum.KeyCode.F
local DEFAULT_TITLE = "Guest"

local function setup()
	local maid = Maid.new()

	local serviceBag = maid:Add(ServiceBag.new())
	serviceBag:GetService(SettingsDataService)
	local playerSettingsBinder = serviceBag:GetService(PlayerSettings)
	serviceBag:Init()
	serviceBag:Start()

	local player = maid:Add(PlayerMock.new({ UserId = 1 }))
	player.Parent = Workspace
	maid:GiveTask(PlayerMock.setMockedLocalPlayer(player))

	local folder = maid:Add(PlayerSettingsUtils.create())
	folder.Parent = player

	local playerSettings = assert(playerSettingsBinder:Bind(folder), "No playerSettings")
	playerSettings:EnsureInitialized("volume", DEFAULT_VOLUME)
	playerSettings:EnsureInitialized("interactKey", DEFAULT_INTERACT_KEY)
	playerSettings:EnsureInitialized("title", DEFAULT_TITLE)

	local clientRemoting: any = maid:Add(Remoting.new(folder, "PlayerSettings", Remoting.Realms.CLIENT))

	local controller = {
		maid = maid,
		getVolume = function(): any
			return folder:GetAttribute(PlayerSettingsUtils.getAttributeName("volume"))
		end,
		getInteractKey = function(): any
			return folder:GetAttribute(PlayerSettingsUtils.getAttributeName("interactKey"))
		end,
		getTitle = function(): any
			return folder:GetAttribute(PlayerSettingsUtils.getAttributeName("title"))
		end,
		getUnknownSetting = function(): any
			return folder:GetAttribute(PlayerSettingsUtils.getAttributeName("unknownSetting"))
		end,
		getLoadedSetting = function(): any
			return folder:GetAttribute(PlayerSettingsUtils.getAttributeName("loadedSetting"))
		end,
		setLoadedSetting = function(value: any): ()
			folder:SetAttribute(PlayerSettingsUtils.getAttributeName("loadedSetting"), value)
		end,
		requestUpdateSettings = function(settingsMap: { [string]: any }): ()
			PromiseTestUtils.awaitFulfilled(clientRemoting.RequestUpdateSettings:PromiseInvokeServer(settingsMap))
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("PlayerSettings client updates", function()
	it("applies a value of the setting's type", function()
		local controller = setup()

		controller.requestUpdateSettings({ volume = 0.75 })

		expect(controller.getVolume()).toEqual(0.75)

		controller:Destroy()
	end)

	it("refuses a value of the wrong type", function()
		local controller = setup()

		controller.requestUpdateSettings({ volume = "loud" })

		expect(controller.getVolume()).toEqual(DEFAULT_VOLUME)

		controller:Destroy()
	end)

	it("refuses NaN", function()
		local controller = setup()

		controller.requestUpdateSettings({ volume = 0 / 0 })

		expect(controller.getVolume()).toEqual(DEFAULT_VOLUME)

		controller:Destroy()
	end)

	it("refuses infinity", function()
		local controller = setup()

		controller.requestUpdateSettings({ volume = math.huge })
		controller.requestUpdateSettings({ volume = -math.huge })

		expect(controller.getVolume()).toEqual(DEFAULT_VOLUME)

		controller:Destroy()
	end)

	it("refuses clearing a setting", function()
		local controller = setup()

		controller.requestUpdateSettings({ volume = 0.75 })
		controller.requestUpdateSettings({ volume = PlayerSettingsUtils.encodeForNetwork(nil) })

		expect(controller.getVolume()).toEqual(0.75)

		controller:Destroy()
	end)

	it("refuses a string for an Enum setting", function()
		local controller = setup()

		controller.requestUpdateSettings({ interactKey = "loud" })

		expect(controller.getInteractKey()).toEqual(PlayerSettingsUtils.encodeForAttribute(DEFAULT_INTERACT_KEY))

		controller:Destroy()
	end)

	it("refuses an item of another Enum for an Enum setting", function()
		local controller = setup()

		controller.requestUpdateSettings({ interactKey = PlayerSettingsUtils.encodeForNetwork(Enum.Material.Plastic) })

		expect(controller.getInteractKey()).toEqual(PlayerSettingsUtils.encodeForAttribute(DEFAULT_INTERACT_KEY))

		controller:Destroy()
	end)

	it("applies an item of the setting's Enum", function()
		local controller = setup()

		controller.requestUpdateSettings({ interactKey = PlayerSettingsUtils.encodeForNetwork(Enum.KeyCode.G) })

		expect(controller.getInteractKey()).toEqual(PlayerSettingsUtils.encodeForAttribute(Enum.KeyCode.G))

		controller:Destroy()
	end)

	it("refuses an Enum for a string setting", function()
		local controller = setup()

		controller.requestUpdateSettings({ title = PlayerSettingsUtils.encodeForNetwork(Enum.KeyCode.G) })

		expect(controller.getTitle()).toEqual(DEFAULT_TITLE)

		controller:Destroy()
	end)

	it("checks a setting without a default against its current type", function()
		local controller = setup()
		controller.setLoadedSetting(3)

		controller.requestUpdateSettings({ loadedSetting = "loud" })
		expect(controller.getLoadedSetting()).toEqual(3)

		controller.requestUpdateSettings({ loadedSetting = 4 })
		expect(controller.getLoadedSetting()).toEqual(4)

		controller:Destroy()
	end)

	it("refuses a setting the server never initialized", function()
		local controller = setup()

		controller.requestUpdateSettings({ unknownSetting = 1 })

		expect(controller.getUnknownSetting()).toEqual(nil)

		controller:Destroy()
	end)
end)
