--!strict
--[=[
	See [PlayerProductManager] and [PlayerProductManagerClient]

	@class PlayerProductManagerBase
]=]

local require = require(script.Parent.loader).load(script)

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local BaseObject = require("BaseObject")
local GameConfigAssetTypeUtils = require("GameConfigAssetTypeUtils")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigDataService = require("GameConfigDataService")
local MarketplaceUtils = require("MarketplaceUtils")
local Observable = require("Observable")
local PlayerAssetMarketTracker = require("PlayerAssetMarketTracker")
local PlayerAssetMarketTrackerInterface = require("PlayerAssetMarketTrackerInterface")
local PlayerAssetOwnershipTracker = require("PlayerAssetOwnershipTracker")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local Rx = require("Rx")
local ServiceBag = require("ServiceBag")
local String = require("String")
local TieRealmService = require("TieRealmService")

local PlayerProductManagerBase = setmetatable({}, BaseObject)
PlayerProductManagerBase.ClassName = "PlayerProductManagerBase"
PlayerProductManagerBase.__index = PlayerProductManagerBase

export type PlayerProductManagerBase =
	typeof(setmetatable(
		{} :: {
			_serviceBag: ServiceBag.ServiceBag,
			_obj: Player,
			_player: Player,
			_tieRealmService: TieRealmService.TieRealmService,
			_gameConfigDataService: GameConfigDataService.GameConfigDataService,
			_configPicker: any,
			_assetMarketTrackers: {
				[GameConfigAssetTypes.GameConfigAssetType]: PlayerAssetMarketTracker.PlayerAssetMarketTracker,
			},
			_ownershipTrackers: {
				[GameConfigAssetTypes.GameConfigAssetType]: PlayerAssetOwnershipTracker.PlayerAssetOwnershipTracker,
			},
			_observeNextNoPromptOpen: Observable.Observable<boolean>?,
		},
		{} :: typeof({ __index = PlayerProductManagerBase })
	))
	& BaseObject.BaseObject

