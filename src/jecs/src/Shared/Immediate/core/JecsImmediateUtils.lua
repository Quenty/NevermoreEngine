--!nonstrict
--[=[
	@class JecsImmediateUtils

	Helpers for a Jecs world installed on an immediate runtime by
	JecsImmediateInstall.
]=]

local require = require(script.Parent.loader).load(script)

local Jecs = require("Jecs")
local JecsImmediateCoreComponents = require("JecsImmediateCoreComponents")
local Jecst = require("Jecst")
local Maid = require("Maid")
local Observable = require("Observable")

local JecsImmediateUtils = {}

export type JecsAddon = {
	world: Jecst.World,
	comps: JecsComponentDictionary,
	jecs: typeof(Jecs),
}

export type ImmediateRuntime_Jecs<Rt> = Rt & JecsAddon

-- A component dictionary is a dictionary of component ids that also registers them to a JECS world (side effects).
export type JecsComponentDictionary = typeof(JecsImmediateCoreComponents({} :: Jecst.World)) & { [string]: Jecst.Id<any> }

-- A component info table is a table (commonly returned by modules) containing a common function to apply and return a component dictionary.
-- You would make your own modules that expose this as a function, like SomeProjectHere._applyAndReturnComponentDictionary
-- Within it, you'd define what components (what data shapes) you'd like to use with jecs state.
-- The components would be registered as valid Jecs components during runtime,
-- but here we can also expose the returned components statically.
export type JecsComponentDictionaryInjector = (world: Jecst.World) -> JecsComponentDictionary

-- Register extra components into an already-setup dictionary. Uses the core
-- Name / callback ids from `fullComponentDictionary`. Do not pass a fragment
-- into `_setupComponentDictionaryWithWorld` — that function assumes a complete dict.
function JecsImmediateUtils._registerComponentsWithWorld(
	world: Jecst.World,
	fullComponentDictionary: JecsComponentDictionary,
	newComponents: { [string]: Jecst.Id<any> }
)
	assert(fullComponentDictionary.Name, "JecsImmediateInstall must run first (missing comps.Name)")
	assert(fullComponentDictionary._ChangeCallbacks, "missing comps._ChangeCallbacks")

	for componentName, component in pairs(newComponents) do
		(fullComponentDictionary :: {})[componentName] = component
		JecsImmediateUtils._attachCallbackTables(world, fullComponentDictionary, component)
		JecsImmediateUtils._bindComponentLifecycle(world, fullComponentDictionary, component)
		world:set(component, fullComponentDictionary.Name, componentName)
	end
end

function JecsImmediateUtils._setupComponentDictionaryWithWorld(
	world: Jecst.World,
	fullComponentDictionary: JecsComponentDictionary
)
	for _componentName, component in pairs(fullComponentDictionary) do
		if
			component == fullComponentDictionary._ChangeCallbacks
			or component == fullComponentDictionary._AddCallbacks
			or component == fullComponentDictionary._RemoveCallbacks
		then
			continue
		end
		JecsImmediateUtils._attachCallbackTables(world, fullComponentDictionary, component)
	end

	for _componentName, component in pairs(fullComponentDictionary) do
		JecsImmediateUtils._bindComponentLifecycle(world, fullComponentDictionary, component)
	end

	-- Cleanup behavior if for some reason we remove the _Callbacks themselves
	JecsImmediateUtils._clearCallbacksOnRemove(world, fullComponentDictionary._ChangeCallbacks)
	JecsImmediateUtils._clearCallbacksOnRemove(world, fullComponentDictionary._AddCallbacks)
	JecsImmediateUtils._clearCallbacksOnRemove(world, fullComponentDictionary._RemoveCallbacks)

	for componentName, component in pairs(fullComponentDictionary) do
		world:set(component, fullComponentDictionary.Name, componentName)
	end
end

function JecsImmediateUtils._setupRuntimeMaidComponentCallbacks(rt: ImmediateRuntime_Jecs<any>)
	local world = rt.world
	local maidComponent = assert(rt.comps.Maid, "no Maid component in runtime")

	local trackEntityMaid = function(entity, _, entityMaid)
		assert(Maid.isMaid(entityMaid), "Maid component must be a Maid")
		rt.maid[`{entity}_maid`] = entityMaid
	end
	JecsImmediateUtils.addAddCallback(rt, maidComponent, trackEntityMaid, "trackEntityMaid")
	JecsImmediateUtils.addChangeCallback(rt, maidComponent, trackEntityMaid, "trackEntityMaid")
	JecsImmediateUtils.addRemoveCallback(rt, maidComponent, function(entity)
		rt.maid[`{entity}_maid`] = nil
		local entityMaid = world:get(entity, maidComponent)
		if entityMaid then
			entityMaid:DoCleaning()
		end
	end, "maid")
