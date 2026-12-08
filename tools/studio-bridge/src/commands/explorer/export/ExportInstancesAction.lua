--!strict
--[=[
	Action that serializes the instances at the given paths into one binary
	model (.rbxm) with SerializationService and answers with it as base64.

	Request: `{ type: "exportInstances", payload: { paths: { string } } }`
	Response: `{ type: "exportInstancesResult", payload: { data, instances } }`, `instances` being InstanceRefs

	@class ExportInstancesAction
]=]

local require = require(script.Parent.loader).load(script)

local InstanceRef = require("InstanceRef")
local StudioBridgeRegistry = require("StudioBridgeRegistry")

local ExportInstancesAction = {}

--[=[
	Registers the `exportInstances` handler.
]=]
function ExportInstancesAction.register(registry: StudioBridgeRegistry.StudioBridgeRegistry)
	registry:RegisterHandler({
		Name = "exportInstances",
		Description = "Serializes instances into one binary model (.rbxm)",
		Args = {},
		ResponseType = "exportInstancesResult",
	}, function(payload)
		return ExportInstancesAction._export(payload)
	end)
end

function ExportInstancesAction._export(payload: { [string]: any }): { [string]: any }
	local paths = payload.paths
	if type(paths) ~= "table" or #paths == 0 then
		return {
			success = false,
			code = "INVALID_PAYLOAD",
			message = "exportInstances needs at least one path",
		}
	end

	local instances = {}
	for _, path in paths do
		local instance = ExportInstancesAction._resolveInstance(path)
		if not instance then
			return {
				success = false,
				code = "INSTANCE_NOT_FOUND",
				message = `Instance not found at path: {path}`,
			}
		end
		table.insert(instances, instance)
	end

	local serializeOk, serialized = pcall(function()
		return game:GetService("SerializationService"):SerializeInstancesAsync(instances)
	end)
	if not serializeOk then
		return {
			success = false,
			code = "SERIALIZE_FAILED",
			message = `Failed to serialize instances: {serialized}`,
		}
	end

	local encodeOk, encoded = pcall(function()
		return buffer.tostring(game:GetService("EncodingService"):Base64Encode(serialized))
	end)
	if not encodeOk then
		return {
			success = false,
			code = "ENCODE_FAILED",
			message = `Failed to base64 encode data: {encoded}`,
		}
	end

	return {
		data = encoded,
		instances = InstanceRef.fromList(instances),
	}
end

--[[
	Walks `path` down from game, falling back to GetService for top-level names
	that are not children by that name. A leading "game" is optional.
]]
function ExportInstancesAction._resolveInstance(path: string): Instance?
	local parts = string.split(path, ".")
	local startIndex = if parts[1] == "game" then 2 else 1

	local current: Instance = game
	for index = startIndex, #parts do
		local part = parts[index]

		local ok, child = pcall(current.FindFirstChild, current, part)
		if ok and child then
			current = child
			continue
		end

		if current ~= game then
			return nil
		end

		local serviceOk, service = pcall(game.GetService, game, part)
		if not (serviceOk and service) then
			return nil
		end
		current = service
	end

	return current
end

return ExportInstancesAction
