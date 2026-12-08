--!strict
--[[
	@class PluginHostMessages.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ActionRouter = require("ActionRouter")
local Jest = require("Jest")
local PluginHost = require("PluginHost")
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
	controller.sent = {}
	controller.maid:GiveTask(function()
		controller.router:Destroy()
	end)
	PluginHostMessages.register(controller.router, controller.host, {
		sendMessage = function(message)
			table.insert(controller.sent, message)
		end,
		getLogs = function()
			return { entries = {}, total = 0, bufferCapacity = 0 }
		end,
	})

	function controller.installWithHandler(pluginId: string, name: string, handler: any)
		local tree = controller.newTree()
		controller.host:Install(pluginId, "hash-1", { tree })
		controller.maid
			:Add(StudioBridgeRegistry.new(controller.host:GetProxy(tree)))
			:RegisterHandler({ Name = name, Description = "", Args = {}, ResponseType = `{name}Done` }, handler)
	end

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
					definitions = {
						{ Name = "Count", Description = "Counts parts", Args = {}, ResponseType = "actionResult" },
					},
					scripts = {},
				},
				{ pluginId = "plugin-b", hash = "hash-2", definitions = {}, scripts = {} },
			},
		})

		controller:Destroy()
	end)
end)

describe("listPlugins with added files", function()
	it("should list the files added to each plugin with their hashes", function()
		local controller = setup()
		controller.host:Install("plugin-a", "hash-1", { controller.newTree() })
		controller.host:InstallScriptAsync("plugin-a", "Tools", "tools-hash", "local _ = 1")

		local response = controller.dispatch("listPlugins", {})

		expect(response and response.payload.plugins[1].scripts).toEqual({ { name = "Tools", hash = "tools-hash" } })

		controller:Destroy()
	end)
end)

describe("installScript", function()
	it("should refuse a payload without pluginId, name, hash and source", function()
		local controller = setup()

		local response = controller.dispatch("installScript", { pluginId = "plugin-a", name = "Tools" })

		expect(response and response.payload.code).toEqual("INVALID_PAYLOAD")

		controller:Destroy()
	end)
end)

describe("removeScript", function()
	it("should report whether the file was added", function()
		local controller = setup()
		controller.host:Install("plugin-a", "hash-1", { controller.newTree() })
		controller.host:InstallScriptAsync("plugin-a", "Tools", "tools-hash", "local _ = 1")

		local first = controller.dispatch("removeScript", { pluginId = "plugin-a", name = "Tools" })
		local second = controller.dispatch("removeScript", { pluginId = "plugin-a", name = "Tools" })

		expect(first and first.type).toEqual("removeScriptResult")
		expect(first and first.payload.removed).toEqual(true)
		expect(second and second.payload.removed).toEqual(false)

		controller:Destroy()
	end)
end)

describe("invokeAction", function()
	it("should answer with the handler the plugin registered, typed by its definition", function()
		local controller = setup()
		controller.installWithHandler("plugin-a", "ping", function(payload, context)
			return { echo = payload.value, sessionId = context.SessionId }
		end)

		local response =
			controller.dispatch("invokeAction", { pluginId = "plugin-a", name = "ping", payload = { value = 5 } })

		expect(response).toBeNil()
		expect(controller.sent).toEqual({
			{
				type = "pingDone",
				sessionId = "session-1",
				requestId = "req-1",
				payload = { echo = 5, sessionId = "session-1" },
			},
		})

		controller:Destroy()
	end)

	it("should keep each plugin's names its own", function()
		local controller = setup()
		controller.installWithHandler("plugin-a", "ping", function()
			return { from = "a" }
		end)
		controller.installWithHandler("plugin-b", "ping", function()
			return { from = "b" }
		end)

		controller.dispatch("invokeAction", { pluginId = "plugin-a", name = "ping", payload = {} })

		expect(controller.sent[1].payload).toEqual({ from = "a" })

		controller:Destroy()
	end)

	it("should give only studio-bridge's own actions LoadScript", function()
		local controller = setup()
		local hasLoadScript = {}
		controller.installWithHandler(PluginHost.ACTIONS_PLUGIN_ID, "ping", function(_payload, context)
			hasLoadScript.actions = context.LoadScript ~= nil
			return {}
		end)
		controller.installWithHandler("plugin-a", "ping", function(_payload, context)
			hasLoadScript.guest = context.LoadScript ~= nil
			return {}
		end)

		controller.dispatch("invokeAction", { pluginId = PluginHost.ACTIONS_PLUGIN_ID, name = "ping", payload = {} })
		controller.dispatch("invokeAction", { pluginId = "plugin-a", name = "ping", payload = {} })

		expect(hasLoadScript).toEqual({ actions = true, guest = false })

		controller:Destroy()
	end)

	it("should answer UNKNOWN_PLUGIN for a plugin that isn't running", function()
		local controller = setup()

		local response = controller.dispatch("invokeAction", { pluginId = "plugin-a", name = "ping", payload = {} })

		expect(response and response.type).toEqual("error")
		expect(response and response.payload.code).toEqual("UNKNOWN_PLUGIN")

		controller:Destroy()
	end)

	it("should answer UNKNOWN_REQUEST for a name the plugin didn't register", function()
		local controller = setup()
		controller.installWithHandler("plugin-a", "ping", function()
			return {}
		end)

		local response = controller.dispatch("invokeAction", { pluginId = "plugin-a", name = "pong", payload = {} })

		expect(response and response.payload.code).toEqual("UNKNOWN_REQUEST")

		controller:Destroy()
	end)

	it("should refuse a payload without pluginId and name", function()
		local controller = setup()

		local response = controller.dispatch("invokeAction", { name = "ping" })

		expect(response and response.payload.code).toEqual("INVALID_PAYLOAD")

		controller:Destroy()
	end)
end)