end

function JecsImmediateUtils.childOf(r, entity)
	return r.jecs.pair(r.jecs.ChildOf, entity)
end

function JecsImmediateUtils.countQuery(query: Jecst.Query<any>): number
	local count = 0
	for _ in query do
		count += 1
	end
	return count
end

function JecsImmediateUtils.firstOfQuery(query: Jecst.Query<any>): Jecst.Entity?
	for entity in query do
		return entity
	end
	return nil
end

function JecsImmediateUtils.getMaid(r: ImmediateRuntime_Jecs<any>, entity: Jecst.Entity): Maid.Maid?
	return r.world:get(entity, r.comps.Maid)
end

function JecsImmediateUtils.getAMaid(r: ImmediateRuntime_Jecs<any>, entity: Jecst.Entity): Maid.Maid?
	local directMaid = r.world:get(entity, r.comps.Maid)
	if directMaid then
		return directMaid
	end
	while true do
		local parent = r.world:parent(entity)
		if not parent then
			break
		end
		entity = parent
		local parentMaid = r.world:get(parent, r.comps.Maid)
		if parentMaid then
			return parentMaid
		end
	end
	return r.maid
end

export type RxECSQueuedEmitIterator = ({ any }, number?) -> (number?, any?)

function JecsImmediateUtils.drainQueuedSnapshot(snapshot: { any }, index: number?): (number?, any?)
	local nextIndex = (index or 0) + 1
	local value = snapshot[nextIndex]
	if value == nil then
		return nil
	end
	return nextIndex, unpack(value)
end

export type RxECSObservableCollector = {
	Drain: () -> (RxECSQueuedEmitIterator, { any }, number),
	Last: () -> ...any,
	Destroy: () -> (),
}

function JecsImmediateUtils.collectObservable(
	observable: Observable.Observable<any>,
	maid: Maid.Maid?
): RxECSObservableCollector
	local queueOfEmits = {}
	local lastEmit = nil
	local collectorMaid = Maid.new()
	collectorMaid:GiveTask(observable:Subscribe(function(...)
		table.insert(queueOfEmits, table.pack(...))
		lastEmit = table.pack(...)
	end))
	collectorMaid:GiveTask(function()
		table.clear(queueOfEmits)
		lastEmit = nil
	end)
	if maid then
		maid:GiveTask(collectorMaid)
	end
	return {
		Drain = function()
			local snapshot = queueOfEmits
			queueOfEmits = {}
			return JecsImmediateUtils.drainQueuedSnapshot, snapshot, 0
		end,
		Last = function()
			if lastEmit == nil then
				return nil
			end
			return unpack(lastEmit)
		end,
		Destroy = function()
			collectorMaid:DoCleaning()
		end,
	}
end

-- loop for changed for a component, but use in a loop over many entities.
-- use like:
-- for entity, chrec in hooks.subscribe(observeComponentOnChanged(r, component)) do
-- and this would loop over all entities who got the component.
-- but only this component. use chrec.removed to see if it's actually removed or if the
-- component was simply a tag without data.
function JecsImmediateUtils.observeComponentOnChanged(
	r: ImmediateRuntime_Jecs<any>,
	component: Jecst.Id<any>
): Observable.Observable<
	Jecst.Entity,
	{ curr: any?, removed: boolean }
>
	assert(component, `Component not found`)
	return Observable.new(function(sub)
		local maid = Maid.new()
		maid:GiveTask(JecsImmediateUtils.addAddCallback(r, component, function(entity, _id, data)
			sub:Fire(entity, { curr = data, removed = false })
		end))
		maid:GiveTask(JecsImmediateUtils.addChangeCallback(r, component, function(entity, _id, data)
			sub:Fire(entity, { curr = data, removed = false })
		end))
		maid:GiveTask(JecsImmediateUtils.addRemoveCallback(r, component, function(entity, _id, _data)
			sub:Fire(entity, { curr = nil, removed = true })
		end))
		for entity, data in r.world:query(component) do
			sub:Fire(entity, { curr = data, removed = false })
		end
		return maid
	end)
end

function JecsImmediateUtils.observeComponentData(
	r: ImmediateRuntime_Jecs<any>,
	entity: Jecst.Entity,
	component: Jecst.Id<any>
): Observable.Observable<any>
	assert(entity, `Entity not found for component: {component}`)
	assert(component, `Component not found for entity: {entity}`)
	return Observable.new(function(sub)
		local maid = Maid.new()
		maid:GiveTask(JecsImmediateUtils.addAddCallback(r, component, function(changedEntity, _id, data)
			if changedEntity ~= entity then
				return
			end
			sub:Fire(data)
		end))
		maid:GiveTask(JecsImmediateUtils.addChangeCallback(r, component, function(changedEntity, _id, data)
			if changedEntity ~= entity then
				return
			end
			sub:Fire(data)
		end))
		local data = r.world:get(entity, component)
		if data then
			sub:Fire(data)
		end
		return maid
	end)
