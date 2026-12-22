--!strict
--[=[
	This service provides an interface to purchase produces, assets, and other
	marketplace items. This listens to events, handles requests between server and
	client, and takes in both assetKeys from GameConfigService, as well as
	assetIds.

	See [GameProductServiceClient] for the client equivalent. The API surface should be
	effectively the same between the two.

	@server
	@class GameProductService
]=]

local require = require(script.Parent.loader).load(script)

local GameConfigAssetTypeUtils = require("GameConfigAssetTypeUtils")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local Maid = require("Maid")
local Observable = require("Observable")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local ServiceBag = require("ServiceBag")
local Signal = require("Signal")

local GameProductService = {}
GameProductService.ServiceName = "GameProductService"

export type GameProductService = typeof(setmetatable(
	{} :: {
		_serviceBag: ServiceBag.ServiceBag,
		_maid: Maid.Maid,
		_gameProductDataService: any,

		GamePassPurchased: Signal.Signal<Player, number>,
		ProductPurchased: Signal.Signal<Player, number>,
		AssetPurchased: Signal.Signal<Player, number>,
		BundlePurchased: Signal.Signal<Player, number>,
		MembershipPurchased: Signal.Signal<Player, number>,
		SubscriptionPurchased: Signal.Signal<Player, number>,
	},
	{} :: typeof({ __index = GameProductService })
))

--[=[
	Initializes the service. Should be done via [ServiceBag]
	@param serviceBag ServiceBag
]=]
function GameProductService.Init(self: GameProductService, serviceBag: ServiceBag.ServiceBag): ()
	assert(not (self :: any)._serviceBag, "Already initialized")

	self._serviceBag = assert(serviceBag, "No serviceBag")
	self._maid = Maid.new()

	-- External
	self._serviceBag:GetService(require("GameConfigService"))
	self._serviceBag:GetService(require("CatalogSearchServiceCache"))
	self._serviceBag:GetService(require("ReceiptProcessingService"))
	self._serviceBag:GetService(require("CmdrService"))

	-- Internal
	self._gameProductDataService = self._serviceBag:GetService(require("GameProductDataService"))
	self._serviceBag:GetService(require("PlayerProductManager"))
	self._serviceBag:GetService((require :: any)("GameProductCmdrService"))

	-- Additional API for ergonomics
	self.GamePassPurchased = assert(self._gameProductDataService.GamePassPurchased, "No GamePassPurchased") -- :Fire(player, gamePassId)
	self.ProductPurchased = assert(self._gameProductDataService.ProductPurchased, "No ProductPurchased") -- :Fire(player, productId)
	self.AssetPurchased = assert(self._gameProductDataService.AssetPurchased, "No AssetPurchased") -- :Fire(player, assetId)
	self.BundlePurchased = assert(self._gameProductDataService.BundlePurchased, "No BundlePurchased") -- :Fire(player, bundleId)
	self.MembershipPurchased = assert(self._gameProductDataService.MembershipPurchased, "No MembershipPurchased") -- :Fire(player, assetId)
	self.SubscriptionPurchased = assert(self._gameProductDataService.SubscriptionPurchased, "No SubscriptionPurchased") -- :Fire(player, bundleId)
end

