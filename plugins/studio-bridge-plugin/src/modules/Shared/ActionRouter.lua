--!strict
--[=[
	Answers the messages the bridge sends the plugin, by type, with the
	handlers the plugin registers. Replies follow [ActionReply]: a handler's
	failure becomes an `error` message.

	It also compiles code, including where `loadstring` isn't available.

	@class ActionRouter
]=]

-- Compiled code is required as a ModuleScript, which the loader's require doesn't take
local requireModuleScript = require
local require = require(script.Parent.loader).load(script)

local ActionReply = require("ActionReply")

local ActionRouter = {}
ActionRouter.ClassName = "ActionRouter"
ActionRouter.__index = ActionRouter

export type Message = {
	type: string,
	sessionId: string,
	payload: { [string]: any },
	requestId: string?,
}

export type Handler = (payload: { [string]: any }, requestId: string, sessionId: string) -> { [string]: any }?

export type SendMessage = (message: { [string]: any }) -> ()

export type Compiler = (source: string, chunkName: string?) -> (any, string?)

export type ActionRouter = typeof(setmetatable(
	{} :: {
		_handlers: { [string]: Handler },
		_responseTypes: { [string]: string },
		_compiler: Compiler?,
	},
	{} :: typeof({ __index = ActionRouter })
))

function ActionRouter.new(): ActionRouter
	local self: ActionRouter = setmetatable({} :: any, ActionRouter)

	self._handlers = {}
	self._responseTypes = {}
	self._compiler = nil

	return self
end

function ActionRouter.register(self: ActionRouter, messageType: string, handler: Handler)
	self._handlers[messageType] = handler
end

function ActionRouter.setResponseType(self: ActionRouter, messageType: string, responseType: string)
	self._responseTypes[messageType] = responseType
end

function ActionRouter.SetCompiler(self: ActionRouter, compiler: Compiler)
	self._compiler = compiler
end

function ActionRouter.Dispatch(self: ActionRouter, message: Message): Message?
	local handler = self._handlers[message.type]
	if handler == nil then
		return ActionRouter._reply(
			message,
			"error",
			ActionReply.failure("UNKNOWN_REQUEST", `Unknown message type: {tostring(message.type)}`)
		)
	end

	local ok, result = pcall(handler, message.payload, message.requestId or "", message.sessionId)
	if not ok then
		return ActionRouter._reply(
			message,
			"error",
			ActionReply.failure("INTERNAL_ERROR", `Handler error: {tostring(result)}`)
		)
	end

	if result == nil then
		return nil
	end

	return ActionRouter._reply(message, self._responseTypes[message.type] or `{message.type}Result`, result)
end

function ActionRouter._reply(message: Message, responseType: string, result: { [string]: any }): Message
	return ActionReply.build(message.sessionId, message.requestId, responseType, result) :: any
end

function ActionRouter.Destroy(self: ActionRouter)
	table.clear(self._handlers)
	table.clear(self._responseTypes)
end

function ActionRouter.Compile(self: ActionRouter, source: string, chunkName: string?): (any, string?)
	local loadstringOk, fn, compileErr = pcall(loadstring :: any, source, chunkName)
	if loadstringOk then
		return fn, compileErr
	end

	if self._compiler then
		return self._compiler(source, chunkName)
	end
	return ActionRouter._compileWithModuleScript(source, chunkName)
end

function ActionRouter._compileWithModuleScript(source: string, chunkName: string?): (any, string?)
	local moduleName = if chunkName then string.gsub(chunkName, "^[@=]", "") else "compiled"

	local moduleScript = Instance.new("ModuleScript")
	moduleScript.Name = moduleName
	moduleScript.Source = `return function(...) {source}\nend`

	local requireOk, result = ActionRouter._requireModuleScript(moduleScript)
	moduleScript:Destroy()

	if requireOk then
		return result, nil
	end
	return nil, result
end

function ActionRouter._requireModuleScript(moduleScript: ModuleScript): (boolean, any)
	local fullName = moduleScript:GetFullName()
	local loadErrors: { string } = {}
	local logConnection = game:GetService("LogService").MessageOut:Connect(function(message, messageType)
		if messageType == Enum.MessageType.MessageError and string.find(message, fullName, 1, true) == 1 then
			table.insert(loadErrors, message)
		end
	end)

	local requireOk, result = pcall(requireModuleScript, moduleScript)
	if not requireOk then
		task.wait()
	end

	logConnection:Disconnect()

	if requireOk then
		return true, result
	end
	return false, loadErrors[1] or tostring(result)
end

return ActionRouter
