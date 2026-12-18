--!strict
--[=[
	Reads the arguments a call carries: `payload.inputs`, a list of files as
	base64, and `payload.args`, a list of strings. The CLI sends both with
	`--input` and trailing arguments.

	@class ActionInputUtils
]=]

local EncodingService = game:GetService("EncodingService")

local ActionInputUtils = {}

--[=[
	The call's inputs as buffers, then its args, or `nil` and what is wrong
	with them, such as `input 2 is not valid base64`.

	@param payload { [string]: any }
	@return { any }? -- The arguments, in order
	@return string? -- What is wrong, when they can't be read
]=]
function ActionInputUtils.decodeCallArgs(payload: { [string]: any }): ({ any }?, string?)
	local inputs = payload.inputs or {}
	if type(inputs) ~= "table" then
		return nil, "inputs must be a list"
	end
	local args = payload.args or {}
	if type(args) ~= "table" then
		return nil, "args must be a list"
	end

	local callArgs = {}
	for index, encoded in inputs do
		local decodeOk, decoded = pcall(function()
			return EncodingService:Base64Decode(buffer.fromstring(encoded))
		end)
		if not decodeOk or type(encoded) ~= "string" then
			return nil, `input {index} is not valid base64`
		end
		table.insert(callArgs, decoded)
	end
	for index, arg in args do
		if type(arg) ~= "string" then
			return nil, `arg {index} is not a string`
		end
		table.insert(callArgs, arg)
	end

	return callArgs, nil
end

return ActionInputUtils
