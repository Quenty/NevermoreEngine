--!strict
--[=[
	One piece of code a [PluginHost] installs into a [ManagedPlugin]: the
	plugin's own tree, a file added with `action run -f`, or one `console exec
	--plugin` run. Each gets its own proxy `plugin`, and removing it fires that
	proxy's `Unloading`, then drops what it created through the proxy and the
	handlers it registered, then destroys its instances, which stops its scripts.

	A piece made from source is one `RunContext` `Plugin` Script, parented to
	the plugin's root so it requires through the plugin's loader like the
	plugin's own scripts. Its first line hands its body to the host through
	[ManagedPluginProxyProvider.run]. A lasting file's body runs right away, in
	the Script's own thread, so what it connects or spawns stops with it. An
	exec run's body is kept for its caller to run.

	@class ManagedPluginCode
]=]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")
local ScriptContext = game:GetService("ScriptContext")

local Maid = require("Maid")
local ManagedPluginProxy = require("ManagedPluginProxy")
local Signal = require("Signal")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeTypes = require("StudioBridgeTypes")

local SOURCE_PREFIX =
	"local __studioBridge = require(plugin.ManagedPluginProxyProvider) local plugin = __studioBridge(script) __studioBridge.run(script, function(...) "
local SOURCE_SUFFIX = "\nend)"

local ManagedPluginCode = {}
ManagedPluginCode.ClassName = "ManagedPluginCode"
ManagedPluginCode.__index = ManagedPluginCode

export type RegisterHandler = (
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler
) -> () -> ()

export type Body = (...any) -> ...any

export type Options = {
	pluginId: string,
	registerHandler: RegisterHandler,
}

export type ManagedPluginCode = typeof(setmetatable(
	{} :: {
		_roots: { Instance },
		_createdMaid: any, -- Maid.Maid
		_unloading: any, -- Signal.Signal<>
		_removers: { [() -> ()]: true },
		_proxy: any,
		_runsBody: boolean,
		_body: Body?,
		_runError: string?,
		_hasRun: boolean,
		_ran: any, -- Signal.Signal<>
		_isDestroyed: boolean,
	},
	{} :: typeof({ __index = ManagedPluginCode })
))

--[=[
	Constructs a piece of code from instances the caller parents where Studio
	runs their scripts.

	@param plugin Plugin? -- The real `Plugin` the proxy forwards to, if there is one
	@param roots { Instance }
	@param options Options
	@return ManagedPluginCode
]=]
function ManagedPluginCode.new(plugin: Plugin?, roots: { Instance }, options: Options): ManagedPluginCode
	assert(type(roots) == "table", "Bad roots")
	assert(type(options.pluginId) == "string", "Bad options.pluginId")
	assert(type(options.registerHandler) == "function", "Bad options.registerHandler")

	local self: ManagedPluginCode = setmetatable({} :: any, ManagedPluginCode)

	self._roots = table.clone(roots)
	self._createdMaid = Maid.new()
	self._unloading = Signal.new()
	self._removers = {}
	self._runsBody = false
	self._body = nil
	self._runError = nil
	self._hasRun = false
	self._ran = Signal.new()
	self._isDestroyed = false

	local host: StudioBridgeTypes.Host = {
		Version = StudioBridgeHostConstants.HOST_INTERFACE_VERSION,
		RegisterHandler = function(_host, definition, handler)
			return self:_registerHandler(options.registerHandler, definition, handler)
		end,
	}

	self._proxy = ManagedPluginProxy.new(plugin or ManagedPluginCode._createMissingPlugin(), {
		scope = options.pluginId,
		loadId = HttpService:GenerateGUID(false),
		maid = self._createdMaid,
		unloading = self._unloading,
		host = host,
	})

	return self
end

--[=[
	Constructs a piece of code from Luau source, as one Script named `name`.
	Nothing runs until the caller parents [ManagedPluginCode.GetScript].

	@param plugin Plugin?
	@param name string
	@param source string
	@param runsBody boolean -- Whether the body runs as soon as the Script hands it over, rather than being kept
	@param options Options
	@return ManagedPluginCode
]=]
function ManagedPluginCode.fromSource(
	plugin: Plugin?,
	name: string,
	source: string,
	runsBody: boolean,
	options: Options
): ManagedPluginCode
	assert(type(name) == "string", "Bad name")
	assert(type(source) == "string", "Bad source")

	local codeScript = Instance.new("Script")
	codeScript.Name = name
	codeScript.RunContext = Enum.RunContext.Plugin
	codeScript.Source = ManagedPluginCode.wrapSource(source)

	local self = ManagedPluginCode.new(plugin, { codeScript }, options)
	self._runsBody = runsBody
	return self
end

--[=[
	The Script source for `source`: its body handed to the host, on the same
	lines as the original, so errors report the same line numbers.

	@param source string
	@return string
]=]
function ManagedPluginCode.wrapSource(source: string): string
	return SOURCE_PREFIX .. source .. SOURCE_SUFFIX
end

--[=[
	The `plugin` this code gets.

	@return table
]=]
function ManagedPluginCode.GetProxy(self: ManagedPluginCode): any
	return self._proxy
end

--[=[
	The Script a piece made from source runs as.

	@return Script
]=]
function ManagedPluginCode.GetScript(self: ManagedPluginCode): Script
	local codeScript = self._roots[1]
	assert(codeScript and codeScript:IsA("Script"), "This code wasn't made from source")
	return codeScript
end

--[=[
	Whether `instance` is part of this code.

	@param instance Instance
	@return boolean
]=]
function ManagedPluginCode.IsInTree(self: ManagedPluginCode, instance: Instance): boolean
	for _, root in self._roots do
		if instance == root or instance:IsDescendantOf(root) then
			return true
		end
	end
	return false
end

--[=[
	Takes the body the code's Script handed over: runs it now if this code runs
	its body, otherwise keeps it for [ManagedPluginCode.WaitForBodyAsync].

	@param body Body
]=]
function ManagedPluginCode.RunBody(self: ManagedPluginCode, body: Body)
	assert(type(body) == "function", "Bad body")
	if self._hasRun then
		error("This script already handed over its body", 2)
	end

	if self._runsBody then
		local ok, err = xpcall(body, debug.traceback)
		if not ok then
			self._runError = tostring(err)
		end
	else
		self._body = body
	end

	self._hasRun = true
	self._ran:Fire()
end

--[=[
	Waits for the code's Script to hand over its body, and for the body to
	finish when this code runs it.

	@param timeoutSeconds number
	@return Body? -- The body, when this code keeps it
	@return string? -- What went wrong: the Script failed before handing over its body, the body errored, or neither happened within `timeoutSeconds`
]=]
function ManagedPluginCode.WaitForBodyAsync(self: ManagedPluginCode, timeoutSeconds: number): (Body?, string?)
	local codeScript = self:GetScript()

	if not self._hasRun then
		local thread = coroutine.running()
		local outcome: string? = nil
		local function finish(result: string)
			if outcome == nil then
				outcome = result
				task.defer(thread)
			end
		end

		local maid = Maid.new()
		maid:GiveTask(self._ran:Connect(function()
			finish("ran")
		end))
		maid:GiveTask(ScriptContext.Error:Connect(function(message: string, _trace: string, erroredScript: Instance?)
			if erroredScript == codeScript then
				finish(message)
			end
		end))
		maid:GiveTask(task.delay(timeoutSeconds, finish, "timeout"))

		if outcome == nil then
			coroutine.yield()
		end
		maid:DoCleaning()

		if outcome == "timeout" then
			return nil, `{codeScript.Name} didn't start within {timeoutSeconds}s`
		elseif outcome ~= "ran" then
			return nil, outcome
		end
	end

	if self._runError then
		return nil, self._runError
	end

	return self._body, nil
end

--[=[
	Removes the code.
]=]
function ManagedPluginCode.Destroy(self: ManagedPluginCode)
	if self._isDestroyed then
		return
	end
	self._isDestroyed = true

	self._unloading:Fire()
	self._createdMaid:DoCleaning()
	for remove in table.clone(self._removers) do
		remove()
	end

	for _, root in self._roots do
		root:Destroy()
	end

	self._unloading:Destroy()
	self._ran:Destroy()
	self._body = nil
end

function ManagedPluginCode._createMissingPlugin(): any
	return setmetatable({}, {
		__index = function(_, key: any)
			error(
				`plugin.{tostring(key)} isn't available in a playtest Studio doesn't load plugins into. Turn on "Load user plugins on playtest" to use it.`,
				2
			)
		end,
	})
end

function ManagedPluginCode._registerHandler(
	self: ManagedPluginCode,
	registerHandler: RegisterHandler,
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler
): () -> ()
	assert(not self._isDestroyed, "This code was removed")

	local removeFromPlugin = registerHandler(definition, handler)

	local function remove()
		if self._removers[remove] then
			self._removers[remove] = nil
			removeFromPlugin()
		end
	end
	self._removers[remove] = true

	return remove
end

return ManagedPluginCode
