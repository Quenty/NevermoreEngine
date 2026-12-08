--!strict
--[=[
	@class GameConfigAssetTypeUtils
]=]

local require = require(script.Parent.loader).load(script)

local GameConfigAssetTypes = require("GameConfigAssetTypes")

local PLURAL_BY_ASSET_TYPE: { [GameConfigAssetTypes.GameConfigAssetType]: string } = {
	[GameConfigAssetTypes.BADGE] = "badges",
	[GameConfigAssetTypes.PRODUCT] = "products",
	[GameConfigAssetTypes.PASS] = "passes",
	[GameConfigAssetTypes.PLACE] = "places",
	[GameConfigAssetTypes.GAME] = "games",
	[GameConfigAssetTypes.ASSET] = "assets",
	[GameConfigAssetTypes.BUNDLE] = "bundles",
	[GameConfigAssetTypes.SUBSCRIPTION] = "subscriptions",
	[GameConfigAssetTypes.MEMBERSHIP] = "memberships",
}

for _, item: any in GameConfigAssetTypes:GetValues() do
	assert(PLURAL_BY_ASSET_TYPE[item], "Missing plural")
end

local GameConfigAssetTypeUtils = {}

--[=[
	Returns true if the asset type is valid

	@param assetType any
	@return boolean
]=]
function GameConfigAssetTypeUtils.isAssetType(assetType: any): boolean
	return GameConfigAssetTypes:IsValue(assetType)
end

--[=[
	Gets the plural version of the asset type for instance naming

	@param assetType GameConfigAssetType
	@return string
]=]
function GameConfigAssetTypeUtils.getPlural(assetType: GameConfigAssetTypes.GameConfigAssetType): string
	return PLURAL_BY_ASSET_TYPE[assetType] or error("Bad assetType")
end

return GameConfigAssetTypeUtils
