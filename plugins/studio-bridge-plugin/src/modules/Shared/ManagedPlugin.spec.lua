--!strict
--[[
	@class ManagedPlugin.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local PluginHostTestUtils = require("PluginHostTestUtils")
local StudioBridgeRegistry = require("StudioBridgeRegistry")
local StudioBridgeTypes = require("StudioBridgeTypes")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local COUNT_DEFINITION: StudioBridgeTypes.HandlerDefinition = {
	Name = "Count",
	Description = "Counts parts",
	Args = {
		{ Type = "string", Name = "ClassName", Description = "The class to count" },
	},
}

describe("ManagedPlugin.GetHandlerDefinitions", function()
	it("should list what the plugin registered through StudioBridgeRegistry, sorted by name", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin = controller.newManagedPlugin()
		local registry = controller.maid:Add(StudioBridgeRegistry.new(managedPlugin:GetProxy()))

		registry:RegisterAction(COUNT_DEFINITION, function()
			return 0
		end)
		registry:RegisterHandler({
			Name = "Alpha",
			Description = "First",
			Args = {},
			ResponseType = "alphaResult",
		}, function()
			return {}
		end)

		local expected: { StudioBridgeTypes.HandlerDefinition } = {
			{ Name = "Alpha", Description = "First", Args = {}, ResponseType = "alphaResult" },
			{
				Name = COUNT_DEFINITION.Name,
				Description = COUNT_DEFINITION.Description,
				Args = COUNT_DEFINITION.Args,
				ResponseType = "actionResult",
			},
		}
		expect(managedPlugin:GetHandlerDefinitions()).toEqual(expected)

		controller:Destroy()
	end)

	it("should drop a handler once its remover is called", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin = controller.newManagedPlugin()
		local registry = controller.maid:Add(StudioBridgeRegistry.new(managedPlugin:GetProxy()))

		local remove = registry:RegisterAction(COUNT_DEFINITION, function()
			return 0
		end)
		remove()

		expect(managedPlugin:GetHandlerDefinitions()).toEqual({})

		controller:Destroy()
	end)

	it("should refuse a name the plugin already registered", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin = controller.newManagedPlugin()
		local registry = controller.maid:Add(StudioBridgeRegistry.new(managedPlugin:GetProxy()))

		registry:RegisterAction(COUNT_DEFINITION, function()
			return 0
		end)

		expect(function()
			registry:RegisterAction(COUNT_DEFINITION, function()
				return 1
			end)
		end).toThrow("already registered by plugin-a")

		controller:Destroy()
	end)

	it("should scope names to the plugin", function()
		local controller = PluginHostTestUtils.setup()
		local first = controller.newManagedPlugin("plugin-a")
		local second = controller.newManagedPlugin("plugin-b")

		controller.maid:Add(StudioBridgeRegistry.new(first:GetProxy())):RegisterAction(COUNT_DEFINITION, function()
			return 0
		end)
		controller.maid:Add(StudioBridgeRegistry.new(second:GetProxy())):RegisterAction(COUNT_DEFINITION, function()
			return 1
		end)

		expect(#first:GetHandlerDefinitions()).toEqual(1)
		expect(#second:GetHandlerDefinitions()).toEqual(1)

		controller:Destroy()
	end)
end)

describe("ManagedPlugin.GetRegistration", function()
	it("should find a handler by the name the plugin registered it under", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin = controller.newManagedPlugin()
		local function handler()
			return {}
		end
		managedPlugin
			:GetProxy().__studioBridgeHost
			:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, handler)

		local registration = managedPlugin:GetRegistration("Ping")

		expect(registration and registration.handler).toBe(handler)
		expect(managedPlugin:GetRegistration("Pong")).toBeNil()

		controller:Destroy()
	end)
end)

describe("ManagedPlugin.IsInTree", function()
	it("should include the tree's roots and descendants, and nothing else", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin, tree = controller.newManagedPlugin()

		expect(managedPlugin:IsInTree(tree)).toEqual(true)
		expect(managedPlugin:IsInTree(tree:GetChildren()[1])).toEqual(true)
		expect(managedPlugin:IsInTree(controller.container)).toEqual(false)

		controller:Destroy()
	end)
end)

describe("ManagedPlugin.Destroy", function()
	it("should fire Unloading while what the plugin created and its tree still exist", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin, tree = controller.newManagedPlugin()
		local proxy = managedPlugin:GetProxy()
		local button = proxy:CreateToolbar("Tools"):CreateButton("Button", "Tip", "")

		local seen = nil
		proxy.Unloading:Connect(function()
			seen = {
				buttonParent = button.Parent,
				treeParent = tree.Parent,
			}
		end)
		tree.Parent = controller.container
		managedPlugin:Destroy()

		expect(seen).toEqual({
			buttonParent = controller.created,
			treeParent = controller.container,
		})

		controller:Destroy()
	end)

	it("should destroy what the plugin created, its handlers and its tree", function()
		local controller = PluginHostTestUtils.setup()
		local managedPlugin, tree = controller.newManagedPlugin()
		local proxy = managedPlugin:GetProxy()
		local button = proxy:CreateToolbar("Tools"):CreateButton("Button", "Tip", "")
		local widget = proxy:CreateDockWidgetPluginGui("Widget", nil)
		controller.maid:Add(StudioBridgeRegistry.new(proxy)):RegisterAction(COUNT_DEFINITION, function()
			return 0
		end)
		tree.Parent = controller.container

		managedPlugin:Destroy()

		expect(button.Parent).toBeNil()
		expect(widget.Parent).toBeNil()
		expect(tree.Parent).toBeNil()
		expect(managedPlugin:GetHandlerDefinitions()).toEqual({})

		controller:Destroy()
	end)
end)