end

function JecsImmediateUtils.addChangeCallback(
	r: ImmediateRuntime_Jecs<any>,
	component: Jecst.Id<any>,
	callback: (entity: Jecst.Entity, id: number, data: any) -> (),
	key: any?
)
	local changeCallbacks = r.world:get(component, r.comps._ChangeCallbacks)
	return JecsImmediateUtils._addCallback(changeCallbacks, "Change", component, callback, key)
end

function JecsImmediateUtils.addAddCallback(
	r: ImmediateRuntime_Jecs<any>,
	component: Jecst.Id<any>,
	callback: (entity: Jecst.Entity, id: number, data: any) -> (),
	key: any?
)
	local addCallbacks = r.world:get(component, r.comps._AddCallbacks)
	return JecsImmediateUtils._addCallback(addCallbacks, "Add", component, callback, key)
end

function JecsImmediateUtils.addRemoveCallback(
	r: ImmediateRuntime_Jecs<any>,
	component: Jecst.Id<any>,
	callback: (entity: Jecst.Entity, id: number, delete: boolean?) -> (),
	key: any?
)
	local removeCallbacks = r.world:get(component, r.comps._RemoveCallbacks)
	return JecsImmediateUtils._addCallback(removeCallbacks, "Remove", component, callback, key)
end

function JecsImmediateUtils.patch(
	rt: ImmediateRuntime_Jecs<any>,
	entity: Jecst.Entity,
	component: Jecst.Id<any>,
	partialData: { any }
)
	local data = rt.world:get(entity, component)
	if not data then
		return
	end
	for key, value in partialData do
		data[key] = value
	end
	rt.world:set(entity, component, data)
end

function JecsImmediateUtils._attachCallbackTables(
	world: Jecst.World,
	fullComponentDictionary: JecsComponentDictionary,
	component: Jecst.Id<any>
)
	world:set(component, fullComponentDictionary._ChangeCallbacks, {
		_counter = 0,
		callbacks = {},
	})
	world:set(component, fullComponentDictionary._AddCallbacks, {
		_counter = 0,
		callbacks = {},
	})
	world:set(component, fullComponentDictionary._RemoveCallbacks, {
		_counter = 0,
		callbacks = {},
	})
end

function JecsImmediateUtils._bindComponentLifecycle(
	world: Jecst.World,
	fullComponentDictionary: JecsComponentDictionary,
	component: Jecst.Id<any>
)
	JecsImmediateUtils._forwardLifecycleHook(world, component, Jecs.OnChange, fullComponentDictionary._ChangeCallbacks)
	JecsImmediateUtils._forwardLifecycleHook(world, component, Jecs.OnAdd, fullComponentDictionary._AddCallbacks)
	JecsImmediateUtils._forwardLifecycleHook(world, component, Jecs.OnRemove, fullComponentDictionary._RemoveCallbacks)
end

function JecsImmediateUtils._forwardLifecycleHook(
	world: Jecst.World,
	component: Jecst.Id<any>,
	lifecycleHook: Jecst.Id<any>,
	callbacksComponent: Jecst.Id<any>
)
	world:set(component, lifecycleHook, function(entity, id, data)
		local callbackTable = world:get(id, callbacksComponent)
		if callbackTable then
			for _key, callback in pairs(callbackTable.callbacks) do
				callback(entity, id, data)
			end
		end
	end)
end

function JecsImmediateUtils._clearCallbacksOnRemove(world: Jecst.World, callbacksComponent: Jecst.Id<any>)
	world:set(callbacksComponent, Jecs.OnRemove, function(entity)
		local callbackTable = world:get(entity, callbacksComponent)
		if callbackTable then
			table.clear(callbackTable.callbacks)
			table.clear(callbackTable)
		end
	end)
end

function JecsImmediateUtils._addCallback(
	callbackTable,
	kind: string,
	component: Jecst.Id<any>,
	callback: (...any) -> (),
	key: any?
)
	assert(callbackTable, `{kind} callbacks not found for component: {component}`)
	assert(callbackTable.callbacks, `{kind} callbacks not found for component: {component}`)
	assert(callbackTable._counter ~= nil, `{kind} callbacks counter not found for component: {component}`)

	if not key then
		key = callbackTable._counter
		callbackTable._counter += 1
	end
	callbackTable.callbacks[key] = callback

	return function()
		callbackTable.callbacks[key] = nil
	end
end

return JecsImmediateUtils
