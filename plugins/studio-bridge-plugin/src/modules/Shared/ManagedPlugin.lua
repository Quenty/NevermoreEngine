--!strict
--[=[
	One plugin a [PluginHost] runs: the [ManagedPluginCode] installed into it,
	and the handlers that code registers through [StudioBridgeRegistry].

	Its own tree is one piece of code. Each `console exec --plugin` run is
	another, parented to the plugin's root,
	each with its own proxy `plugin` and `Unloading`. Handler names belong to
	the plugin, so a name is taken whichever piece registered it.

	Destroying it unloads the plugin: every piece is removed, the added ones
	first, then its own tree.

	In a playtest the host planted itself into there is no `Plugin`. Its proxy
	then offers `Unloading` and the registry's host, and errors on the rest.

	@class ManagedPlugin
]=]

local require = require(script.Parent.loader).load(script)

local ManagedPluginCode = require("ManagedPluginCode")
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
		_plugin: Plugin?,
		_pluginId: string,
		_hash: string,
		_templates: { Instance },
		_main: ManagedPluginCode.ManagedPluginCode,
		_root: Instance?,
		_runs: { [ManagedPluginCode.ManagedPluginCode]: true },
		_registrations: { [string]: Registration },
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

	self._plugin = plugin
	self._pluginId = pluginId
	self._hash = hash
	self._templates = {}
	for _, root in roots do
		table.insert(self._templates, root:Clone())
	end
	self._root = roots[1]
	self._runs = {}
	self._registrations = {}
	self._main = ManagedPluginCode.new(plugin, roots, self:_codeOptions())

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
	The `plugin` the plugin's own scripts get.

	@return table
]=]
function ManagedPlugin.GetProxy(self: ManagedPlugin): any
	return self._main:GetProxy()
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
	The piece of code `instance` is part of, if it's part of this plugin.

	@param instance Instance
	@return ManagedPluginCode?
]=]
function ManagedPlugin.FindCode(self: ManagedPlugin, instance: Instance): ManagedPluginCode.ManagedPluginCode?
	-- Added code sits inside the plugin's own tree, so it's checked first
	for code in self._runs do
		if code:IsInTree(instance) then
			return code
		end
	end
	return if self._main:IsInTree(instance) then self._main else nil
end

--[=[
	Whether `instance` is part of this plugin.

	@param instance Instance
	@return boolean
]=]
function ManagedPlugin.IsInTree(self: ManagedPlugin, instance: Instance): boolean
	return self:FindCode(instance) ~= nil
end

--[=[
	Adds code for one run, as a Script named `name`, and returns its body
	without running it. Calling the remover removes the code, firing its
	`Unloading`.

	@param name string
	@param source string
	@param timeoutSeconds number -- How long the Script may take to hand over its body
	@return (...any) -> ...any -- The body
	@return () -> () -- Removes the code
]=]
function ManagedPlugin.LoadScriptAsync(
	self: ManagedPlugin,
	name: string,
	source: string,
	timeoutSeconds: number
): ((...any) -> ...any, () -> ())
	local root = self:_getRoot()
	local code = ManagedPluginCode.fromSource(self._plugin, name, source, false, self:_codeOptions())
	self._runs[code] = true

	local function remove()
		self._runs[code] = nil
		code:Destroy()
	end

	code:GetScript().Parent = root
	local body, err = code:WaitForBodyAsync(timeoutSeconds)
	if not body then
		remove()
		error(err or "The script handed over no body", 0)
	end

	return body, remove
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
	for code in table.clone(self._runs) do
		self._runs[code] = nil
		code:Destroy()
	end
	self._main:Destroy()
	table.clear(self._registrations)

	for _, template in self._templates do
		template:Destroy()
	end
end

function ManagedPlugin._getRoot(self: ManagedPlugin): Instance
	local root = self._root
	if not (root and root.Parent) then
		error(`{self._pluginId} has no tree to add code to`, 0)
	end
	return root
end

function ManagedPlugin._codeOptions(self: ManagedPlugin): ManagedPluginCode.Options
	return {
		pluginId = self._pluginId,
		registerHandler = function(definition, handler)
			return self:_registerHandler(definition, handler)
		end,
	}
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
		error(`'{name}' is already registered by {self._pluginId}`, 3)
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
