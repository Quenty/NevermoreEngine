--!strict
--[=[
	One plugin a [PluginHost] runs: its tree, the proxy `plugin` its scripts
	get, and the handlers they register through [StudioBridgeRegistry].

	Destroying it unloads the plugin: its `Unloading` fires, then what it created
	through its `plugin` is destroyed, its handlers are dropped, and its tree is
	destroyed, which stops its scripts.

	In a playtest the host planted itself into there is no `Plugin`. Its proxy
	then offers `Unloading` and the registry's host, and errors on the rest.

	@class ManagedPlugin
]=]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")

local Maid = require("Maid")
local ManagedPluginProxy = require("ManagedPluginProxy")
local Signal = require("Signal")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeTypes = require("StudioBridgeTypes")

local ManagedPlugin = {}
ManagedPlugin.ClassName = "ManagedPlugin"
ManagedPlugin.__index = ManagedPlugin

export type Registration = {
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler,
}

export type ManagedPlugin = typeof(setmetatable(
	{} :: {
		_pluginId: string,
		_hash: string,
		_roots: { Instance },
		_templates: { Instance },
		_createdMaid: any, -- Maid.Maid
		_unloading: any, -- Signal.Signal<>
		_registrations: { [string]: Registration },
		_proxy: any,
	},
	{} :: typeof({ __index = ManagedPlugin })
))

--[=[
	Constructs a managed plugin from its tree, which the caller parents where
	Studio runs its scripts.

	@param plugin Plugin? -- The real `Plugin` the proxy forwards to, if there is one
	@param pluginId string
	@param hash string -- The content hash of the build the tree came from
	@param roots { Instance }
	@return ManagedPlugin
]=]
function ManagedPlugin.new(plugin: Plugin?, pluginId: string, hash: string, roots: { Instance }): ManagedPlugin
	assert(type(pluginId) == "string", "Bad pluginId")
	assert(type(hash) == "string", "Bad hash")
	assert(type(roots) == "table", "Bad roots")

	local self: ManagedPlugin = setmetatable({} :: any, ManagedPlugin)

	self._pluginId = pluginId
	self._hash = hash
	self._roots = table.clone(roots)
	self._templates = {}
	for _, root in roots do
		table.insert(self._templates, root:Clone())
	end
	self._createdMaid = Maid.new()
	self._unloading = Signal.new()
	self._registrations = {}

	local host: StudioBridgeTypes.Host = {
		Version = StudioBridgeHostConstants.HOST_INTERFACE_VERSION,
		RegisterHandler = function(_host, definition, handler)
			return self:_registerHandler(definition, handler)
		end,
	}

	self._proxy = ManagedPluginProxy.new(plugin or ManagedPlugin._createMissingPlugin(), {
		scope = pluginId,
		loadId = HttpService:GenerateGUID(false),
		maid = self._createdMaid,
		unloading = self._unloading,
		host = host,
	})

	return self
end

--[=[
	@return string
]=]
function ManagedPlugin.GetPluginId(self: ManagedPlugin): string
	return self._pluginId
end

--[=[
	@return string
]=]
function ManagedPlugin.GetHash(self: ManagedPlugin): string
	return self._hash
end

--[=[
	The `plugin` this plugin's scripts get.

	@return table
]=]
function ManagedPlugin.GetProxy(self: ManagedPlugin): any
	return self._proxy
end

--[=[
	Copies of the plugin's tree as it was before any of it ran.

	@return { Instance }
]=]
function ManagedPlugin.CloneTemplates(self: ManagedPlugin): { Instance }
	local clones = {}
	for _, template in self._templates do
		table.insert(clones, template:Clone())
	end
	return clones
end

--[=[
	The handler this plugin registered as `name`, with its definition.

	@param name string
	@return Registration?
]=]
function ManagedPlugin.GetRegistration(self: ManagedPlugin, name: string): Registration?
	return self._registrations[name]
end

--[=[
	Whether `instance` is part of this plugin's tree.

	@param instance Instance
	@return boolean
]=]
function ManagedPlugin.IsInTree(self: ManagedPlugin, instance: Instance): boolean
	for _, root in self._roots do
		if instance == root or instance:IsDescendantOf(root) then
			return true
		end
	end
	return false
end

--[=[
	The definitions of the handlers this plugin registered, sorted by name.

	@return { HandlerDefinition }
]=]
function ManagedPlugin.GetHandlerDefinitions(self: ManagedPlugin): { StudioBridgeTypes.HandlerDefinition }
	local definitions: { StudioBridgeTypes.HandlerDefinition } = {}
	for _, registration in self._registrations do
		table.insert(definitions, registration.definition)
	end
	table.sort(definitions, function(a, b)
		return a.Name < b.Name
	end)
	return definitions
end

--[=[
	Unloads the plugin.
]=]
function ManagedPlugin.Destroy(self: ManagedPlugin)
	self._unloading:Fire()
	self._createdMaid:DoCleaning()
	table.clear(self._registrations)

	for _, root in self._roots do
		root:Destroy()
	end
	for _, template in self._templates do
		template:Destroy()
	end

	self._unloading:Destroy()
end

function ManagedPlugin._createMissingPlugin(): any
	return setmetatable({}, {
		__index = function(_, key: any)
			error(
				`plugin.{tostring(key)} isn't available in a playtest Studio doesn't load plugins into. Turn on "Load user plugins on playtest" to use it.`,
				2
			)
		end,
	})
end

function ManagedPlugin._registerHandler(
	self: ManagedPlugin,
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler
): () -> ()
	assert(type(definition) == "table" and type(definition.Name) == "string", "Bad definition")
	assert(type(handler) == "function", "Bad handler")

	local name = definition.Name
	if self._registrations[name] then
		error(`'{name}' is already registered by {self._pluginId}`, 2)
	end

	local registration: Registration = {
		definition = table.freeze({
			Name = definition.Name,
			Description = definition.Description,
			Args = definition.Args,
			ResponseType = definition.ResponseType,
		}),
		handler = handler,
	}
	self._registrations[name] = registration

	return function()
		if self._registrations[name] == registration then
			self._registrations[name] = nil
		end
	end
end

return ManagedPlugin
