--!strict
--[[
	@class ManagedPluginProxy.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ManagedPluginProxy = require("ManagedPluginProxy")
local PluginHostTestUtils = require("PluginHostTestUtils")
local Signal = require("Signal")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeRegistry = require("StudioBridgeRegistry")
local StudioBridgeTypes = require("StudioBridgeTypes")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local controller: any = PluginHostTestUtils.setup()

	controller.unloading = controller.maid:Add(Signal.new())
	controller.registered = {}
	controller.host = {
		Version = StudioBridgeHostConstants.HOST_INTERFACE_VERSION,
		RegisterHandler = function(_self, definition, _handler)
			table.insert(controller.registered, definition.Name)
			return function() end
		end,
	} :: StudioBridgeTypes.Host
	controller.createdMaid = controller.maid:Add(Maid.new())
	controller.proxy = ManagedPluginProxy.new(controller.plugin :: any, {
		scope = "plugin-a",
		loadId = "load-1",
		maid = controller.createdMaid,
		unloading = controller.unloading,
		host = controller.host,
	})

	return controller
end

describe("ManagedPluginProxy.new", function()
	it("should forward methods to the real plugin", function()
		local controller = setup()

		local widget = controller.proxy:CreateDockWidgetPluginGui("Widget", nil)

		expect(widget.Parent).toBe(controller.created)

		controller:Destroy()
	end)

	it("should forward property reads and writes", function()
		local controller = setup()

		expect(controller.proxy.Name).toEqual("FakePlugin")
		controller.proxy.Name = "Renamed"
		expect(controller.plugin.Name).toEqual("Renamed")

		controller:Destroy()
	end)

	it("should scope widget, action and menu IDs to the plugin", function()
		local controller = setup()

		local widget = controller.proxy:CreateDockWidgetPluginGui("Widget", nil)
		local action = controller.proxy:CreatePluginAction("Action", "Text", "Tip")
		local menu = controller.proxy:CreatePluginMenu("Menu")

		expect(widget.Name).toEqual(ManagedPluginProxy.scopeId("plugin-a", "Widget"))
		expect(action.Name).toEqual(ManagedPluginProxy.scopeId("plugin-a", "Action"))
		expect(menu.Name).toEqual(ManagedPluginProxy.scopeId("plugin-a", "Menu"))

		controller:Destroy()
	end)

	it("should scope toolbar button IDs to the plugin and this load of it", function()
		local controller = setup()

		local toolbar = controller.proxy:CreateToolbar("Tools")
		local button = toolbar:CreateButton("Button", "Tip", "")

		expect(toolbar.Name).toEqual("Tools")
		expect(button.Name).toEqual(
			ManagedPluginProxy.scopeId("plugin-a", ManagedPluginProxy.scopeId("load-1", "Button"))
		)

		controller:Destroy()
	end)

	it("should keep settings separate per plugin", function()
		local controller = setup()

		controller.proxy:SetSetting("Volume", 5)

		expect(controller.proxy:GetSetting("Volume")).toEqual(5)
		expect(controller.settings.Volume).toBeNil()
		expect(controller.settings[ManagedPluginProxy.scopeId("plugin-a", "Volume")]).toEqual(5)

		controller:Destroy()
	end)

	it("should give what Create methods return to the maid", function()
		local controller = setup()

		local widget = controller.proxy:CreateDockWidgetPluginGui("Widget", nil)
		local button = controller.proxy:CreateToolbar("Tools"):CreateButton("Button", "Tip", "")
		controller.createdMaid:DoCleaning()

		expect(widget.Parent).toBeNil()
		expect(button.Parent).toBeNil()

		controller:Destroy()
	end)

	it("should deactivate the real plugin on cleanup when the plugin activated it", function()
		local controller = setup()

		controller.proxy:Activate(false)
		expect(controller.plugin:IsActivated()).toEqual(true)
		controller.createdMaid:DoCleaning()

		expect(controller.plugin:IsActivated()).toEqual(false)

		controller:Destroy()
	end)

	it("should have its own Unloading", function()
		local controller = setup()

		expect(controller.proxy.Unloading).toBe(controller.unloading)

		controller:Destroy()
	end)

	it("should hold the host where StudioBridgeRegistry finds it", function()
		local controller = setup()

		expect(rawget(controller.proxy, StudioBridgeHostConstants.PROXY_HOST_KEY)).toBe(controller.host)

		local registry = controller.maid:Add(StudioBridgeRegistry.new(controller.proxy))
		registry:RegisterAction({ Name = "Count", Description = "Counts", Args = {} }, function()
			return 0
		end)

		expect(controller.registered).toEqual({ "Count" })

		controller:Destroy()
	end)
end)
