--!strict
--[=[
	Holds sound effects to be applied

	@class SoundEffectsList
]=]

local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local Counter = require("Counter")
local Maid = require("Maid")
local MaidTaskUtils = require("MaidTaskUtils")
local Observable = require("Observable")
local ObservableList = require("ObservableList")
local Rx = require("Rx")
local Signal = require("Signal")
local ValueObject = require("ValueObject")

local SoundEffectsList = setmetatable({}, BaseObject)
SoundEffectsList.ClassName = "SoundEffectsList"
SoundEffectsList.__index = SoundEffectsList

export type SoundEffectApplier = (SoundGroup | Sound) -> MaidTaskUtils.MaidTask?

export type SoundEffectsList =
	typeof(setmetatable(
		{} :: {
			_effectList: ObservableList.ObservableList<SoundEffectApplier>,
			_appliedCount: Counter.Counter,
			_isActive: ValueObject.ValueObject<boolean>,
			_hasEffects: ValueObject.ValueObject<boolean>,
			IsActiveChanged: Signal.Signal<boolean>,
		},
		{} :: typeof({ __index = SoundEffectsList })
	))
	& BaseObject.BaseObject

function SoundEffectsList.new(): SoundEffectsList
	local self: SoundEffectsList = setmetatable(BaseObject.new() :: any, SoundEffectsList)

	self._effectList = self._maid:Add(ObservableList.new())
	self._appliedCount = self._maid:Add(Counter.new())

	self._isActive = self._maid:Add(ValueObject.new(false, "boolean"))
	self._hasEffects = self._maid:Add(ValueObject.new(false, "boolean"))

	self.IsActiveChanged = assert(self._isActive.Changed :: any, "No Changed")

	self._maid:GiveTask(Rx.combineLatest({
		appliedCount = self._appliedCount:Observe(),
		effectCount = self._effectList:ObserveCount(),
	}):Subscribe(function(state)
		self._hasEffects.Value = state.effectCount > 0
		self._isActive.Value = state.appliedCount > 0 or state.effectCount > 0
	end))

	return self
end

--[=[
	Returns whether the list has any effects.

	@return boolean
]=]
function SoundEffectsList.HasEffects(self: SoundEffectsList): boolean
	return self._hasEffects.Value
end

--[=[
	Observes whether the list has any effects.

	@return Observable<boolean>
]=]
function SoundEffectsList.ObserveHasEffects(self: SoundEffectsList): Observable.Observable<boolean>
	return self._hasEffects:Observe()
end

--[=[
	Returns whether the list has effects or is applied to any instance.

	@return boolean
]=]
function SoundEffectsList.IsActive(self: SoundEffectsList): boolean
	return self._isActive.Value
end

--[=[
	Pushes an effect that will be applied to every sound group or sound
	this list is applied to.

	@param effect (instance) -> MaidTask
	@return () -> () -- Cleanup call
]=]
function SoundEffectsList.PushEffect(self: SoundEffectsList, effect: SoundEffectApplier): () -> ()
	assert(type(effect) == "function", "Bad effect")

	return self._effectList:Add(effect)
end

--[=[
	Applies every effect in this list to the sound group or sound, until the
	returned cleanup is called or the instance is destroyed.

	@param instance SoundGroup | Sound
	@return () -> () -- Cleanup call
]=]
function SoundEffectsList.ApplyEffects(self: SoundEffectsList, instance: SoundGroup | Sound): () -> ()
	assert(typeof(instance) == "Instance" and (instance:IsA("SoundGroup") or instance:IsA("Sound")), "Bad instance")

	local topMaid = Maid.new()

	topMaid:Add(self._appliedCount:Add(1))

	topMaid:GiveTask(self._effectList:ObserveItemsBrio():Subscribe(function(brio)
		if brio:IsDead() then
			return
		end

		local maid, effect = brio:ToMaidAndValue()
		local cleanUpJob = effect(instance)

		if cleanUpJob then
			if not MaidTaskUtils.isValidTask(cleanUpJob) then
				error("[SoundEffectsList] - Effect did not return a valid cleanUpJob to cleanup")
			end

			maid:GiveTask(cleanUpJob)
		else
			warn("[SoundEffectsList] - Effect did not return any cleanup job (job is nil)")
		end
	end))

	topMaid:GiveTask(instance.Destroying:Connect(function()
		self._maid[topMaid] = nil
	end))

	self._maid[topMaid] = topMaid

	return function()
		self._maid[topMaid] = nil
	end
end

return SoundEffectsList
