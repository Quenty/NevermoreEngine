--!strict
--[=[
	@class ImmediateScheduler

	A basic scheduler that supports:

	* pretick
	* presystem
	* postsystem
	* posttick

	ordering.

	One scheduler runs one contiguous, priority-sorted block per [ImmediateScheduler.Tick]. You
	determine when ticks happen, usually by hooking Tick up to one of the
	[task scheduler](https://create.roblox.com/docs/performance-optimization/microprofiler/task-scheduler)
	events such as PreRender, or by calling it directly (for example several times in a unit test).
	A PreRender scheduler and a PreAnimation scheduler are completely separate blocks.

	This doesn't handle hot reloading. [ImmediateHotReloadInstall] watches
	system ModuleScripts and calls RegisterSystem / UnregisterSystem.
]=]
local rawrequire = require
local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local ImmediateCoreUtils = require("ImmediateCoreUtils")

local SYSTEM_ERROR_SUPPRESS_SECONDS = 10
local OVERALL_ERROR_SUPPRESS_SECONDS = 5

local ImmediateScheduler = setmetatable({}, BaseObject)
ImmediateScheduler.ClassName = "ImmediateScheduler"
ImmediateScheduler.__index = ImmediateScheduler

type ImmediateRuntime = ImmediateCoreUtils.ImmediateRuntime

--[=[
	A system registered with a scheduler.

	@class ImmediateSchedulableSystem
]=]
export type ImmediateSchedulableSystem<CallShape = (...any) -> ()> = {
	-- The actual code it'll run. The runtime always comes first.
	system: CallShape,

	-- Sort order inside the tick. Lower numbers run first; ties break on `name`. Defaults to 0.
	priority: number?,

	-- Required for replacement/non-duplicate reasons.
	-- RegisterDescendantModuleScripts fills this from the ModuleScript name if omitted.
	name: string?,

	-- Opt out of xpcall and DEBUG yield-detection. Errors propagate to the caller.
	notProtected: boolean?,

	-- Hard-coded slot topology: preTick -> (preSystem -> system -> postSystem)* -> postTick.
	-- Flags select which slot(s) a system runs in; a system with no flags runs
	-- in the main `system` slot. `priority` is relative to the whole block.
	preSystem: boolean?,
	postSystem: boolean?,
	preTick: boolean?,
	postTick: boolean?,

	-- Called when the system is unregistered or the scheduler is destroyed.
	Destroy: (() -> ())?,
}

type SchedulableSystem = ImmediateSchedulableSystem<(ImmediateRuntime, ...any) -> ()>

export type ImmediateScheduler =
	typeof(setmetatable(
		{} :: {
			_systemsByName: { [string]: SchedulableSystem },
			_profileLabelsByName: { [string]: string },
			_isDirty: boolean,
			_sortedSystems: { SchedulableSystem },
			_sortedPreSystems: { SchedulableSystem },
			_sortedPostSystems: { SchedulableSystem },
			_sortedPreTicks: { SchedulableSystem },
			_sortedPostTicks: { SchedulableSystem },
		},
		{} :: typeof({ __index = ImmediateScheduler })
	))
	& BaseObject.BaseObject

--[=[
	Constructs a new ImmediateScheduler.

	@return ImmediateScheduler
]=]
function ImmediateScheduler.new(): ImmediateScheduler
	local self: ImmediateScheduler = setmetatable(BaseObject.new() :: any, ImmediateScheduler)

	self._systemsByName = {}
	self._profileLabelsByName = {}
	self._isDirty = false

	self._sortedSystems = {}
	self._sortedPreSystems = {}
	self._sortedPostSystems = {}
	self._sortedPreTicks = {}
	self._sortedPostTicks = {}

	return self
end

--[=[
	Runs every registered system once, in slot and priority order. Extra arguments are passed to
	each system after the runtime.

	@param rt ImmediateRuntime
	@param ... any
]=]
function ImmediateScheduler.Tick(self: ImmediateScheduler, rt: ImmediateRuntime, ...: any)
	if self._isDirty then
		self:_sortSystemArrays()
	end

	debug.profilebegin("ImmediateScheduler.Tick")

	debug.profilebegin("sorted_preTick")
	for _, systemTable in self._sortedPreTicks do
		self:_runSystem(rt, systemTable, ...)
		rt.previousRawSystem = systemTable
	end
	debug.profileend()

	debug.profilebegin("sorted_systems")
	for _, systemTable in self._sortedSystems do
		for _, preSystemTable in self._sortedPreSystems do
			self:_runSystem(rt, preSystemTable, ...)
			rt.previousRawSystem = preSystemTable
		end

		self:_runSystem(rt, systemTable, ...)
		rt.previousRawSystem = systemTable
		rt.previousSystem = systemTable

		for _, postSystemTable in self._sortedPostSystems do
			self:_runSystem(rt, postSystemTable, ...)
			rt.previousRawSystem = postSystemTable
		end
	end
	debug.profileend()

	debug.profilebegin("sorted_postTick")
	for _, systemTable in self._sortedPostTicks do
		self:_runSystem(rt, systemTable, ...)
		rt.previousRawSystem = systemTable
	end
	debug.profileend()

	debug.profileend()
end

--[=[
	Registers a system, replacing (and destroying) any system already registered under the same
	name.

	@param systemTable ImmediateSchedulableSystem
	@return () -> () -- Unregisters the system, if it is still the one registered under its name
]=]
function ImmediateScheduler.RegisterSystem(self: ImmediateScheduler, systemTable: SchedulableSystem): () -> ()
	local systemName = assert(systemTable.name, "ImmediateSchedulableSystem requires name")
	if self._systemsByName[systemName] then
		self:UnregisterSystem(systemName)
	end
	self._systemsByName[systemName] = systemTable
	self._profileLabelsByName[systemName] = `sys.{systemName}`
	self._isDirty = true
	return function()
		if getmetatable(self) == nil then
			return
		end
		if self._systemsByName and self._systemsByName[systemName] == systemTable then
			self:UnregisterSystem(systemName)
		end
	end
end

--[=[
	Requires every ModuleScript under the instance and registers each one that returns a system
	table. A system without a name is named after its ModuleScript.

	@param instance Instance
]=]
function ImmediateScheduler.RegisterDescendantModuleScripts(self: ImmediateScheduler, instance: Instance)
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("ModuleScript") and descendant.Name ~= "loader" then
			local loaded = rawrequire(descendant)
			if type(loaded) == "table" and type(loaded.system) == "function" then
				if loaded.name == nil then
					loaded.name = descendant.Name
				end
				self:RegisterSystem(loaded)
			end
		end
	end
end

--[=[
	Unregisters the system with the given name and calls its `Destroy`, if it has one.

	@param systemName string
]=]
function ImmediateScheduler.UnregisterSystem(self: ImmediateScheduler, systemName: string)
	local targetSystem = self._systemsByName[systemName]
	if targetSystem then
		if targetSystem.Destroy and typeof(targetSystem.Destroy) == "function" then
			targetSystem.Destroy()
		end
		self._systemsByName[systemName] = nil
		self._profileLabelsByName[systemName] = nil
	end
	self._isDirty = true
end

--[=[
	Unregisters and destroys every system, then destroys the scheduler.
]=]
function ImmediateScheduler.Destroy(self: ImmediateScheduler)
	local pendingNames = {}
	for systemName in self._systemsByName do
		table.insert(pendingNames, systemName)
	end
	for _, systemName in pendingNames do
		self:UnregisterSystem(systemName)
	end
	table.clear(self._sortedSystems)
	table.clear(self._sortedPreSystems)
	table.clear(self._sortedPostSystems)
	table.clear(self._sortedPreTicks)
	table.clear(self._sortedPostTicks)
	BaseObject.Destroy(self)
end

function ImmediateScheduler._sortSystemArrays(self: ImmediateScheduler)
	table.clear(self._sortedSystems)
	table.clear(self._sortedPreSystems)
	table.clear(self._sortedPostSystems)
	table.clear(self._sortedPreTicks)
	table.clear(self._sortedPostTicks)

	for _, systemTable in self._systemsByName do
		if systemTable.preTick then
			table.insert(self._sortedPreTicks, systemTable)
		end
		if systemTable.preSystem then
			table.insert(self._sortedPreSystems, systemTable)
		end
		if systemTable.postTick then
			table.insert(self._sortedPostTicks, systemTable)
		end
		if systemTable.postSystem then
			table.insert(self._sortedPostSystems, systemTable)
		end
		if not self:_isMiddleware(systemTable) then
			table.insert(self._sortedSystems, systemTable)
		end
	end

	self:_sortSystemsInPlace(self._sortedSystems)
	self:_sortSystemsInPlace(self._sortedPreSystems)
	self:_sortSystemsInPlace(self._sortedPostSystems)
	self:_sortSystemsInPlace(self._sortedPreTicks)
	self:_sortSystemsInPlace(self._sortedPostTicks)

	self._isDirty = false
end

function ImmediateScheduler._isMiddleware(_self: ImmediateScheduler, system: SchedulableSystem): boolean
	return system.preSystem == true or system.postSystem == true or system.preTick == true or system.postTick == true
end

function ImmediateScheduler._getSortPriority(_self: ImmediateScheduler, system: SchedulableSystem): number
	return if typeof(system.priority) == "number" then system.priority else 0
end

function ImmediateScheduler._sortSystemsInPlace(self: ImmediateScheduler, systems: { SchedulableSystem })
	table.sort(systems, function(a, b)
		local aPriority = self:_getSortPriority(a)
		local bPriority = self:_getSortPriority(b)
		if aPriority ~= bPriority then
			return aPriority < bPriority
		end
		return (a.name or "") < (b.name or "")
	end)
end

function ImmediateScheduler._runSystem(self: ImmediateScheduler, rt: ImmediateRuntime, system: SchedulableSystem, ...)
	local label = self._profileLabelsByName[system.name :: string] or (system.name :: string)

	if system.notProtected == true then
		self:_invokeSystem(rt, system, label, ...)
		return
	end

	local errorLog = rt.errorlog
	local ok, errorMessage = xpcall(function(...)
		if rt.DEBUG then
			debug.profilebegin(label)
			local args = table.pack(...)
			local thread = coroutine.create(function()
				system.system(rt, unpack(args, 1, args.n))
			end)
			local resumed, err = coroutine.resume(thread)
			if not resumed then
				debug.profileend()
				error(err)
			end
			if coroutine.status(thread) ~= "dead" then
				local traceback = debug.traceback(thread)
				task.cancel(thread)
				debug.profileend()
				error(`ImmediateScheduler system {system.name} yielded:\n{traceback}`)
			end
			debug.profileend()
		else
			self:_invokeSystem(rt, system, label, ...)
		end
	end, function(err)
		return debug.traceback(err, 2)
	end, ...)
	if not ok then
		local key = `{system.name}: {errorMessage}`
		local foundEntry = errorLog[key]
		if not foundEntry then
			local newEntry = {
				count = 0,
				lastShoutedAt = 0,
				systemName = system.name,
				traceback = errorMessage,
			}
			errorLog[key] = newEntry
			foundEntry = newEntry
		end

		foundEntry.count += 1

		-- Usually only the first error matters and the rest cascade from it, so on top of the
		-- per-error cooldown there is an overall cooldown shared by every error.
		local isSystemCooldownOver = os.clock() - foundEntry.lastShoutedAt >= SYSTEM_ERROR_SUPPRESS_SECONDS
		local isOverallCooldownOver = os.clock() - (errorLog.lastErrorShout or 0) >= OVERALL_ERROR_SUPPRESS_SECONDS

		if isSystemCooldownOver and isOverallCooldownOver then
			task.spawn(error, `[ImmediateScheduler] {key}, traceback: {foundEntry.traceback}`)
			foundEntry.lastShoutedAt = os.clock()
			errorLog.lastErrorShout = os.clock()
		end
	end
end

function ImmediateScheduler._invokeSystem(
	_self: ImmediateScheduler,
	rt: ImmediateRuntime,
	system: SchedulableSystem,
	label: string,
	...: any
)
	debug.profilebegin(label)
	system.system(rt, ...)
	debug.profileend()
end

return ImmediateScheduler
