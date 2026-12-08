--!strict
--[=[
	The messages the bridge manages a [PluginHost] with. Like [BuiltInActions],
	they ship with the plugin rather than being pushed.

	- `installPlugin` installs a managed plugin from a base64 `.rbxm`, skipping
	  it when the same hash is already installed.
	- `uninstallPlugin` unloads one.
	- `listPlugins` reports each installed plugin's hash and the definitions of
	  the handlers it registered.

	@class PluginHostMessages
]=]

local require = require(script.Parent.loader).load(script)

local EncodingService = game:GetService("EncodingService")
local SerializationService = game:GetService("SerializationService")

local ActionRouter = require("ActionRouter")
local PluginHost = require("PluginHost")

local PluginHostMessages = {}

--[=[
	Registers the three messages on `router`.

	@param router ActionRouter
	@param pluginHost PluginHost
]=]
function PluginHostMessages.register(router: ActionRouter.ActionRouter, pluginHost: PluginHost.PluginHost)
	router:register("installPlugin", function(payload)
		return PluginHostMessages._installPlugin(pluginHost, payload)
	end)
	router:register("uninstallPlugin", function(payload)
		return PluginHostMessages._uninstallPlugin(pluginHost, payload)
	end)
	router:register("listPlugins", function()
		return PluginHostMessages._listPlugins(pluginHost)
	end)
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

function PluginHostMessages._listPlugins(pluginHost: PluginHost.PluginHost): { [string]: any }
	local plugins = {}
	for _, managedPlugin in pluginHost:GetPlugins() do
		table.insert(plugins, {
			pluginId = managedPlugin:GetPluginId(),
			hash = managedPlugin:GetHash(),
			definitions = managedPlugin:GetHandlerDefinitions(),
		})
	end

	return { plugins = plugins }
end

return PluginHostMessages
