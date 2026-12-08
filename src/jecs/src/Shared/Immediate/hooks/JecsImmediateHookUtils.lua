--!nonstrict
--[=[
	@class JecsImmediateHookUtils

	Hook entity lookup on `rt._hookBook`. JecsImmediateHooksInstall attaches the
	book to the runtime.
]=]
local require = require(script.Parent.loader).load(script)

local FunctionUtils = require("FunctionUtils")
local Jecs = require("Jecs")
local JecsImmediateInstall = require("JecsImmediateInstall")
local Jecst = require("Jecst")
local Maid = require("Maid")

local WARN_HOOK_CLEANUP = false
local WARN_ENTITY_DISCRIMINATOR = false

local JecsImmediateHookUtils = {}

export type HookBook = {
	orderOfCalls: { [string]: number },
	stateEntities: { [string]: { [any]: Jecst.Entity } },
}

export type ImmediateJecsHookBookAddon = {
	_hookBook: HookBook,
}

-- Hook infrastructure only. `rt.hooks` is introduced later by
-- JecsImmediateHooksCommonHooksInstall — Luau cannot overlay a nested field.
export type ImmediateRuntime_Jecs_HookBook<Rt = {}> =
	Rt
	& JecsImmediateInstall.ImmediateRuntime_Jecs<Rt>
	& ImmediateJecsHookBookAddon

export type ImmediateRuntime_Jecs_Hooks<Rt = {}> = ImmediateRuntime_Jecs_HookBook<Rt>

JecsImmediateHookUtils.bind = FunctionUtils.bind

function JecsImmediateHookUtils.getOrCreateHookState<T>(
	rt: ImmediateRuntime_Jecs_Hooks,
	discriminator: any,
	cleanupIfTrue: ((state: T) -> boolean)?,
	runtimePersistent: boolean? -- be very careful using this. will not be cleaned up
): (T, Maid.Maid, Jecst.Entity)
	local hookBook = JecsImmediateHookUtils._getHookBook(rt)
	local filename = debug.info(3, "s")
	local line = debug.info(3, "l")
	local callSiteKey = `{filename}:{line}`

	-- Order of calls logged per file/line.
	-- If multiple hooks are called in the same line, we default to discriminating
	-- by the order of calls (so if you omitted the discriminator in a loop, you'd get a
	-- unique hook state per iteration).
	hookBook.orderOfCalls[callSiteKey] = (hookBook.orderOfCalls[callSiteKey] or 0) + 1

	local entityToParentTo = nil
	local persistent = runtimePersistent == true

	local resolvedDiscriminator = discriminator
	if resolvedDiscriminator and typeof(resolvedDiscriminator) == "table" then
		if resolvedDiscriminator.__runtimePersistent then
			persistent = true
		end
		if resolvedDiscriminator.__hookentity then
			entityToParentTo = resolvedDiscriminator.__hookentity
			resolvedDiscriminator = resolvedDiscriminator.__hookentity
		elseif resolvedDiscriminator.__hookdiscriminator ~= nil then
			resolvedDiscriminator = resolvedDiscriminator.__hookdiscriminator
			if typeof(resolvedDiscriminator) == "number" and rt.world:contains(resolvedDiscriminator :: any) then
				entityToParentTo = resolvedDiscriminator
			end
		end
	end

	if
		WARN_ENTITY_DISCRIMINATOR
		and resolvedDiscriminator
		and typeof(resolvedDiscriminator) == "number"
		and entityToParentTo == nil
		and rt.world:contains(resolvedDiscriminator :: any)
		and resolvedDiscriminator > 50
	then
		warn(
			`Hook discriminator {resolvedDiscriminator} is an entity, did you mean to wrap it in hooks.entity() or hooks.preserve()?`
		)
		warn(debug.traceback())
	end

	if resolvedDiscriminator == nil then
		resolvedDiscriminator = `__call_{hookBook.orderOfCalls[callSiteKey]}`
	end

	if not hookBook.stateEntities[callSiteKey] then
		hookBook.stateEntities[callSiteKey] = {}
	end

	-- Find the hook state.
	local hookStateEntity = hookBook.stateEntities[callSiteKey][resolvedDiscriminator]
	if hookStateEntity then
		if not rt.world:contains(hookStateEntity) then
			hookBook.stateEntities[callSiteKey][resolvedDiscriminator] = nil
			hookBook.orderOfCalls[callSiteKey] = nil
			error(
				`Hook state entity for {filename}:{line} with discriminator {resolvedDiscriminator} is not in the world`
			)
		end
		if entityToParentTo then
			rt.world:add(hookStateEntity, Jecs.pair(rt.comps.ChildOf, entityToParentTo))
		end
		local hookMaid = rt.world:get(hookStateEntity, rt.comps.Maid)
		local metaHookState = rt.world:get(hookStateEntity, rt.comps.MetaHookState)
		metaHookState.flagForCleanup = false
		if persistent then
			metaHookState.runtimePersistent = true
		end
		return rt.world:get(hookStateEntity, rt.comps.HookState) :: T, hookMaid, hookStateEntity
	end

	-- If not, create it.
	local newHookEntity = rt.world:entity()
	if entityToParentTo then
		rt.world:add(newHookEntity, Jecs.pair(rt.comps.ChildOf, entityToParentTo))
	end
	if runtimePersistent then
		rt.world:add(newHookEntity, rt.comps.HookRuntimeBuffer)
	end
	local newHookState = {}
	local maid = Maid.new()

	-- The actual cleanup task should be defined in the returned maid.
	-- This one only clears the table.
	maid:GiveTask(function()
		hookBook.stateEntities[callSiteKey][resolvedDiscriminator] = nil
		hookBook.orderOfCalls[callSiteKey] = nil
		if WARN_HOOK_CLEANUP then
			warn(`Cleaned up hook state for {filename}:{line} with discriminator {resolvedDiscriminator}`)
		end
	end)
	rt.world:set(newHookEntity, rt.comps.MetaHookState, {
		filename = filename,
		line = line,
		discriminator = discriminator,
		flagForCleanup = false,
		shouldCleanupCallback = cleanupIfTrue,
		runtimePersistent = persistent,
	})
	rt.world:set(newHookEntity, rt.comps.Maid, maid)
	rt.world:set(newHookEntity, rt.comps.HookState, newHookState)
	hookBook.stateEntities[callSiteKey][resolvedDiscriminator] = newHookEntity

	return rt.world:get(newHookEntity, rt.comps.HookState) :: T, maid, newHookEntity