--[=[
	Constructs a new PlayerProductManagerBase, which provides helper methods for
	the PlayerProductManager.

	@param player Player
	@param serviceBag ServiceBag
	@return PlayerProductManagerBase
]=]
function PlayerProductManagerBase.new(player: Player, serviceBag: ServiceBag.ServiceBag): PlayerProductManagerBase
	local self: PlayerProductManagerBase = setmetatable(BaseObject.new(player) :: any, PlayerProductManagerBase)

	self._player = assert(player, "No player")

	self._serviceBag = assert(serviceBag, "No serviceBag")
	self._tieRealmService = self._serviceBag:GetService(TieRealmService :: any)
	self._gameConfigDataService = self._serviceBag:GetService(GameConfigDataService :: any)

	self._configPicker = self._gameConfigDataService:GetConfigPicker()

	self._assetMarketTrackers = {}
	self._ownershipTrackers = {}

	local asset = self:_addAssetTracker(GameConfigAssetTypes.ASSET)
	local bundle = self:_addAssetTracker(GameConfigAssetTypes.BUNDLE)
	local pass = self:_addAssetTracker(GameConfigAssetTypes.PASS)
	local product = self:_addAssetTracker(GameConfigAssetTypes.PRODUCT)
	local subscription = self:_addAssetTracker(GameConfigAssetTypes.SUBSCRIPTION)
	local membership = self:_addAssetTracker(GameConfigAssetTypes.MEMBERSHIP)

	-- Paid-access games can be owned but cannot be prompted in-experience, so the market
	-- tracker is created non-promptable. There's no purchase signal to listen for either.
	self:_addAssetTracker(GameConfigAssetTypes.GAME, false)

	-- Some assets can be owned and thus, are reflected here
	local passOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.PASS)
	local assetOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.ASSET)
	local bundleOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.BUNDLE)
	local subscriptionOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.SUBSCRIPTION)
	local membershipOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.MEMBERSHIP)
	local gameOwnership = self:_addOwnershipTracker(GameConfigAssetTypes.GAME)

	-- Prompt
	self._maid:GiveTask(asset.ShowPromptRequested:Connect(function(assetId)
		MarketplaceService:PromptPurchase(self._player, assetId)
	end))
	self._maid:GiveTask(bundle.ShowPromptRequested:Connect(function(bundleId)
		MarketplaceService:PromptBundlePurchase(self._player, bundleId)
	end))
	self._maid:GiveTask(pass.ShowPromptRequested:Connect(function(gamePassId)
		if PlayerMock.isMock(self._player) then
			-- The engine cannot prompt a mock; answer a frame later with the decision injected
			-- through [PlayerMock.writeLookup] (default: declined), routed through the same
			-- handler the engine's PromptGamePassPurchaseFinished would reach.
			local isPurchased =
				PlayerMock.callMethod(self._player, "MarketplaceService.PromptGamePassPurchase", gamePassId)
			self._maid:GiveTask(task.defer(function()
				(self :: any):_handleGamePassPromptFinished(gamePassId, isPurchased)
			end))
			return
		end

		MarketplaceService:PromptGamePassPurchase(self._player, gamePassId)
	end))
	self._maid:GiveTask(product.ShowPromptRequested:Connect(function(productId)
		if PlayerMock.isMock(self._player) then
			local isPurchased =
				PlayerMock.callMethod(self._player, "MarketplaceService.PromptProductPurchase", productId)
			self._maid:GiveTask(task.defer(function()
				(self :: any):_handleProductPromptFinished(productId, isPurchased)
			end))
			return
		end

		MarketplaceService:PromptProductPurchase(self._player, productId)
	end))
	self._maid:GiveTask(subscription.ShowPromptRequested:Connect(function(subscriptionId)
		MarketplaceService:PromptSubscriptionPurchase(self._player, subscriptionId)
	end))

	self._maid:GiveTask(membership.ShowPromptRequested:Connect(function(membershipType: any)
		-- TODO: membershipType is not a number and checking is wrong

		if membershipType == Enum.MembershipType.Premium then
			MarketplaceService:PromptPremiumPurchase(self._player)
		else
			warn(
				string.format(
					"[PlayerProductManagerBase] - Unsure how to prompt for membershipType %q",
					tostring(membershipType)
				)
			)
		end
	end))

	membershipOwnership:SetQueryOwnershipCallback(function(membershipType)
		local playerMembershipType = if PlayerMock.isMock(self._player)
			then PlayerMock.read(self._player, "MembershipType")
			else self._player.MembershipType
		return Promise.resolved(playerMembershipType == membershipType)
	end)

	-- Everything below asks the cloud, which a client may only do about its own player (see
	-- _canQueryCloudOwnership). Left unwired otherwise, so an unanswerable query rejects naming the
	-- missing callback rather than spending a doomed request per player per asset. Membership is wired
	-- above either way: it reads a replicated property rather than asking anybody.
	if not self:_canQueryCloudOwnership() then
		return self
	end

	-- Configure gamepass to be a bit special
	passOwnership:SetQueryOwnershipCallback(function(gamePassId)
		local userId = if PlayerMock.isMock(self._player)
			then PlayerMock.read(self._player, "UserId")
			else self._player.UserId

		return MarketplaceUtils.promiseUserOwnsGamePass(userId, gamePassId)
	end)

	-- Configure assets too
	assetOwnership:SetQueryOwnershipCallback(function(assetId)
		-- NOTE: client overrides these to bulk operations
		return MarketplaceUtils.promisePlayerOwnsAsset(self._player, assetId)
	end)

	bundleOwnership:SetQueryOwnershipCallback(function(bundleId)
		-- NOTE: client overrides these to bulk operations
		return MarketplaceUtils.promisePlayerOwnsBundle(self._player, bundleId)
	end)

	subscriptionOwnership:SetQueryOwnershipCallback(function(subscriptionId)
		return MarketplaceUtils.promiseUserSubscriptionStatus(self._player, subscriptionId):Then(function(status)
			return status.IsSubscribed == true
		end)
	end)

	-- Paid-access game ownership is queried through PlayerOwnsAssetAsync
	gameOwnership:SetQueryOwnershipCallback(function(assetId)
		return MarketplaceUtils.promisePlayerOwnsAssetAsync(self._player, assetId)
	end)

	return self
end

