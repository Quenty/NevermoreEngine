--!strict
--[=[
	Action that compiles and runs Luau code sent by the bridge, answering with a
	`scriptComplete` message.

	- Echoes the request's `requestId` on every response.
	- Fails with `SCRIPT_LOAD_ERROR` when the code does not compile,
	  `SCRIPT_RUNTIME_ERROR` with a `traceback` when it throws, and
	  `SCRIPT_TIMEOUT` when it outlives `payload.timeoutMs`. A timed out script
	  is cancelled, so the requests queued behind it still run.
	- Passes `payload.inputs`, a list of base64 files, to the script as buffers
	  in `...`, followed by `payload.args`, a list of strings.
	- Runs concurrent requests one at a time, in arrival order.
	- Returns everything printed while the script runs, read from LogService, so
	  output from required modules and from threads the script starts comes back.
	- Marshals everything the script returns onto `payload.returnValues`, so a
	  caller reads a result as a value instead of scraping it out of the output.
	- With `payload.pluginId`, runs the code as one of that managed plugin's
	  Scripts, which the host adds through the context's `LoadScript` and
	  removes once the run ends, so `require` resolves the way that plugin's own
	  code does.

	Compiles through the context's `Compile`, which still works in a playtest's
	client where `loadstring` does not exist.

	@class ExecuteAction
]=]

local require = require(script.Parent.loader).load(script)

local ActionInputUtils = require("ActionInputUtils")
local Maid = require("Maid")
local ReturnValueUtils = require("ReturnValueUtils")
local StudioBridgeRegistry = require("StudioBridgeRegistry")
local StudioBridgeTypes = require("StudioBridgeTypes")

local CHUNK_NAME = "=exec"
local GAME_RUNNER_NAME = "StudioBridgeRunAsGame"
local GAME_RUNNER_HEADER =
	'local __bridgeArgs = table.pack(script:WaitForChild("Args"):Invoke()) local __bridgeResult = table.pack(xpcall(function(...) '
local GAME_RUNNER_FOOTER =
	'\nend, function(err) return { message = tostring(err), traceback = debug.traceback(nil, 2) } end, table.unpack(__bridgeArgs, 1, __bridgeArgs.n))) local __bridgeOut = { n = __bridgeResult.n, ok = __bridgeResult[1] } for i = 2, __bridgeResult.n do __bridgeOut["v" .. (i - 1)] = __bridgeResult[i] end script:WaitForChild("Done"):Fire(__bridgeOut)'
local NO_PLUGIN_MESSAGE =
	"This playtest session can't run plugin code, since Studio's \"Load user plugins on playtest\" setting is off. Turn the setting on, or pass --run-as mcp, which can't require the game's modules."
local NOT_RUNNING_MESSAGE =
	"--run-as game needs a running playtest. Run 'studio-bridge playtest start', then add --context server."
local CANCELLED_MESSAGE = "studio-bridge reloaded its actions before this script ran, so it didn't run. Run it again."
local NO_LOAD_SCRIPT_MESSAGE =
	"This session can't run code in a managed plugin. Code runs in a managed plugin in Edit only, so target the Edit session."

local MIN_OUTPUT_WAIT_FRAMES = 3
local MAX_OUTPUT_WAIT_FRAMES = 30
local PLUGIN_PREFIX = "[StudioBridge]"
-- Tracebacks name this module's frames the way its first line does
local OWN_FRAME_PREFIX = string.match(debug.traceback(), "^([^\n]-):%d+")

local ExecuteAction = {}

type Compile = (source: string, chunkName: string?) -> (any, string?)
type LoadScript = (pluginId: string, source: string, parentPath: { string }?) -> ((...any) -> ...any, () -> ())

type QueuedRequest = {
	payload: { [string]: any },
	context: StudioBridgeTypes.ActionContext,
	receivedAt: number,
}

type LogEntry = {
	level: string,
	body: string,
	timestamp: number,
}

local LOG_LEVELS: { [Enum.MessageType]: string } = {
	[Enum.MessageType.MessageOutput] = "Print",
	[Enum.MessageType.MessageInfo] = "Info",
	[Enum.MessageType.MessageWarning] = "Warning",
	[Enum.MessageType.MessageError] = "Error",
}

local queue: { QueuedRequest } = {}
local isProcessing = false

