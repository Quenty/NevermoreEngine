--!strict
--[=[
	Runs managed plugins: Rojo projects studio-bridge builds and sends, run the
	way Studio runs an installed plugin, for as long as this plugin stays
	loaded. It is the only way studio-bridge installs code into Studio.

	Each plugin's tree is parented to the container, the studio-bridge plugin's
	`Plugin`, where Studio starts its `RunContext` `Plugin` Scripts. Their first
	line asks [ManagedPluginProxyProvider], which the host also parents there,
	for the [ManagedPluginProxy] that stands in for `plugin`.

	@class PluginHost
]=]

local require = require(script.Parent.loader).load(script)

local ManagedPlugin = require("ManagedPlugin")

local PluginHost = {}
PluginHost.ClassName = "PluginHost"
PluginHost.__index = PluginHost

export type PluginHost = typeof(setmetatable(
	{} :: {
		_plugin: Plugin,
		_container: Instance,
		_proxyProvider: any,
		_plugins: { [string]: ManagedPlugin.ManagedPlugin },
	},
	{} :: typeof({ __index = PluginHost })
))

--[=[
	Constructs a host.

	@param plugin Plugin -- The real `Plugin` that proxies forward to
	@param container Instance -- Where plugin trees are parented, the `Plugin` itself
	@param proxyProviderModule ModuleScript -- The [ManagedPluginProxyProvider] module
	@return PluginHost
]=]
function PluginHost.new(plugin: Plugin, container: Instance, proxyProviderModule: ModuleScript): PluginHost
	assert(typeof(container) == "Instance", "Bad container")
	assert(
		typeof(proxyProviderModule) == "Instance" and proxyProviderModule:IsA("ModuleScript"),
		"Bad proxyProviderModule"
	)

	local self: PluginHost = setmetatable({} :: any, PluginHost)

	self._plugin = plugin
	self._container = container
	self._plugins = {}

	proxyProviderModule.Parent = container
	self._proxyProvider = (require :: any)(proxyProviderModule)
	self._proxyProvider.SetGetProxy(function(guestScript: Instance)
		return self:GetProxy(guestScript)
	end)

	return self
end

--[=[
	The hash `pluginId` is installed with, or `nil` when it isn't installed.

	@param pluginId string
	@return string?
]=]
function PluginHost.GetHash(self: PluginHost, pluginId: string): string?
	local managedPlugin = self._plugins[pluginId]
	return if managedPlugin then managedPlugin:GetHash() else nil
end

--[=[
	Installs a plugin from its deserialized tree, unloading whatever was
	installed as `pluginId` first. Parenting the tree starts its scripts.

	@param pluginId string
	@param hash string
	@param roots { Instance }
]=]
function PluginHost.Install(self: PluginHost, pluginId: string, hash: string, roots: { Instance })
	assert(type(pluginId) == "string", "Bad pluginId")
	assert(type(hash) == "string", "Bad hash")
	assert(type(roots) == "table", "Bad roots")

	self:Uninstall(pluginId)

	self._plugins[pluginId] = ManagedPlugin.new(self._plugin, pluginId, hash, roots)
	for _, root in roots do
		root.Parent = self._container
	end
end

--[=[
	Unloads `pluginId`.

	@param pluginId string
	@return boolean -- Whether it was installed
]=]
function PluginHost.Uninstall(self: PluginHost, pluginId: string): boolean
	local managedPlugin = self._plugins[pluginId]
	if not managedPlugin then
		return false
	end

	self._plugins[pluginId] = nil
	managedPlugin:Destroy()
	return true
end

--[=[
	Every installed plugin, sorted by id.

	@return { ManagedPlugin }
]=]
function PluginHost.GetPlugins(self: PluginHost): { ManagedPlugin.ManagedPlugin }
	local plugins: { ManagedPlugin.ManagedPlugin } = {}
	for _, managedPlugin in self._plugins do
		table.insert(plugins, managedPlugin)
	end
	table.sort(plugins, function(a, b)
		return a:GetPluginId() < b:GetPluginId()
	end)
	return plugins
end

--[=[
	The proxy `plugin` for a script in an installed plugin's tree.

	@param guestScript Instance
	@return table
]=]
function PluginHost.GetProxy(self: PluginHost, guestScript: Instance): any
	for _, managedPlugin in self._plugins do
		if managedPlugin:IsInTree(guestScript) then
			return managedPlugin:GetProxy()
		end
	end

	error(`{guestScript:GetFullName()} isn't part of a plugin studio-bridge runs`, 2)
end

--[=[
	Unloads every plugin.
]=]
function PluginHost.Destroy(self: PluginHost)
	for pluginId in table.clone(self._plugins) do
		self:Uninstall(pluginId)
	end

	self._proxyProvider.SetGetProxy(nil)
end

return PluginHost
