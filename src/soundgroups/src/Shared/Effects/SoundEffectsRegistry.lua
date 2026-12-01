--!strict
--[=[
	Allows us to independently apply sound effects to both sound groups and to
	individual sounds.

	@class SoundEffectsRegistry
]=]

local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local Brio = require("Brio")
local Maid = require("Maid")
local Observable = require("Observable")
local ObservableMap = require("ObservableMap")
local ObservableSet = require("ObservableSet")
local SoundEffectsList = require("SoundEffectsList")
local SoundGroupPathUtils = require("SoundGroupPathUtils")

local SoundEffectsRegistry = setmetatable({}, BaseObject)
SoundEffectsRegistry.ClassName = "SoundEffectsRegistry"
SoundEffectsRegistry.__index = SoundEffectsRegistry

export type SoundEffectsRegistry =
	typeof(setmetatable(
		{} :: {
			_effectListByPath: ObservableMap.ObservableMap<string, SoundEffectsList.SoundEffectsList>,
			_activeEffectsPathSet: ObservableSet.ObservableSet<string>,
		},
		{} :: typeof({ __index = SoundEffectsRegistry })
	))
	& BaseObject.BaseObject

function SoundEffectsRegistry.new(): SoundEffectsRegistry
	local self: SoundEffectsRegistry = setmetatable(BaseObject.new() :: any, SoundEffectsRegistry)

	self._effectListByPath = self._maid:Add(ObservableMap.new())
	self._activeEffectsPathSet = self._maid:Add(ObservableSet.new())

	return self
end

--[=[
	Pushes an effect that is applied to every sound group or sound at the given path.

	@param soundGroupPath string
	@param effect SoundEffectApplier
	@return () -> () -- Cleanup call
]=]
function SoundEffectsRegistry.PushEffect(
	self: SoundEffectsRegistry,
	soundGroupPath: string,
	effect: SoundEffectsList.SoundEffectApplier
): () -> ()
	assert(SoundGroupPathUtils.isSoundGroupPath(soundGroupPath), "Bad soundGroupPath")
	assert(type(effect) == "function", "Bad effect")

	local effectsList = self:_getOrCreateEffectList(soundGroupPath)
	return effectsList:PushEffect(effect)
end

--[=[
	Applies the effects pushed at the given path to the instance, until the returned cleanup is called.

	@param soundGroupPath string
	@param instance SoundGroup | Sound
	@return () -> () -- Cleanup call
]=]
function SoundEffectsRegistry.ApplyEffects(
	self: SoundEffectsRegistry,
	soundGroupPath: string,
	instance: SoundGroup | Sound
): () -> ()
	assert(SoundGroupPathUtils.isSoundGroupPath(soundGroupPath), "Bad soundGroupPath")
	assert(typeof(instance) == "Instance" and (instance:IsA("SoundGroup") or instance:IsA("Sound")), "Bad instance")

	local effectsList = self:_getOrCreateEffectList(soundGroupPath)
	return effectsList:ApplyEffects(instance)
end

--[=[
	Observes every path that currently has effects pushed to it.

	@return Observable<Brio<string>>
]=]
function SoundEffectsRegistry.ObserveActiveEffectsPathBrios(
	self: SoundEffectsRegistry
): Observable.Observable<Brio.Brio<string>>
	return self._activeEffectsPathSet:ObserveItemsBrio() :: any
end

function SoundEffectsRegistry._getOrCreateEffectList(
	self: SoundEffectsRegistry,
	soundGroupPath: string
): SoundEffectsList.SoundEffectsList
	assert(SoundGroupPathUtils.isSoundGroupPath(soundGroupPath), "Bad soundGroupPath")

	local found = self._effectListByPath:Get(soundGroupPath)
	if found then
		return found
	end

	local maid = Maid.new()

	local soundEffectsList = maid:Add(SoundEffectsList.new())

	maid:GiveTask(soundEffectsList.IsActiveChanged:Connect(function()
		if not soundEffectsList:IsActive() then
			self._maid[soundEffectsList] = nil
		end
	end))
	maid:GiveTask(soundEffectsList:ObserveHasEffects():Subscribe(function(hasEffects)
		if hasEffects then
			maid._current = self._activeEffectsPathSet:Add(soundGroupPath)
		else
			maid._current = nil
		end
	end))

	self._maid[soundEffectsList] = maid

	maid:Add(self._effectListByPath:Set(soundGroupPath, soundEffectsList))

	return soundEffectsList
end

return SoundEffectsRegistry