--[=[
	Registers `execute`. Requests queue, and each reply is sent through the
	context. When `maid` cleans up, the requests still queued are answered
	`ACTION_REPLACED`.

	@param registry StudioBridgeRegistry
	@param maid Maid
]=]
function ExecuteAction.register(registry: StudioBridgeRegistry.StudioBridgeRegistry, maid: Maid.Maid)
	maid:GiveTask(ExecuteAction._cancelQueue)

	registry:RegisterHandler({
		Name = "execute",
		Description = "Runs Luau code and answers with what it printed and returned",
		Args = {},
		ResponseType = "scriptComplete",
	}, function(payload, context)
		table.insert(queue, {
			payload = payload,
			context = context,
			receivedAt = os.clock(),
		})
		ExecuteAction._processQueue()

		-- Replied through context.SendMessage
		return nil
	end)
end

--[=[
	Runs an execute request and returns its response payload, bypassing the queue.

	@param payload { [string]: any }
	@param compile Compile? -- Defaults to `loadstring`
	@param loadScript LoadScript? -- Adds code to a managed plugin, for `payload.pluginId`
	@return { [string]: any }
]=]
function ExecuteAction.handleExecute(
	payload: { [string]: any },
	compile: Compile?,
	loadScript: LoadScript?
): { [string]: any }
	return ExecuteAction._handleExecute(payload, compile or loadstring :: any, nil, loadScript)
end

function ExecuteAction._cancelQueue()
	local cancelled = queue
	ExecuteAction._resetQueue()

	for _, request in cancelled do
		ExecuteAction._reply(request.context, {
			success = false,
			error = CANCELLED_MESSAGE,
			code = "ACTION_REPLACED",
		})
	end
end

function ExecuteAction._resetQueue()
	queue = {}
	isProcessing = false
end

function ExecuteAction._processQueue()
	if isProcessing then
		return
	end
	isProcessing = true

	while #queue > 0 do
		local request = table.remove(queue, 1) :: QueuedRequest
		local response = ExecuteAction._handleExecute(
			request.payload,
			request.context.Compile,
			request.receivedAt,
			request.context.LoadScript
		)
		ExecuteAction._reply(request.context, response)
	end

	isProcessing = false
end

function ExecuteAction._reply(context: StudioBridgeTypes.ActionContext, responsePayload: { [string]: any })
	context.SendMessage({
		type = "scriptComplete",
		sessionId = context.SessionId,
		requestId = if context.RequestId ~= "" then context.RequestId else nil,
		payload = responsePayload,
	})
end

