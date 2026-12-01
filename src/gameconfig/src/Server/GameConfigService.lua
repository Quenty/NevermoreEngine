--!strict
--[=[
	@class GameConfigService
]=]

local require = require(script.Parent.loader).load(script)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfigAssetTypeUtils = require("GameConfigAssetTypeUtils")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigAssetUtils = require("GameConfigAssetUtils")
local GameConfigConstants = require("GameConfigConstants")
local GameConfigPicker = require("GameConfigPicker")
local GameConfigServiceConstants = require("GameConfigServiceConstants")
local GameConfigUtils = require("GameConfigUtils")
local Maid = require("Maid")
local PreferredParentUtils = require("PreferredParentUtils")
local ServiceBag = require("ServiceBag")

local GameConfigService = {}
GameConfigService.ServiceName = "GameConfigService"

export type GameConfigService = typeof(setmetatable(
	{} :: {
		_serviceBag: ServiceBag.ServiceBag,
		_maid: Maid.Maid,
		_binders: any, -- Binders
		_configPicker: GameConfigPicker.GameConfigPicker,
		_getPreferredParent: () -> Instance,
		_started: boolean,
	},
	{} :: typeof({ __index = GameConfigService })
))

--[=[
	Initializes the configuration service. Should be done via [ServiceBag].
	@param serviceBag ServiceBag
]=]
function GameConfigService.Init(self: GameConfigService, serviceBag: ServiceBag.ServiceBag)
	assert(not (self :: any)._serviceBag, "Already initialized")
	self._serviceBag = assert(serviceBag, "No serviceBag")
	self._maid = Maid.new()

	-- External
	self._serviceBag:GetService(require("CmdrService"))
	self._serviceBag:GetService(require("MarketplaceServiceCache"))

	-- Internal
	self._serviceBag:GetService((require :: any)("GameConfigCommandService"))
	self._serviceBag:GetService(require("GameConfigDataService"))
	self._serviceBag:GetService(require("GameConfigTranslator"))
	self._binders = self._serviceBag:GetService(require("GameConfigBindersServer"))

	-- Setup picker
	self._configPicker = self._maid:Add(
		GameConfigPicker.new(
			self._serviceBag,
			(self._binders :: any).GameConfig,
			(self._binders :: any).GameConfigAsset
		)
	)

	self._getPreferredParent =
		PreferredParentUtils.createPreferredParentRetriever(ReplicatedStorage, "GameConfigs") :: any

	self._serviceBag:GetService(require("GameConfigDataService") :: any):SetConfigPicker(self._configPicker)
end

--[=[
	Starts the configuration service. Should be done via [ServiceBag].
]=]
function GameConfigService.Start(self: GameConfigService)
	assert(self._serviceBag, "Not initialized")
	self._started = true
end

--[=[
	Adds a new badge with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the badge
	@param badgeId number -- Cloud id
]=]
function GameConfigService.AddBadge(self: GameConfigService, assetKey: string, badgeId: number)
	self:AddTypedAsset(GameConfigAssetTypes.BADGE, assetKey, badgeId)
end

--[=[
	Adds a new product with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the product
	@param productId number -- Cloud id
]=]
function GameConfigService.AddProduct(self: GameConfigService, assetKey: string, productId: number)
	self:AddTypedAsset(GameConfigAssetTypes.PRODUCT, assetKey, productId)
end

--[=[
	Adds a new pass with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the pass
	@param passId number -- Cloud id
]=]
function GameConfigService.AddPass(self: GameConfigService, assetKey: string, passId: number)
	self:AddTypedAsset(GameConfigAssetTypes.PASS, assetKey, passId)
end

--[=[
	Adds a new place with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the place
	@param placeId number -- Cloud id
	@param priority number? -- Selection priority; higher wins on a key clash
]=]
function GameConfigService.AddPlace(self: GameConfigService, assetKey: string, placeId: number, priority: number?)
	return self:AddTypedAsset(GameConfigAssetTypes.PLACE, assetKey, placeId, priority)