end

export type AverageableValue = number | Vector3 | Vector2

function JecsImmediateHookUtils.zeroSum(sample: AverageableValue): AverageableValue
	local sampleType = typeof(sample)
	if sampleType == "Vector3" then
		return Vector3.zero
	elseif sampleType == "Vector2" then
		return Vector2.zero
	end
	return 0
end

function JecsImmediateHookUtils.quotient(sum: AverageableValue, count: number): AverageableValue
	if count <= 0 then
		return sum
	end
	return (sum :: any) / count
end

function JecsImmediateHookUtils.internalValue(value: any): any
	if typeof(value) == "Color3" then
		return Vector3.new(value.R, value.G, value.B)
	end
	return value
end

function JecsImmediateHookUtils.externalValue(internal: any, asColor3: boolean): any
	if asColor3 and typeof(internal) == "Vector3" then
		return Color3.new(math.clamp(internal.X, 0, 1), math.clamp(internal.Y, 0, 1), math.clamp(internal.Z, 0, 1))
	end
	return internal
end

function JecsImmediateHookUtils.usesColor3(goal: any?, value: any?): boolean
	if goal ~= nil then
		return typeof(goal) == "Color3"
	end
	if value ~= nil then
		return typeof(value) == "Color3"
	end
	return false
end

function JecsImmediateHookUtils.forceCleanupHooks(rt: ImmediateRuntime_Jecs_Hooks)
	local toDelete = {}
	for entity, metaHookState, _hookState, _maid in
		rt.world:query(rt.comps.MetaHookState, rt.comps.HookState, rt.comps.Maid)
	do
		if metaHookState.runtimePersistent then
			continue
		end
		table.insert(toDelete, entity)
	end
	for _, entity in toDelete do
		if rt.world:contains(entity) then
			rt.world:delete(entity)
		end
	end
end

function JecsImmediateHookUtils.forceCleanupHooksOfFile(rt: ImmediateRuntime_Jecs_Hooks, filename: string)
	local toDelete = {}
	for entity, metaHookState in rt.world:query(rt.comps.MetaHookState) do
		if metaHookState.runtimePersistent then
			continue
		end
		if metaHookState.filename == filename then
			table.insert(toDelete, entity)
		else
			-- could be expanded full name, so split by '.' and get the last part.
			local filenameParts = string.split(metaHookState.filename, ".")
			local lastPart = filenameParts[#filenameParts]
			if lastPart == filename then
				table.insert(toDelete, entity)
			end
		end
	end
	for _, entity in toDelete do
		if rt.world:contains(entity) then
			rt.world:delete(entity)
		end
	end
end

function JecsImmediateHookUtils.evaluateAndCleanupHooks(rt: ImmediateRuntime_Jecs_Hooks)
	local toDelete = {}
	for entity, metaHookState, hookState, _maid in
		rt.world:query(rt.comps.MetaHookState, rt.comps.HookState, rt.comps.Maid)
	do
		if metaHookState.runtimePersistent then
			continue
		end
		local parent = rt.world:target(entity, rt.comps.ChildOf)
		if parent ~= nil and rt.world:contains(parent) then
			continue
		end
		if not metaHookState.flagForCleanup then
			metaHookState.flagForCleanup = true
			continue
		end
		if metaHookState.shouldCleanupCallback == nil or metaHookState.shouldCleanupCallback(hookState) then
			table.insert(toDelete, entity)
		end
	end
	for _, entity in toDelete do
		if rt.world:contains(entity) then
			rt.world:delete(entity)
		end
	end
	local orderOfCalls = JecsImmediateHookUtils._getHookBook(rt).orderOfCalls
	for key, _ in orderOfCalls do
		orderOfCalls[key] = 0
	end
end

function JecsImmediateHookUtils.flushHookRuntimeBuffers(rt: ImmediateRuntime_Jecs_Hooks)
	for _entity, hookState, _ in rt.world:query(rt.comps.HookState, rt.comps.HookRuntimeBuffer) do
		if hookState.calledThisFrame then
			table.clear(hookState.tab)
		end
		hookState.calledThisFrame = false
	end
end

function JecsImmediateHookUtils._getHookBook(rt: ImmediateRuntime_Jecs_Hooks): HookBook
	return assert(rt._hookBook, "ImmediateHooksInstall was not applied")
end

return JecsImmediateHookUtils
