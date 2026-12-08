--!strict
--[=[
	The messages the bridge manages a [PluginHost] with, and the one it reaches
	the managed plugins' handlers through.

	- `installPlugin` installs a managed plugin from a base64 `.rbxm`, skipping
	  it when the same hash is already installed. Edit only, since a playtest
	  can't deserialize one.
	- `uninstallPlugin` unloads one.
	- `installScript` adds a file to an installed plugin that stays until it's
	  replaced or the plugin unloads, skipping it when the same hash is already
	  added, and `removeScript` removes one. Edit only.
	- `listPlugins` reports each installed plugin's hash, the definitions of
	  the handlers it registered, and the files added to it. `verbose` sets
	  whether the plugin logs its own progress.
	- `invokeAction` runs the handler `name` that the plugin `pluginId`
	  registered, with `payload`. Each plugin's names are its own, so one
	  plugin can't answer for another. The reply is the handler's, typed by
	  its definition's `ResponseType`. Only studio-bridge's own actions get
	  `LoadScript` in their context, to run code in another plugin.

	@class PluginHostMessages
]=]

local require = require(script.Parent.loader).load(script)

local EncodingService = game:GetService("EncodingService")
local RunService = game:GetService("RunService")
local SerializationService = game:GetService("SerializationService")

local ActionReply = require("ActionReply")
local ActionRouter = require("ActionRouter")
local PluginHost = require("PluginHost")
local StudioBridgeLogUtils = require("StudioBridgeLogUtils")
local StudioBridgeTypes = require("StudioBridgeTypes")

local PluginHostMessages = {}

export type Options = {
	sendMessage: ActionRouter.SendMessage,
	getLogs: (direction: StudioBridgeTypes.LogDirection?, count: number?) -> StudioBridgeTypes.LogSnapshot,
}

--[=[
	Registers the messages on `router`.

	@param router ActionRouter
	@param pluginHost PluginHost
	@param options Options
]=]
function PluginHostMessages.register(
	router: ActionRouter.ActionRouter,
	pluginHost: PluginHost.PluginHost,
	options: Options
)
	router:register("installPlugin", function(payload)
		return PluginHostMessages._installPlugin(pluginHost, payload)
	end)
	router:register("uninstallPlugin", function(payload)
		return PluginHostMessages._uninstallPlugin(pluginHost, payload)
	end)
	router:register("installScript", function(payload)
		return PluginHostMessages._installScript(pluginHost, payload)
	end)
	router:register("removeScript", function(payload)
		return PluginHostMessages._removeScript(pluginHost, payload)
	end)
	router:register("listPlugins", function(payload)
		return PluginHostMessages._listPlugins(pluginHost, payload)
	end)
	router:register("invokeAction", function(payload, requestId, sessionId)
		local context: StudioBridgeTypes.ActionContext = {
			SessionId = sessionId,
			RequestId = if requestId ~= "" then requestId else nil,
			SendMessage = options.sendMessage,
			Compile = function(source, chunkName)
				return router:Compile(source, chunkName)
			end,
			GetLogs = options.getLogs,
			LoadScript = if type(payload.pluginId) == "string" and PluginHost.IsActionsPlugin(payload.pluginId)
				then function(pluginId, source, parentPath)
					if RunService:IsRunning() then
						error(PluginHost.EDIT_ONLY_MESSAGE, 0)
					end
					return pluginHost:LoadScriptAsync(pluginId, source, parentPath)
				end
				else nil,
		}
		return PluginHostMessages._invokeAction(pluginHost, payload, context)
	end)
end

function PluginHostMessages._invokeAction(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any },
	context: StudioBridgeTypes.ActionContext
): { [string]: any }?
	local pluginId = payload.pluginId
	local name = payload.name
	local actionPayload = if payload.payload == nil then {} else payload.payload
	if type(pluginId) ~= "string" or type(name) ~= "string" or type(actionPayload) ~= "table" then
		return ActionReply.failure(
			"INVALID_PAYLOAD",
			"invokeAction needs pluginId and name strings and a payload table"
		)
	end

	local managedPlugin = pluginHost:GetPlugin(pluginId)
	if not managedPlugin then
		return ActionReply.failure("UNKNOWN_PLUGIN", `{pluginId} isn't running in this session`)
	end

	local registration = managedPlugin:GetRegistration(name)
	if not registration then
		return ActionReply.failure("UNKNOWN_REQUEST", `{pluginId} has no handler named {name}`)
	end

	local reply = ActionReply.answer(registration.definition, registration.handler, actionPayload, context)
	if reply then
		context.SendMessage(reply)
	end

	-- Replied through SendMessage, typed by the handler's definition
	return nil
