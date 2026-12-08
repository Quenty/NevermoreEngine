--!strict
--[=[
	Turns what Luau code returned into JSON studio-bridge can carry, as the
	`SerializedReturnValue` shapes the CLI reads (`web-socket-protocol.ts`).
	Tables keep their structure, Roblox values become typed records, and
	anything else is marked unsupported with its `tostring`.

	@class ReturnValueUtils
]=]

local MAX_DEPTH = 64

local ReturnValueUtils = {}

--[=[
	Serializes every value in `values`, in order. A nil becomes `{ type = "Nil" }`:
	a JSON array can't hold a hole, and dropping it would shift every later
	value into the wrong position.

	@param values { n: number, [number]: any } -- As `table.pack` makes it
	@return { any }
]=]
function ReturnValueUtils.serialize(values: { n: number, [number]: any }): { any }
	local serialized = {}
	for index = 1, values.n do
		local value = ReturnValueUtils._serializeValue(values[index], 1, {})
		if value == nil then
			value = { type = "Nil" }
		end
		serialized[index] = value
	end
	return serialized
end

function ReturnValueUtils._serializeValue(value: any, depth: number, seen: { [any]: boolean }): any
	local valueType = typeof(value)

	if valueType == "nil" or valueType == "string" or valueType == "boolean" then
		return value
	elseif valueType == "number" then
		-- inf and nan have no JSON spelling, and encoding one produces a
		-- document the server cannot decode, losing the entire message
		if value ~= value or value == math.huge or value == -math.huge then
			return ReturnValueUtils._unsupported("number", tostring(value))
		end
		return value
	elseif valueType == "table" then
		if depth > MAX_DEPTH then
			return ReturnValueUtils._unsupported("table", "<max depth exceeded>")
		end
		if seen[value] then
			return ReturnValueUtils._unsupported("table", "<cycle>")
		end

		seen[value] = true
		local serialized = ReturnValueUtils._serializeTable(value, depth, seen)
		seen[value] = nil
		return serialized
	elseif valueType == "Vector3" then
		return { type = "Vector3", value = { value.X, value.Y, value.Z } }
	elseif valueType == "Vector2" then
		return { type = "Vector2", value = { value.X, value.Y } }
	elseif valueType == "CFrame" then
		return { type = "CFrame", value = { value:GetComponents() } }
	elseif valueType == "Color3" then
		return { type = "Color3", value = { value.R, value.G, value.B } }
	elseif valueType == "UDim2" then
		return { type = "UDim2", value = { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset } }
	elseif valueType == "UDim" then
		return { type = "UDim", value = { value.Scale, value.Offset } }
	elseif valueType == "BrickColor" then
		return { type = "BrickColor", name = value.Name, value = value.Number }
	elseif valueType == "EnumItem" then
		return { type = "EnumItem", enum = tostring(value.EnumType), name = value.Name, value = value.Value }
	elseif valueType == "Instance" then
		return { type = "Instance", className = value.ClassName, path = value:GetFullName() }
	else
		return ReturnValueUtils._unsupported(valueType, tostring(value))
	end
end

--[[
	An array-like table becomes a JSON array, anything else a JSON object with
	string keys. Mixed tables take the object branch on purpose: JSONEncode
	rejects them, and a rejected encode drops the whole reply.
]]
function ReturnValueUtils._serializeTable(value: { [any]: any }, depth: number, seen: { [any]: boolean }): any
	local count = 0
	for _ in value do
		count += 1
	end

	if count == #value then
		local array = {}
		for index = 1, count do
			array[index] = ReturnValueUtils._serializeValue(value[index], depth + 1, seen)
		end
		return array
	end

	local map: { [string]: any } = {}
	for key, item in value do
		map[if type(key) == "string" then key else tostring(key)] =
			ReturnValueUtils._serializeValue(item, depth + 1, seen)
	end
	return map
end

function ReturnValueUtils._unsupported(typeName: string, text: string): { [string]: any }
	return { type = "Unsupported", typeName = typeName, toString = text }
end

return ReturnValueUtils
