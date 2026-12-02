--!strict
--[=[
	@class GameConfigBase
]=]

local require = require(script.Parent.loader).load(script)

local AttributeValue = require("AttributeValue")
local BaseObject = require("BaseObject")
local Brio = require("Brio")
local GameConfigAssetBase = require("GameConfigAssetBase")
local GameConfigAssetTypeUtils = require("GameConfigAssetTypeUtils")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigConstants = require("GameConfigConstants")
local GameConfigUtils = require("GameConfigUtils")
local Observable = require("Observable")
local ObservableMapSet = require("ObservableMapSet")
local Rx = require("Rx")
local RxBinderUtils = require("RxBinderUtils")
local RxBrioUtils = require("RxBrioUtils")
local RxInstanceUtils = require("RxInstanceUtils")

local GameConfigBase = setmetatable({}, BaseObject)
GameConfigBase.ClassName = "GameConfigBase"
GameConfigBase.__index = GameConfigBase

type GameConfigAssetType = GameConfigAssetTypes.GameConfigAssetType
type ObservableMapSet<K, V> = ObservableMapSet.ObservableMapSet<K, V>
type GameConfigAssetBase = GameConfigAssetBase.GameConfigAssetBase

export type GameConfigBase =
	typeof(setmetatable(
		{} :: {
			_obj: Folder,
			_setupObservation: boolean,
			_gameConfigBindersServer: any,
			_gameId: AttributeValue.AttributeValue<number>,
			_assetConfigsByType: any,
			_assetConfigsByKeyByType: {
				[GameConfigAssetType]: any,
			},
			_assetConfigsByIdByType: {
				[GameConfigAssetType]: any,
			},
			_assetConfigsByKey: any,
			_assetConfigsById: any,
		},
		{} :: typeof({ __index = GameConfigBase })
	))
	& BaseObject.BaseObject

--[=[
	Constructs a new game config.
	@param folder
	@return GameConfigBase
]=]
function GameConfigBase.new(folder: Folder): GameConfigBase
	local self = setmetatable(BaseObject.new(folder) :: any, GameConfigBase)

	self._gameId = AttributeValue.new(self._obj, GameConfigConstants.GAME_ID_ATTRIBUTE, game.GameId)

	self._assetConfigsByType = self._maid:Add(ObservableMapSet.new())
	self._assetConfigsByKey = self._maid:Add(ObservableMapSet.new())
	self._assetConfigsById = self._maid:Add(ObservableMapSet.new())

	self._assetConfigsByKeyByType = {}
	self._assetConfigsByIdByType = {}

	for _, assetType in GameConfigAssetTypes:GetMap() do
		self._assetConfigsByKeyByType[assetType] = self._maid:Add(ObservableMapSet.new())
		self._assetConfigsByIdByType[assetType] = self._maid:Add(ObservableMapSet.new())

		self._maid:GiveTask(self._assetConfigsByType:ObserveItemsForKeyBrio(assetType):Subscribe(function(brio)
			if brio:IsDead() then
				return
			end

			local gameAssetConfig = brio:GetValue()
			local maid = brio:ToMaid()

			maid:GiveTask(
				self._assetConfigsByKeyByType[assetType]:Push(gameAssetConfig:ObserveAssetKey(), gameAssetConfig)
			)
			maid:GiveTask(
				self._assetConfigsByIdByType[assetType]:Push(gameAssetConfig:ObserveAssetId(), gameAssetConfig)
			)
		end))
	end

	return self
end

--[=[
	Gets the current folder
	@return Instance
]=]
function GameConfigBase.GetFolder(self: GameConfigBase): Folder
	return self._obj
end

--[=[
	Returns an array of all the assets of that type underneath this config
	@return { GameConfigAssetBase }
]=]
function GameConfigBase.GetAssetsOfType(self: GameConfigBase, assetType: GameConfigAssetType): { GameConfigAssetBase }
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")

	return self._assetConfigsByType:GetListForKey(assetType)
end

--[=[
	Returns an array of all the assets of that type underneath this config
	@param assetType
	@param assetKey
	@return { GameConfigAssetBase }
]=]
function GameConfigBase.GetAssetsOfTypeAndKey(self: GameConfigBase, assetType: GameConfigAssetType, assetKey: string)
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(assetKey) == "string", "Bad assetKey")

	return self._assetConfigsByKeyByType[assetType]:GetListForKey(assetKey)
end

--[=[
	Returns an array of all the assets of that type underneath this config
	@param assetType
	@param assetId
	@return { GameConfigAssetBase }
]=]
function GameConfigBase.GetAssetsOfTypeAndId(self: GameConfigBase, assetType: GameConfigAssetType, assetId: number)
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(assetId) == "number", "Bad assetId")

	return self._assetConfigsByIdByType[assetType]:GetListForKey(assetId)
end