function ExecuteAction._handleExecute(
	payload: { [string]: any },
	compile: Compile,
	receivedAt: number?,
	loadScript: LoadScript?
): { [string]: any }
	local code = payload and (payload.script or payload.code)
	if type(code) ~= "string" then
		return { success = false, error = "Missing code in execute request", code = "SCRIPT_LOAD_ERROR" }
	end

	local pluginId = payload.pluginId
	if pluginId ~= nil and type(pluginId) ~= "string" then
		return { success = false, error = "pluginId must be a string", code = "SCRIPT_LOAD_ERROR" }
	elseif pluginId and payload.runAs == "game" then
		return {
			success = false,
			error = "Code runs either in a managed plugin or as the game, not both. Drop --plugin or --run-as game.",
			code = "SCRIPT_LOAD_ERROR",
		}
	elseif pluginId and not loadScript then
		return { success = false, error = NO_LOAD_SCRIPT_MESSAGE, code = "SCRIPT_LOAD_ERROR" }
	end

	local parentPath = payload.parentPath
	if parentPath ~= nil and not ExecuteAction._isNameList(parentPath) then
		return { success = false, error = "parentPath must be a list of names", code = "SCRIPT_LOAD_ERROR" }
	end

	local canPlant = ExecuteAction._canPlantScripts()
	if payload.runAs == "plugin" and not canPlant then
		return { success = false, error = NO_PLUGIN_MESSAGE, code = "SCRIPT_LOAD_ERROR", ranAs = "game" }
	end
	local asGame = payload.runAs == "game" and canPlant
	if asGame and not game:GetService("RunService"):IsRunning() then
		return { success = false, error = NOT_RUNNING_MESSAGE, code = "SCRIPT_LOAD_ERROR" }
	end
	local ranAs = if asGame or not canPlant then "game" else "plugin"

	local compileOk, fn, compileErr = pcall(compile, code, CHUNK_NAME)
	if not compileOk then
		return { success = false, error = tostring(fn), code = "SCRIPT_LOAD_ERROR", ranAs = ranAs }
	end
	if not fn then
		return {
			success = false,
			error = if compileErr then tostring(compileErr) else "Failed to compile script",
			code = "SCRIPT_LOAD_ERROR",
			ranAs = ranAs,
		}
	end

	local scriptArgs, argsErr = ActionInputUtils.decodeCallArgs(payload)
	if not scriptArgs then
		return { success = false, error = `Script {argsErr}`, code = "SCRIPT_LOAD_ERROR" }
	end

	local removeScript: (() -> ())? = nil
	if pluginId and loadScript then
		local loadOk, body, remove = pcall(loadScript, pluginId, code, parentPath)
		if not loadOk then
			return { success = false, error = tostring(body), code = "SCRIPT_LOAD_ERROR", ranAs = ranAs }
		end
		fn = body
		removeScript = remove
	end

	local timeoutMs = payload.timeoutMs
	local timeoutSeconds = if type(timeoutMs) == "number" then timeoutMs / 1000 else nil
	-- The caller's timeout started when it sent the request, not when its turn came
	if timeoutSeconds and receivedAt then
		timeoutSeconds -= os.clock() - receivedAt
		if timeoutSeconds <= 0 then
			if removeScript then
				removeScript()
			end
			return {
				success = false,
				error = `The script waited {ExecuteAction._formatSeconds(timeoutMs)} behind other scripts and never ran. Run it again once they finish, or pass a longer --script-timeout.`,
				code = "SCRIPT_TIMEOUT",
			}
		end
	end

	local captured: { LogEntry } = {}
	local logConnection = ExecuteAction._captureOutput(captured)
	local status, result
	if asGame then
		status, result = ExecuteAction._runAsGameAsync(code, timeoutSeconds, scriptArgs)
	else
		status, result = ExecuteAction._runAsync(fn, timeoutSeconds, scriptArgs)
	end
	if removeScript then
		removeScript()
	end

	ExecuteAction._waitForOutputAsync(captured)
	logConnection:Disconnect()

	if status == "timeout" then
		return {
			success = false,
			error = `The script ran longer than {ExecuteAction._formatSeconds(timeoutMs)} and was stopped. Pass a longer --script-timeout, or make it finish sooner.`,
			code = "SCRIPT_TIMEOUT",
			output = captured,
			ranAs = ranAs,
		}
	elseif status == "error" then
		return {
			success = false,
			error = result.message,
			traceback = result.traceback,
			code = "SCRIPT_RUNTIME_ERROR",
			output = captured,
			ranAs = ranAs,
		}
	end

	return {
		success = true,
		output = captured,
		-- result is pcall-style, its status first
		returnValues = ReturnValueUtils.serialize(table.pack(table.unpack(result, 2, result.n))),
		ranAs = ranAs,
	}
end

function ExecuteAction._formatSeconds(milliseconds: number): string
	return `{math.round(milliseconds / 100) / 10}s`
end