end

--[=[
	Adds a new asset with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the asset
	@param assetId number -- Cloud id
]=]
function GameConfigService.AddAsset(self: GameConfigService, assetKey: string, assetId: number)
	self:AddTypedAsset(GameConfigAssetTypes.ASSET, assetKey, assetId)
end

--[=[
	Adds a new subscription with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the subscription
	@param subscriptionId number -- Cloud id
]=]
function GameConfigService.AddSubscription(self: GameConfigService, assetKey: string, subscriptionId: number)
	self:AddTypedAsset(GameConfigAssetTypes.SUBSCRIPTION, assetKey, subscriptionId)
end

--[=[
	Adds a new bundle with the key configured to the `assetKey`
	@param assetKey string -- Key name to use for the bundle
	@param bundleId number -- Cloud id
]=]
function GameConfigService.AddBundle(self: GameConfigService, assetKey: string, bundleId: number)
	self:AddTypedAsset(GameConfigAssetTypes.BUNDLE, assetKey, bundleId)
end

--[=[
	Adds a new asset with the specified type

	@param assetType GameConfigAssetType
	@param assetKey string -- Key name to use for the asset
	@param assetId number -- Cloud id
	@param priority number? -- Selection priority; higher wins on a key clash
]=]
function GameConfigService.AddTypedAsset(
	self: GameConfigService,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	assetKey: string,
	assetId: number,
	priority: number?
)
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(assetKey) == "string", "Bad assetKey")
	assert(type(assetId) == "number", "Bad assetId")
	assert(priority == nil or type(priority) == "number", "Bad priority")

	local gameConfig = self:_getOrCreateDefaultGameConfig()

	local existing = GameConfigUtils.findMatchingAsset(gameConfig, assetType, assetKey, assetId, priority)
	if existing then
		return existing
	end

	local asset = GameConfigAssetUtils.create(self._binders.GameConfigAsset, assetType, assetKey, assetId, priority)
	asset.Parent = GameConfigUtils.getOrCreateAssetFolder(gameConfig, assetType)

	return asset
end

--[=[
	Gets the current config picker

	@return GameConfigPicker
]=]
function GameConfigService.GetConfigPicker(self: GameConfigService)
	return self._configPicker
end

--[=[
	Returns the preferred parent for the configuration service

	@return Instance
]=]
function GameConfigService.GetPreferredParent(self: GameConfigService)
	return self._getPreferredParent()
end

function GameConfigService._getOrCreateDefaultGameConfig(self: GameConfigService)
	for _, item in self._binders.GameConfig:GetAll() do
		if item:GetGameId() == game.GameId then
			return item:GetFolder()
		end
	end

	local preferredParent = self:GetPreferredParent()
	local unbound = self:_findUnboundDefaultGameConfig(preferredParent)
	if unbound then
		self._binders.GameConfig:Bind(unbound)
		return unbound
	end

	local config = GameConfigUtils.create(self._binders.GameConfig, game.GameId)
	config.Name = GameConfigServiceConstants.DEFAULT_CONFIG_NAME
	config.Parent = preferredParent

	return config
end

function GameConfigService._findUnboundDefaultGameConfig(_self: GameConfigService, preferredParent: Instance): Folder?
	local existing = preferredParent:FindFirstChild(GameConfigServiceConstants.DEFAULT_CONFIG_NAME)
	if
		existing
		and existing:IsA("Folder")
		and existing:GetAttribute(GameConfigConstants.GAME_ID_ATTRIBUTE) == game.GameId
	then
		return existing
	end

	return nil
end

--[=[
	Cleans up the configuration service. Should be done via [ServiceBag].
]=]
function GameConfigService.Destroy(self: GameConfigService)
	self._maid:DoCleaning()
end

return GameConfigService
