--!strict
--[=[
	Builds what an action answers with. A handler returns a result table, or
	[ActionReply.failure] for an expected failure, which studio-bridge shows its
	user as `message`. Put what the action was doing inside the message, since
	only `code`, `message` and `details` reach the user.

	@class ActionReply
]=]

local require = require(script.Parent.loader).load(script)

local StudioBridgeTypes = require("StudioBridgeTypes")

local ActionReply = {}

export type Failure = {
	success: boolean,
	code: string,
	message: string,
	details: any?,
}

--[=[
	A failure, with a code the CLI can act on and a message for its user.

	@param code string
	@param message string? -- Defaults to the code
	@param details any? -- Extra data the CLI reads for some codes
	@return Failure
]=]
function ActionReply.failure(code: string, message: string?, details: any?): Failure
	return {
		success = false,
		code = code,
		message = message or code,
		details = details,
	}
end

--[=[
	Whether `result` is a [ActionReply.failure].

	@param result { [string]: any }
	@return boolean
]=]
function ActionReply.isFailure(result: { [string]: any }): boolean
	return result.success == false and type(result.code) == "string" and type(result.message) == "string"
end

--[=[
	Calls `fn`, turning an error into an `INTERNAL_ERROR` failure with its traceback.

	@param fn () -> { [string]: any }
	@return { [string]: any }
]=]
function ActionReply.call(fn: () -> { [string]: any }): { [string]: any }
	local ok, result = xpcall(fn, debug.traceback)
	if ok then
		return result
	end
	return ActionReply.failure("INTERNAL_ERROR", tostring(result))
end

--[=[
	The message that answers a request with `result`: an `error` message for a
	failure, otherwise `responseType` carrying `result`. A handler that replies
	later sends this through `context.SendMessage`.

	@param sessionId string
	@param requestId string? -- Left out when empty
	@param responseType string
	@param result { [string]: any }
	@return { [string]: any }
]=]
function ActionReply.build(
	sessionId: string,
	requestId: string?,
	responseType: string,
	result: { [string]: any }
): { [string]: any }
	local isFailure = ActionReply.isFailure(result)
	return {
		type = if isFailure then "error" else responseType,
		sessionId = sessionId,
		requestId = if requestId ~= "" then requestId else nil,
		payload = if isFailure
			then { code = result.code, message = result.message, details = result.details }
			else result,
	}
end

--[=[
	Answers one request with a registered handler: the reply message, or `nil`
	when the handler replies itself through `context.SendMessage`. An error in
	the handler becomes an `INTERNAL_ERROR` reply. This is how the host answers
	every request to a plugin's handler.

	@param definition HandlerDefinition
	@param handler Handler
	@param payload { [string]: any }
	@param context ActionContext
	@return { [string]: any }?
]=]
function ActionReply.answer(
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler,
	payload: { [string]: any },
	context: StudioBridgeTypes.ActionContext
): { [string]: any }?
	local ok, result = pcall(handler, payload, context)
	local reply: { [string]: any }
	if not ok then
		reply = ActionReply.failure("INTERNAL_ERROR", `Handler error: {tostring(result)}`)
	elseif result == nil then
		return nil
	else
		reply = result
	end

	return ActionReply.build(
		context.SessionId,
		context.RequestId,
		definition.ResponseType or `{definition.Name}Result`,
		reply
	)
end

return ActionReply
