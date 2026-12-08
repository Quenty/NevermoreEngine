--!strict
--[[
	@class PluginHostMessages.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ActionRouter = require("ActionRouter")
local Jest = require("Jest")
local PluginHostMessages = require("PluginHostMessages")
local PluginHostTestUtils = require("PluginHostTestUtils")
local StudioBridgeRegistry = require("StudioBridgeRegistry")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local controller: any = PluginHostTestUtils.setup()

	controller.host = controller.newHost()
	controller.router = ActionRouter.new()
	controller.maid:GiveTask(function()
		controller.router:Destroy()
	end)
	PluginHostMessages.register(controller.router, controller.host)

	function controller.dispatch(messageType: string, payload: { [string]: any }): ActionRouter.Message?
		return controller.router:Dispatch({
			type = messageType,
			sessionId = "session-1",
			payload = payload,
			requestId = "req-1",
		})
	end

	return controller
end

describe("installPlugin", function()
	it("should refuse a payload without pluginId, hash and data", function()
		local controller = setup()

		local response = controller.dispatch("installPlugin", { pluginId = "plugin-a" })

		expect(response and response.type).toEqual("error")
		expect(response and response.payload.code).toEqual("INVALID_PAYLOAD")

		controller:Destroy()
	end)

	it("should skip a plugin already installed with the same hash", function()
		local controller = setup()
		local tree = controller.newTree()
		controller.host:Install("plugin-a", "hash-1", { tree })

		local response = controller.dispatch("installPlugin", {
			pluginId = "plugin-a",
			hash = "hash-1",
			data = "not a model",
		})

		expect(response and response.type).toEqual("installPluginResult")
		expect(response and response.payload).toEqual({ pluginId = "plugin-a", hash = "hash-1", skipped = true })
		expect(tree.Parent).toBe(controller.container)

		controller:Destroy()
	end)
end)

describe("uninstallPlugin", function()
	it("should report whether the plugin was installed", function()
		local controller = setup()
		controller.host:Install("plugin-a", "hash-1", { controller.newTree() })

		local first = controller.dispatch("uninstallPlugin", { pluginId = "plugin-a" })
		local second = controller.dispatch("uninstallPlugin", { pluginId = "plugin-a" })

		expect(first and first.type).toEqual("uninstallPluginResult")
		expect(first and first.payload).toEqual({ pluginId = "plugin-a", uninstalled = true })
		expect(second and second.payload).toEqual({ pluginId = "plugin-a", uninstalled = false })

		controller:Destroy()
	end)

	it("should refuse a payload without a pluginId", function()
		local controller = setup()

		local response = controller.dispatch("uninstallPlugin", {})

		expect(response and response.payload.code).toEqual("INVALID_PAYLOAD")

		controller:Destroy()
	end)
end)

describe("listPlugins", function()
	it("should list each plugin with its hash and the definitions it registered", function()
		local controller = setup()
		local tree = controller.newTree()
		controller.host:Install("plugin-b", "hash-2", { controller.newTree() })
		controller.host:Install("plugin-a", "hash-1", { tree })
		controller.maid
			:Add(StudioBridgeRegistry.new(controller.host:GetProxy(tree)))
			:RegisterAction({ Name = "Count", Description = "Counts parts", Args = {} }, function()
				return 0
			end)

		local response = controller.dispatch("listPlugins", {})

		expect(response and response.type).toEqual("listPluginsResult")
		expect(response and response.payload).toEqual({
			plugins = {
				{
					pluginId = "plugin-a",
					hash = "hash-1",
					definitions = { { Name = "Count", Description = "Counts parts", Args = {} } },
				},
				{ pluginId = "plugin-b", hash = "hash-2", definitions = {} },
			},
		})

		controller:Destroy()
	end)
end)