--[=[
	Returns an observable matching these types and the key
	@param assetType
	@param assetKey
	@return Observable<Brio<GameConfigAssetBase>>
]=]
function GameConfigBase.ObserveAssetByTypeAndKeyBrio(
	self: GameConfigBase,
	assetType: GameConfigAssetType,
	assetKey: string
): Observable.Observable<Brio.Brio<GameConfigAssetBase>>
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(assetKey) == "string", "Bad assetKey")

	return self._assetConfigsByKeyByType[assetType]:ObserveItemsForKeyBrio(assetKey)
end

--[=[
	Returns an observable matching these types and the id
	@param assetType
	@param assetId
	@return Observable<Brio<GameConfigAssetBase>>
]=]
function GameConfigBase.ObserveAssetByTypeAndIdBrio(
	self: GameConfigBase,
	assetType: GameConfigAssetType,
	assetId: number
): Observable.Observable<Brio.Brio<GameConfigAssetBase>>
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(assetId) == "number", "Bad assetId")

	return self._assetConfigsByIdByType[assetType]:ObserveItemsForKeyBrio(assetId)
end

--[=[
	Observes all matching assets of this id
	@param assetId
	@return Observable<Brio<GameConfigAssetBase>>
]=]
function GameConfigBase.ObserveAssetByIdBrio(
	self: GameConfigBase,
	assetId: number
): Observable.Observable<Brio.Brio<GameConfigAssetBase>>
	assert(type(assetId) == "number", "Bad assetId")

	return self._assetConfigsById:ObserveItemsForKeyBrio(assetId)
end

--[=[
	Observes all matching assets of this key
	@param assetKey
	@return Observable<Brio<GameConfigAssetBase>>
]=]
function GameConfigBase.ObserveAssetByKeyBrio(
	self: GameConfigBase,
	assetKey: string
): Observable.Observable<Brio.Brio<GameConfigAssetBase>>
	assert(type(assetKey) == "string", "Bad assetKey")

	return self._assetConfigsByKey:ObserveItemsForKeyBrio(assetKey)
end

--[=[
	Observes all matching assets of this type
	@param assetType
	@return Observable<Brio<GameConfigAssetBase>>
]=]
function GameConfigBase.ObserveAssetByTypeBrio(
	self: GameConfigBase,
	assetType: GameConfigAssetType
): Observable.Observable<Brio.Brio<GameConfigAssetBase>>
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")

	return self._assetConfigsByType:ObserveItemsForKeyBrio(assetType)
end

--[=[
	Initializes the observation. Should be called by the class inheriting this object.
]=]
function GameConfigBase.InitObservation(self: GameConfigBase)
	if self._setupObservation then
		return
	end

	self._setupObservation = true

	local observables = {}
	for _, assetType in GameConfigAssetTypes:GetMap() do
		table.insert(
			observables,
			self:_observeAssetFolderBrio(assetType :: GameConfigAssetType):Pipe({
				RxBrioUtils.switchMapBrio(function(folder)
					return RxBinderUtils.observeBoundChildClassBrio(self:GetGameConfigAssetBinder(), folder)
				end),
			})
		)
	end

	self._maid:GiveTask(Rx.merge(observables):Subscribe(function(brio)
		if brio:IsDead() then
			return
		end

		local gameAssetConfig = brio:GetValue()
		local maid = brio:ToMaid()

		maid:GiveTask(self._assetConfigsByType:Push(gameAssetConfig:ObserveAssetType(), gameAssetConfig))
		maid:GiveTask(self._assetConfigsByKey:Push(gameAssetConfig:ObserveAssetKey(), gameAssetConfig))
		maid:GiveTask(self._assetConfigsById:Push(gameAssetConfig:ObserveAssetId(), gameAssetConfig))
	end))
end

function GameConfigBase._observeAssetFolderBrio(self: GameConfigBase, assetType: GameConfigAssetType)
	return GameConfigUtils.observeAssetFolderBrio(self._obj, assetType)
end

--[=[
	Returns the game id for this profile.
	@return Observable<number>
]=]
function GameConfigBase.ObserveGameId(self: GameConfigBase): Observable.Observable<number>
	return self._gameId:Observe()
end

--[=[
	Returns the game id
	@return number
]=]
function GameConfigBase.GetGameId(self: GameConfigBase): number?
	return self._gameId.Value
end

--[=[
	Returns this configuration's name
	@return string
]=]
function GameConfigBase.GetConfigName(self: GameConfigBase): string
	return self._obj.Name
end

--[=[
	Observes this configs name
	@return Observable<string>
]=]
function GameConfigBase.ObserveConfigName(self: GameConfigBase): Observable.Observable<string>
	return RxInstanceUtils.observeProperty(self._obj, "Name")
end

function GameConfigBase.GetGameConfigAssetBinder(_self: GameConfigBase)
	error("Not implemented")
end

return GameConfigBase
