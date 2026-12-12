--!strict
--[=[
	Registers actions studio-bridge can run, for as long as the registry lives.
	Destroying it removes everything it registered.

	```lua
	local registry = maid:Add(StudioBridgeRegistry.new(plugin))

	registry:RegisterAction({
		Name = "CountParts",
		Description = "Counts the parts in the workspace",
		Args = {},
	}, function(_context)
		local count = 0
		for _, descendant in workspace:GetDescendants() do
			if descendant:IsA("BasePart") then
				count += 1
			end
		end
		return count
	end)
	```

	:::note Installed plugins
	Given the `Plugin` of a plugin installed for real, rather than one
	studio-bridge runs, the registry registers nothing.
	:::

	@class StudioBridgeRegistry
]=]

local require = require(script.Parent.loader).load(script)

local ActionInputUtils = require("ActionInputUtils")
local ActionReply = require("ActionReply")
local ReturnValueUtils = require("ReturnValueUtils")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeTypes = require("StudioBridgeTypes")

-- The message every action's result is sent as, whatever its name
local ACTION_RESPONSE_TYPE = "actionResult"

local StudioBridgeRegistry = {}
StudioBridgeRegistry.ClassName = "StudioBridgeRegistry"
StudioBridgeRegistry.__index = StudioBridgeRegistry

export type StudioBridgeRegistry = typeof(setmetatable(
	{} :: {
		_host: StudioBridgeTypes.Host?,
		_removers: { [() -> ()]: true },
		_isDestroyed: boolean,
	},
	{} :: typeof({ __index = StudioBridgeRegistry })
))

--[=[
	Constructs a registry for the script's `plugin`.

	@param plugin Plugin | table -- The script's `plugin` global
	@return StudioBridgeRegistry
]=]
function StudioBridgeRegistry.new(plugin: any): StudioBridgeRegistry
	local self: StudioBridgeRegistry = setmetatable({} :: any, StudioBridgeRegistry)

	self._host = StudioBridgeRegistry._findHost(plugin)
	self._removers = {}
	self._isDestroyed = false

	return self
end

--[=[
	Registers an action, which `studio-bridge action run` calls. A call passes
	its inputs as buffers, then its args as strings, to `execute` after the
	context, and what `execute` returns is the call's result, serialized by
	[ReturnValueUtils] and sent as an `actionResult` message.

	@param definition ActionDefinition
	@param execute (context: ActionContext, ...any) -> ...any
	@return () -> () -- Removes this action
]=]
function StudioBridgeRegistry.RegisterAction(
	self: StudioBridgeRegistry,
	definition: StudioBridgeTypes.ActionDefinition,
	execute: StudioBridgeTypes.Execute
): () -> ()
	assert(type(execute) == "function", "Bad execute")

	return self:RegisterHandler({
		Name = definition.Name,
		Description = definition.Description,
		Args = definition.Args,
		ResponseType = ACTION_RESPONSE_TYPE,
	}, function(payload, context)
		return self:_runAction(definition.Name, execute, payload, context)
	end)
end

--[=[
	Registers a handler, which receives the request's payload as it was sent and
	answers with a payload of its own. Most actions want [RegisterAction] instead.

	@param definition HandlerDefinition
	@param handler (payload: { [string]: any }, context: ActionContext) -> { [string]: any }?
	@return () -> () -- Removes this handler
]=]
function StudioBridgeRegistry.RegisterHandler(
	self: StudioBridgeRegistry,
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler
): () -> ()
	assert(not self._isDestroyed, "StudioBridgeRegistry is destroyed")
	assert(type(definition) == "table", "Bad definition")
	assert(type(definition.Name) == "string", "Bad definition.Name")
	assert(type(definition.Description) == "string", "Bad definition.Description")
	assert(type(definition.Args) == "table", "Bad definition.Args")
	assert(definition.ResponseType == nil or type(definition.ResponseType) == "string", "Bad definition.ResponseType")
	assert(type(handler) == "function", "Bad handler")

	local host = self._host
	if not host then
		return function() end
	end

	local removeFromHost = host:RegisterHandler(definition, handler)
	assert(type(removeFromHost) == "function", "Host did not return a remover")

	local isRemoved = false
	local function remove()
		if isRemoved then
			return
		end
		isRemoved = true
		self._removers[remove] = nil
		removeFromHost()
	end

	self._removers[remove] = true
	return remove
end

--[=[
	Removes everything this registry registered.
]=]
function StudioBridgeRegistry.Destroy(self: StudioBridgeRegistry)
	self._isDestroyed = true

	for remove in table.clone(self._removers) do
		remove()
	end
end

function StudioBridgeRegistry._findHost(plugin: any): StudioBridgeTypes.Host?
	if typeof(plugin) == "Instance" then
		return nil
	end
	assert(type(plugin) == "table", "Bad plugin")

	local host = rawget(plugin, StudioBridgeHostConstants.PROXY_HOST_KEY)
	if type(host) ~= "table" or type(host.Version) ~= "number" then
		error(
			"StudioBridgeRegistry needs the `plugin` of a script studio-bridge runs, or an installed plugin's Plugin",
			2
		)
	end

	local supported = StudioBridgeHostConstants.HOST_INTERFACE_VERSION
	if host.Version > supported then
		error(
			`This plugin's @quenty/studio-bridge-utils supports host version {supported}, but studio-bridge runs version {host.Version}. Update @quenty/studio-bridge-utils in this plugin.`,
			2
		)
	elseif host.Version < supported then
		error(
			`This plugin's @quenty/studio-bridge-utils needs host version {supported}, but studio-bridge runs version {host.Version}. Update studio-bridge, then run 'studio-bridge plugin install'.`,
			2
		)
	end

	return host
end

function StudioBridgeRegistry._runAction(
	_self: StudioBridgeRegistry,
	name: string,
	execute: StudioBridgeTypes.Execute,
	payload: { [string]: any },
	context: StudioBridgeTypes.ActionContext
): { [string]: any }
	local callArgs, err = ActionInputUtils.decodeCallArgs(payload)
	if not callArgs then
		return ActionReply.failure("INVALID_PAYLOAD", `{name} was called with bad arguments: {err}`)
	end

	return {
		returnValues = ReturnValueUtils.serialize(table.pack(execute(context, table.unpack(callArgs)))),
	}
end

return StudioBridgeRegistry