end

function PluginHostMessages._installPlugin(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any }
): { [string]: any }
	local pluginId = payload.pluginId
	local hash = payload.hash
	local data = payload.data
	if type(pluginId) ~= "string" or type(hash) ~= "string" or type(data) ~= "string" then
		return {
			success = false,
			code = "INVALID_PAYLOAD",
			message = "installPlugin needs pluginId, hash and data strings",
		}
	end

	if pluginHost:GetHash(pluginId) == hash then
		return { pluginId = pluginId, hash = hash, skipped = true }
	end

	if RunService:IsRunning() then
		return ActionReply.failure(
			"CAPABILITY_NOT_SUPPORTED",
			`Plugins install in Edit only, so {pluginId} can't be installed into this playtest. Stop the playtest, then run the command again.`
		)
	end

	local decodeOk, decoded = pcall(function()
		return EncodingService:Base64Decode(buffer.fromstring(data))
	end)
	if not decodeOk then
		return {
			success = false,
			code = "DECODE_FAILED",
			message = `Couldn't decode {pluginId}'s model: {decoded}`,
		}
	end

	local deserializeOk, roots = pcall(function()
		return SerializationService:DeserializeInstancesAsync(decoded)
	end)
	if not deserializeOk then
		return {
			success = false,
			code = "DESERIALIZE_FAILED",
			message = `Couldn't load {pluginId}'s model: {roots}`,
		}
	end

	pluginHost:Install(pluginId, hash, roots)

	return { pluginId = pluginId, hash = hash, skipped = false }
end

function PluginHostMessages._uninstallPlugin(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any }
): { [string]: any }
	local pluginId = payload.pluginId
	if type(pluginId) ~= "string" then
		return {
			success = false,
			code = "INVALID_PAYLOAD",
			message = "uninstallPlugin needs a pluginId string",
		}
	end

	return {
		pluginId = pluginId,
		uninstalled = pluginHost:Uninstall(pluginId),
	}
end

function PluginHostMessages._installScript(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any }
): { [string]: any }
	local pluginId = payload.pluginId
	local name = payload.name
	local hash = payload.hash
	local source = payload.source
	if type(pluginId) ~= "string" or type(name) ~= "string" or type(hash) ~= "string" or type(source) ~= "string" then
		return ActionReply.failure("INVALID_PAYLOAD", "installScript needs pluginId, name, hash and source strings")
	end
	local parentPath = payload.parentPath
	if parentPath ~= nil and type(parentPath) ~= "table" then
		return ActionReply.failure("INVALID_PAYLOAD", "installScript's parentPath must be a list of names")
	end
	if RunService:IsRunning() then
		return ActionReply.failure("CAPABILITY_NOT_SUPPORTED", PluginHost.EDIT_ONLY_MESSAGE)
	end

	local ok, skippedOrErr = pcall(pluginHost.InstallScriptAsync, pluginHost, pluginId, name, hash, source, parentPath)
	if not ok then
		return ActionReply.failure("SCRIPT_LOAD_ERROR", `{name} couldn't be added to {pluginId}: {skippedOrErr}`)
	end

	return { pluginId = pluginId, name = name, hash = hash, skipped = skippedOrErr }
end

function PluginHostMessages._removeScript(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any }
): { [string]: any }
	local pluginId = payload.pluginId
	local name = payload.name
	if type(pluginId) ~= "string" or type(name) ~= "string" then
		return ActionReply.failure("INVALID_PAYLOAD", "removeScript needs pluginId and name strings")
	end

	return { pluginId = pluginId, name = name, removed = pluginHost:RemoveScript(pluginId, name) }
end

function PluginHostMessages._listPlugins(
	pluginHost: PluginHost.PluginHost,
	payload: { [string]: any }
): { [string]: any }
	if type(payload.verbose) == "boolean" then
		StudioBridgeLogUtils.setVerbose(payload.verbose)
	end

	local plugins = {}
	for _, managedPlugin in pluginHost:GetPlugins() do
		local scripts = {}
		for _, installed in managedPlugin:GetScripts() do
			table.insert(scripts, { name = installed.name, hash = installed.hash })
		end

		table.insert(plugins, {
			pluginId = managedPlugin:GetPluginId(),
			hash = managedPlugin:GetHash(),
			definitions = managedPlugin:GetHandlerDefinitions(),
			scripts = scripts,
		})
	end

	return { plugins = plugins }
end

return PluginHostMessages
