--!strict
--[=[
	Shared setup for the [PluginHost] specs: a stand-in for the real `Plugin`
	that records what is created through it, and factories for hosts, managed
	plugins and plugin trees.

	A host's container stands in for Studio too: a `RunContext` `Plugin` Script
	the host writes and parents into it starts, with `plugin` set to the real
	plugin, the way Studio starts one under a `Plugin`.

	@class PluginHostTestUtils
]=]

local require = require(script.Parent.loader).load(script)

local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ManagedPlugin = require("ManagedPlugin")
local PluginHost = require("PluginHost")

local PluginHostTestUtils = {}

export type FakePlugin = {
	Name: string,
	CreateToolbar: (self: FakePlugin, name: string) -> FakeToolbar,
	CreateDockWidgetPluginGui: (self: FakePlugin, id: string, info: any) -> Instance,
	CreatePluginAction: (self: FakePlugin, id: string, ...any) -> Instance,
	CreatePluginMenu: (self: FakePlugin, id: string, ...any) -> Instance,
	GetSetting: (self: FakePlugin, key: string) -> any,
	SetSetting: (self: FakePlugin, key: string, value: any) -> (),
	Activate: (self: FakePlugin, exclusiveMouse: boolean) -> (),
	Deactivate: (self: FakePlugin) -> (),
	IsActivated: (self: FakePlugin) -> boolean,
}

export type FakeToolbar = {
	Name: string,
	CreateButton: (self: FakeToolbar, id: string, tooltip: string, icon: string, text: string?) -> Instance,
}

export type PluginHostTestController = {
	maid: Maid.Maid,
	plugin: FakePlugin,
	settings: { [string]: any },
	created: Folder,
	container: Folder,
	newTree: (name: string?) -> (Folder, ModuleScript),
	newHost: () -> (PluginHost.PluginHost, ModuleScript),
	newManagedPlugin: (pluginId: string?, hash: string?) -> (ManagedPlugin.ManagedPlugin, Folder),
	Destroy: (self: PluginHostTestController) -> (),
}

--[=[
	Builds a controller over a fresh stand-in plugin. Everything it builds is
	cleaned up on `Destroy`.

	@return PluginHostTestController
]=]
function PluginHostTestUtils.setup(): PluginHostTestController
	local maid = Maid.new()
	local settings: { [string]: any } = {}
	local created = maid:Add(Instance.new("Folder"))
	created.Name = "Created"
	local container = maid:Add(Instance.new("Folder"))
	container.Name = "PluginContainer"
	local isActivated = false

	local function create(name: string): Instance
		local instance = Instance.new("Folder")
		instance.Name = name
		instance.Parent = created
		return instance
	end

	local plugin: FakePlugin = {
		Name = "FakePlugin",
		CreateToolbar = function(_self, name)
			local toolbar: FakeToolbar = {
				Name = name,
				CreateButton = function(_toolbar, id)
					return create(id)
				end,
			}
			return toolbar
		end,
		CreateDockWidgetPluginGui = function(_self, id)
			return create(id)
		end,
		CreatePluginAction = function(_self, id)
			return create(id)
		end,
		CreatePluginMenu = function(_self, id)
			return create(id)
		end,
		GetSetting = function(_self, key)
			return settings[key]
		end,
		SetSetting = function(_self, key, value)
			settings[key] = value
		end,
		Activate = function()
			isActivated = true
		end,
		Deactivate = function()
			isActivated = false
		end,
		IsActivated = function()
			return isActivated
		end,
	}

	local function newTree(name: string?): (Folder, ModuleScript)
		local tree = maid:Add(Instance.new("Folder"))
		tree.Name = name or "Tree"

		local main = Instance.new("ModuleScript")
		main.Name = "Main"
		main.Parent = tree

		return tree, main
	end

	local controller: PluginHostTestController = {
		maid = maid,
		plugin = plugin,
		settings = settings,
		created = created,
		container = container,
		newTree = newTree,
		newHost = function()
			local template = (script.Parent.Parent :: Instance):FindFirstChild("ManagedPluginProxyProvider")
			assert(template and template:IsA("ModuleScript"), "No ManagedPluginProxyProvider")
			local proxyProviderModule = maid:Add(template:Clone())
			local host = maid:Add(PluginHost.new(plugin :: any, container, proxyProviderModule))
			maid:GiveTask(container.DescendantAdded:Connect(function(descendant)
				if descendant:IsA("Script") and descendant.RunContext == Enum.RunContext.Plugin then
					task.defer(PluginHostTestUtils._startScript, descendant, proxyProviderModule)
				end
			end))
			return host, proxyProviderModule
		end,
		newManagedPlugin = function(pluginId: string?, hash: string?)
			local tree = newTree()
			local managedPlugin =
				maid:Add(ManagedPlugin.new(plugin :: any, pluginId or "plugin-a", hash or "hash-1", { tree }))
			return managedPlugin, tree
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

function PluginHostTestUtils._startScript(pluginScript: Script, proxyProviderModule: ModuleScript)
	if not pluginScript.Parent then
		return
	end

	local fn = assert((loadstring :: any)(pluginScript.Source, `={pluginScript.Name}`))
	setfenv(
		fn,
		setmetatable({
			plugin = { ManagedPluginProxyProvider = proxyProviderModule },
			script = pluginScript,
		}, { __index = getfenv() }) :: any
	)
	fn()
end

return PluginHostTestUtils