--[[
	Drops the frames of this module's own wrapper from a traceback, leaving only
	the script's.
]]
function ExecuteAction._dropOwnFrames(traceback: string): string
	if not OWN_FRAME_PREFIX then
		return traceback
	end

	local lines = {}
	for _, line in string.split(traceback, "\n") do
		if string.sub(line, 1, #OWN_FRAME_PREFIX + 1) ~= `{OWN_FRAME_PREFIX}:` then
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

--[[
	Waits for the script's last output to arrive. MessageOut fires a frame or
	two after a print, more in a playtest's server, so this waits a few frames
	and then for one without new output.
]]
function ExecuteAction._waitForOutputAsync(captured: { LogEntry })
	local seen = #captured
	local frames = 0
	local grew
	repeat
		task.wait()
		frames += 1
		grew = #captured ~= seen
		seen = #captured
	until frames >= MAX_OUTPUT_WAIT_FRAMES or (frames >= MIN_OUTPUT_WAIT_FRAMES and not grew)
end

--[[
	Collects every message logged until the connection is disconnected, other
	than the plugin's own.
]]
function ExecuteAction._captureOutput(captured: { LogEntry }): RBXScriptConnection
	return game:GetService("LogService").MessageOut:Connect(function(message: string, messageType: Enum.MessageType)
		if string.sub(message, 1, #PLUGIN_PREFIX) == PLUGIN_PREFIX then
			return
		end

		table.insert(captured, {
			level = LOG_LEVELS[messageType] or "Print",
			body = message,
			timestamp = os.clock(),
		})
	end)
end

--[[
	Runs `fn` with `args` in its own thread. Returns "ok" and everything it returned
	(pcall-style, status first), "error" and its message and traceback, or
	"timeout" once `timeoutSec` passes, after cancelling the thread.
]]
function ExecuteAction._runAsync(fn: (...any) -> ...any, timeoutSec: number?, args: { any }?): (string, any)
	local callerThread = coroutine.running()
	local isWaiting = false
	local outcome: { status: string, result: any }? = nil

	local function finish(status: string, result: any)
		if outcome then
			return
		end
		outcome = { status = status, result = result }
		if isWaiting then
			task.defer(callerThread)
		end
	end

	local scriptThread = task.spawn(function()
		local packed = table.pack(xpcall(fn, function(err)
			return {
				message = tostring(err),
				traceback = ExecuteAction._dropOwnFrames(debug.traceback(nil, 2)),
			}
		end, table.unpack(args or {})))
		if packed[1] then
			finish("ok", packed)
		else
			finish("error", packed[2])
		end
	end)

	if not outcome then
		local timeoutThread = if timeoutSec
			then task.delay(timeoutSec, function()
				if not outcome then
					pcall(task.cancel, scriptThread)
					finish("timeout", nil)
				end
			end)
			else nil

		isWaiting = true
		coroutine.yield()
		if timeoutThread then
			pcall(task.cancel, timeoutThread)
		end
	end

	local final = outcome :: { status: string, result: any }
	return final.status, final.result
end

--[[
	Whether this thread may set a script's source: a plugin can, the bridge
	planted into a playtest cannot.
]]
function ExecuteAction._canPlantScripts(): boolean
	return (pcall(function()
		local probe = Instance.new("Script")
		probe.Source = ""
		probe:Destroy()
	end))
end

--[[
	Runs `code` as an ordinary game Script (server) or LocalScript (client), so
	`require` returns the modules the running game uses rather than the plugin's
	own copies. Returns what `_runAsync` returns.
]]
function ExecuteAction._runAsGameAsync(code: string, timeoutSec: number?, args: { any }?): (string, any)
	local RunService = game:GetService("RunService")
	local isServer = RunService:IsServer()
	local runner = Instance.new(if isServer then "Script" else "LocalScript")
	runner.Name = GAME_RUNNER_NAME

	local packedArgs = args or {}
	local argsFunction = Instance.new("BindableFunction")
	argsFunction.Name = "Args"
	argsFunction.OnInvoke = function()
		return table.unpack(packedArgs)
	end
	argsFunction.Parent = runner

	local done = Instance.new("BindableEvent")
	done.Name = "Done"
	done.Parent = runner

	local outcome: { [string]: any }? = nil
	local connection = done.Event:Connect(function(result)
		outcome = result
	end)

	runner.Source = GAME_RUNNER_HEADER .. code .. GAME_RUNNER_FOOTER
	runner.Parent = if isServer
		then game:GetService("ServerScriptService")
		else (game:GetService("Players").LocalPlayer :: any):WaitForChild("PlayerScripts")

	local deadline = if timeoutSec then os.clock() + timeoutSec else math.huge
	while not outcome and os.clock() < deadline do
		task.wait()
	end
	connection:Disconnect()
	runner:Destroy()

	if not outcome then
		return "timeout", nil
	end
	local final = outcome :: { [string]: any }
	if final.ok then
		local packed = { n = final.n, true }
		for index = 2, final.n do
			packed[index] = final["v" .. (index - 1)]
		end
		return "ok", packed
	end
	local err = final.v1
	return "error",
		{
			message = if type(err) == "table" then tostring(err.message) else tostring(err),
			traceback = if type(err) == "table" then err.traceback else nil,
		}
end

function ExecuteAction._isNameList(value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	for index, name in value do
		if type(index) ~= "number" or type(name) ~= "string" then
			return false
		end
	end
	return true
end

return ExecuteAction