--[=[
	Fires when the specified player purchases an asset

	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Observable<>
]=]
function GameProductService.ObservePlayerAssetPurchased(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Observable.Observable<()>
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:ObservePlayerAssetPurchased(player, assetType, idOrKey)
end

--[=[
	Fires when any player purchases an asset

	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Observable<Player>
]=]
function GameProductService.ObserveAssetPurchased(
	self: GameProductService,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Observable.Observable<Player>
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:ObserveAssetPurchased(assetType, idOrKey)
end

--[=[
	Returns true if item has been purchased this session

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return boolean
]=]
function GameProductService.HasPlayerPurchasedThisSession(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): boolean
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:HasPlayerPurchasedThisSession(player, assetType, idOrKey)
end

--[=[
	Returns true if the prompt is open

	@param player Player
	@return Promise<boolean>
]=]
function GameProductService.PromisePlayerIsPromptOpen(
	self: GameProductService,
	player: Player
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(self._serviceBag, "Not initialized")

	return self._gameProductDataService:PromisePlayerIsPromptOpen(player)
end

--[=[
	Returns a promise that will resolve when all prompts are closed

	@param player Player
	@return Promise
]=]
function GameProductService.PromisePlayerPromptClosed(
	self: GameProductService,
	player: Player
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(self._serviceBag, "Not initialized")

	return self._gameProductDataService:PromisePlayerPromptClosed(player)
end

--[=[
	Prompts the user to purchase the asset, and returns true if purchased

	Resolves false for a developer product whose receipt isn't granted. If a retry grants it later,
	`ProductPurchased` fires.

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return boolean
]=]
function GameProductService.PromisePlayerPromptPurchase(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:PromisePromptPurchase(player, assetType, idOrKey)
end

--[=[
	Returns true if item has been purchased this session

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Promise<boolean>
]=]
function GameProductService.PromisePlayerOwnership(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:PromisePlayerOwnership(player, assetType, idOrKey)
end

--[=[
	Sets a server-authoritative override for the player's ownership of the asset. When set, the
	override wins over the cloud query and any session purchase, forcing ownership on (`true`) or off
	(`false`). Passing `nil` clears the override.

	The override is replicated read-only to the client and applied to every realm's ownership
	tracker, so it drives client-side ownership-gated UI. Useful for testing ownership-gated behavior
	(including paid-access games, which cannot be prompted in-experience) or granting access from a
	non-Roblox condition. Only the server may set it; the client has no setter, so a player can never
	grant themselves ownership.

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@param ownsAsset boolean?
	@return Promise
]=]
function GameProductService.SetPlayerOwnershipOverride(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number,
	ownsAsset: boolean?
): Promise.Promise<()>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")
	assert(type(ownsAsset) == "boolean" or ownsAsset == nil, "Bad ownsAsset")

	return self._gameProductDataService:SetPlayerOwnershipOverride(player, assetType, idOrKey, ownsAsset)
end

--[=[
	Clears any local ownership override for the asset, so ownership falls back to the cloud
	query. Equivalent to `SetPlayerOwnershipOverride(player, assetType, idOrKey, nil)`.

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Promise
]=]
function GameProductService.ClearPlayerOwnershipOverride(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Promise.Promise<()>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:ClearPlayerOwnershipOverride(player, assetType, idOrKey)
end

--[=[
	Checks if the asset is ownable and if it is, checks player ownership. Otherwise, it checks if the asset
	has been purchased this session. If the asset has not been purchased this session it prompts the user to
	purchase the item.

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Promise<boolean>
]=]
function GameProductService.PromisePlayerOwnershipOrPrompt(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Promise.Promise<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:PromisePlayerOwnershipOrPrompt(player, assetType, idOrKey)
end

--[=[
	Observes if the player owns this cloud asset or not

	@param player Player
	@param assetType GameConfigAssetType
	@param idOrKey string | number
	@return Observable<boolean>
]=]
function GameProductService.ObservePlayerOwnership(
	self: GameProductService,
	player: Player,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	idOrKey: string | number
): Observable.Observable<boolean>
	assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

	return self._gameProductDataService:ObservePlayerOwnership(player, assetType, idOrKey)
end

--[=[
	Restricts purchase prompting to the server. When enabled, clients can no longer
	prompt purchases directly via [GameProductServiceClient:PromisePromptPurchase] (it
	rejects); prompts must be initiated from the server, where the developer can validate
	the asset id. Defaults to disabled.

	Enabling this also makes the server verify gamepass purchases against the marketplace
	before granting them, instead of trusting the client's report that the prompt
	succeeded. The two travel together deliberately: a game that has moved prompting to
	the server is one that wants purchases established server-side.

	Be aware of what that verification costs. `UserOwnsGamePassAsync` answers from a cache
	held per server, so immediately after a real purchase it can still report the player
	does not own the pass -- and a purchase that fails to verify is granted nothing. Games
	whose flows depend on the pass being usable the instant the prompt closes should leave
	this disabled until they can tolerate that delay.

	@param enabled boolean
]=]
function GameProductService.SetServerOnlyPromptingEnabled(self: GameProductService, enabled: boolean)
	assert(type(enabled) == "boolean", "Bad enabled")

	self._gameProductDataService:SetServerOnlyPrompting(enabled)
end

--[=[
	Returns true if server-only prompting is enabled.

	@return boolean
]=]
function GameProductService.IsServerOnlyPromptingEnabled(self: GameProductService): boolean
	return self._gameProductDataService:GetServerOnlyPromptingValue().Value
end

--[=[
	Cleans up the game product service
]=]
function GameProductService.Destroy(self: GameProductService): ()
	self._maid:DoCleaning()
end

return GameProductService