--[=[
	Whether this realm can ask the cloud about this player's ownership.

	A client process may only ask about its own player: UserOwnsGamePassAsync refuses outright ("can only
	query local player") and the inventory endpoints answer HTTP 403. It holds a manager for everybody
	regardless -- the PlayerProductManager tag replicates, so the binder builds one per player -- so
	wiring the queries there spends a request per player per asset to reach the same refusal every time.

	Asked of the process rather than of the tie realm, because the engine's restriction is the process's:
	a bag told it is [TieRealms].SHARED is still a client where a marketplace call is concerned, and
	[PlayerProductManagerClient] gates its bulk-purchase listener on RunService for the same reason.

	Ownership overrides are unaffected: they replicate and short-circuit the query, so a client still
	answers for another player wherever the server has said something (see [PlayerAssetOwnershipTracker]).

	A [PlayerMock] never reaches the engine -- its ownership is read through PlayerMock.readLookup -- so a
	simulated player stays answerable anywhere, which is what lets a headless test drive ownership for
	players other than the one standing in for the local one.

	@return boolean
	@private
]=]
function PlayerProductManagerBase._canQueryCloudOwnership(self: PlayerProductManagerBase): boolean
	if not PlayerProductManagerBase._isClientProcess() then
		return true
	end

	if PlayerMock.isMock(self._player) then
		return true
	end

	local localPlayer = Players.LocalPlayer or PlayerMock.getMockedLocalPlayer()

	-- No local player to be is not a client to speak for: left able to ask, rather than unwiring
	-- ownership for the very player this manager is about.
	return localPlayer == nil or self._player == localPlayer
end

--[[
	Whether this is a client process, behind a seam because a test needs to drive both: --cloud runs
	server-side, where the client branch would otherwise be unreachable. Mirrors
	[TeleportServiceUtils]._isServer, which exists for the same reason.
]]
function PlayerProductManagerBase._isClientProcess(): boolean
	return RunService:IsClient() and not RunService:IsServer()
end

--[=[
	Applies a gamepass prompt result to this realm's tracker, exactly as the engine's
	PromptGamePassPurchaseFinished handler would. Only invoked for a [PlayerMock] (see the
	ShowPromptRequested mock branch); [PlayerProductManagerClient] overrides this to also
	forward the result to the server over remoting, matching its engine handler.

	@param gamePassId number
	@param isPurchased boolean
]=]
function PlayerProductManagerBase._handleGamePassPromptFinished(
	self: PlayerProductManagerBase,
	gamePassId: number,
	isPurchased: boolean
)
	local tracker = self:GetAssetTrackerOrError(GameConfigAssetTypes.PASS) :: any
	tracker:HandlePromptClosedEvent(gamePassId)
	tracker:HandlePurchaseEvent(gamePassId, isPurchased)
end

--[=[
	Applies a developer product prompt result to this realm's tracker. An accepted prompt only closes here,
	since the purchase is reported from the receipt. [PlayerProductManagerClient] overrides this to also
	forward the result to the server.

	@param productId number
	@param isPurchased boolean
]=]
function PlayerProductManagerBase._handleProductPromptFinished(
	self: PlayerProductManagerBase,
	productId: number,
	isPurchased: boolean
)
	local tracker = self:GetAssetTrackerOrError(GameConfigAssetTypes.PRODUCT) :: any
	tracker:HandlePromptClosedEvent(productId)

	if not isPurchased then
		tracker:HandlePurchaseEvent(productId, false)
	end
end

function PlayerProductManagerBase.ExportMarketTrackers(self: PlayerProductManagerBase, parent)
	for assetType: GameConfigAssetTypes.GameConfigAssetType, assetMarketTracker in self._assetMarketTrackers do
		local folder = self._maid:Add(Instance.new("Folder"))
		folder.Name = String.toCamelCase(GameConfigAssetTypeUtils.getPlural(assetType))
		folder.Archivable = false

		self._maid:Add(
			PlayerAssetMarketTrackerInterface:Implement(folder, assetMarketTracker, self._tieRealmService:GetTieRealm())
		)

		folder.Parent = parent
	end
end

--[=[
	Gets the current player
	@return Player
]=]
function PlayerProductManagerBase.GetPlayer(self: PlayerProductManagerBase): Player
	return self._obj
end

--[=[
	Returns true if the asset type can be owned
	@param assetType GameConfigAssetType
	@return PlayerAssetMarketTracker
]=]
function PlayerProductManagerBase.IsOwnable(self: PlayerProductManagerBase, assetType): boolean
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")

	return self._ownershipTrackers[assetType] ~= nil
end

--[=[
	Returns true if any prompt is open

	@return boolean
]=]
function PlayerProductManagerBase.IsPromptOpen(self: PlayerProductManagerBase): boolean
	for _, assetTracker: any in self._assetMarketTrackers do
		if assetTracker:IsPromptOpen() then
			return true
		end
	end

	return false
end

--[=[
	Promises that no prompt is open

	@return Promise
]=]
function PlayerProductManagerBase.PromisePlayerPromptClosed(self: PlayerProductManagerBase): Promise.Promise<()>
	if not self:IsPromptOpen() then
		return Promise.resolved()
	end

	if self._observeNextNoPromptOpen then
		return Rx.toPromise(self._observeNextNoPromptOpen :: any)
	end

	local observeOpenCounts = {}

	for assetType, assetTracker: any in self._assetMarketTrackers do
		observeOpenCounts[assetType] = assetTracker:ObservePromptOpenCount()
	end

	self._observeNextNoPromptOpen = Rx.combineLatest(observeOpenCounts):Pipe({
		Rx.map(function(state)
			for _, item in state do
				if item > 0 then
					return false
				end
			end

			return true
		end) :: any,
		Rx.where(function(value)
			return value
		end) :: any,
		Rx.distinct() :: any,
		Rx.share() :: any,
	}) :: any

	return Rx.toPromise(self._observeNextNoPromptOpen :: any)
end

--[=[
	Gets the current asset tracker

	@param assetType GameConfigAssetType
	@return PlayerAssetMarketTracker
]=]
function PlayerProductManagerBase.GetAssetTrackerOrError(
	self: PlayerProductManagerBase,
	assetType: GameConfigAssetTypes.GameConfigAssetType
): PlayerAssetMarketTracker.PlayerAssetMarketTracker
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")

	local assetTracker = self._assetMarketTrackers[assetType]
	if not assetTracker then
		error(string.format("No assetTracker for assetType %q", assetType))
	end
	return assetTracker
end

--[=[
	Gets the current asset tracker

	@param assetType GameConfigAssetType
	@return PlayerAssetMarketTracker
]=]
function PlayerProductManagerBase.GetOwnershipTrackerOrError(
	self: PlayerProductManagerBase,
	assetType: GameConfigAssetTypes.GameConfigAssetType
): PlayerAssetOwnershipTracker.PlayerAssetOwnershipTracker
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")

	local assetTracker = self._ownershipTrackers[assetType]
	if not assetTracker then
		error(string.format("No ownership tracker for assetType %q", assetType))
	end
	return assetTracker
end

function PlayerProductManagerBase._addOwnershipTracker(
	self: PlayerProductManagerBase,
	assetType: GameConfigAssetTypes.GameConfigAssetType
): PlayerAssetOwnershipTracker.PlayerAssetOwnershipTracker
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(not self._ownershipTrackers[assetType], "Already have ownership tracker")

	local marketAssetTracker = self:GetAssetTrackerOrError(assetType)

	local ownershipTracker =
		self._maid:Add(PlayerAssetOwnershipTracker.new(self._player, self._configPicker, assetType, marketAssetTracker))
	marketAssetTracker:SetOwnershipTracker(ownershipTracker)

	self._ownershipTrackers[assetType] = ownershipTracker

	return ownershipTracker
end

function PlayerProductManagerBase._addAssetTracker(
	self: PlayerProductManagerBase,
	assetType: GameConfigAssetTypes.GameConfigAssetType,
	promptable: boolean?
): PlayerAssetMarketTracker.PlayerAssetMarketTracker
	assert(GameConfigAssetTypeUtils.isAssetType(assetType), "Bad assetType")
	assert(not self._assetMarketTrackers[assetType], "Already have tracker")

	local assetMarketTracker = self._maid:Add(PlayerAssetMarketTracker.new(assetType, function(idOrKey)
		assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

		return self._configPicker:ToAssetId(assetType, idOrKey)
	end, function(idOrKey)
		assert(type(idOrKey) == "number" or type(idOrKey) == "string", "Bad idOrKey")

		return self._configPicker:ObserveToAssetIdBrio(assetType, idOrKey)
	end, promptable))

	self._assetMarketTrackers[assetType] = assetMarketTracker

	return assetMarketTracker
end

return PlayerProductManagerBase
