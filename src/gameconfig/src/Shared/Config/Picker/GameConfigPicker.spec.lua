--!strict
--[[
	@class GameConfigPicker.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigAssetUtils = require("GameConfigAssetUtils")
local GameConfigBindersServer = require("GameConfigBindersServer")
local GameConfigService = require("GameConfigService")
local GameConfigUtils = require("GameConfigUtils")
local Jest = require("Jest")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local PLACE: GameConfigAssetTypes.GameConfigAssetType = GameConfigAssetTypes.PLACE

local function setup()
	local serviceBag = ServiceBag.new()
	local gameConfigService: GameConfigService.GameConfigService = serviceBag:GetService(GameConfigService) :: any
	serviceBag:Init()
	serviceBag:Start()

	local binders: any = serviceBag:GetService(GameConfigBindersServer)

	return {
		gameConfigService = gameConfigService,
		picker = gameConfigService:GetConfigPicker(),
		addInactiveConfigPlace = function(assetKey: string, placeId: number, priority: number): Instance
			local config = GameConfigUtils.create(binders.GameConfig, game.GameId + 1)
			config.Parent = gameConfigService:GetPreferredParent()

			local asset = GameConfigAssetUtils.create(binders.GameConfigAsset, PLACE, assetKey, placeId, priority)
			asset.Parent = GameConfigUtils.getOrCreateAssetFolder(config, PLACE)

			return config
		end,
		Destroy = function(_self)
			serviceBag:Destroy()
		end,
	}
end

describe("GameConfigPicker.FindFirstActiveAssetOfKey priority", function()
	it("resolves a single added place", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("specResolve", 111)
		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specResolve")
		expect(asset).never.toBeNil()
		assert(asset, "No asset")
		expect(asset:GetAssetId()).toEqual(111)

		controller:Destroy()
	end)

	it("defaults an asset without a priority to DEFAULT_PRIORITY", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("specDefaultPriority", 111)
		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specDefaultPriority")
		assert(asset, "No asset")
		expect(asset:GetPriority()).toEqual(0)

		controller:Destroy()
	end)

	it("prefers the higher-priority asset added after a default one", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("specClashAfter", 111)
		controller.gameConfigService:AddPlace("specClashAfter", 222, 100)

		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specClashAfter")
		assert(asset, "No asset")
		expect(asset:GetAssetId()).toEqual(222)

		controller:Destroy()
	end)

	it("prefers the higher-priority asset even when added first", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("specClashFirst", 222, 100)
		controller.gameConfigService:AddPlace("specClashFirst", 111)

		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specClashFirst")
		assert(asset, "No asset")
		expect(asset:GetAssetId()).toEqual(222)

		controller:Destroy()
	end)

	it("resolves deterministically to a matching asset when priorities tie", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("specTie", 111)
		controller.gameConfigService:AddPlace("specTie", 222)

		local firstAsset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specTie")
		local secondAsset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specTie")
		assert(firstAsset, "No firstAsset")
		assert(secondAsset, "No secondAsset")
		local first = firstAsset:GetAssetId()
		local second = secondAsset:GetAssetId()
		expect(first).toEqual(second)
		expect(first == 111 or first == 222).toEqual(true)

		controller:Destroy()
	end)

	it("returns nil for a key with no active asset", function()
		local controller = setup()

		expect(controller.picker:FindFirstActiveAssetOfKey(PLACE, "specDefinitelyMissing")).toBeNil()

		controller:Destroy()
	end)
end)

describe("GameConfigPicker gameId gate dominates priority", function()
	it("excludes a high-priority asset whose config gameId does not match", function()
		local controller = setup()

		local inactive = controller.addInactiveConfigPlace("specGateOnly", 888, 5000)

		expect(controller.picker:FindFirstActiveAssetOfKey(PLACE, "specGateOnly")).toBeNil()

		inactive:Destroy()
		controller:Destroy()
	end)

	it("keeps a lower-priority active asset over a higher-priority wrong-gameId one", function()
		local controller = setup()

		local inactive = controller.addInactiveConfigPlace("specGateBeatsPriority", 888, 5000)
		controller.gameConfigService:AddPlace("specGateBeatsPriority", 111)

		local resolved = controller.picker:FindFirstActiveAssetOfKey(PLACE, "specGateBeatsPriority")
		expect(resolved).never.toBeNil()
		assert(resolved, "No resolved asset")
		expect(resolved:GetAssetId()).toEqual(111)

		inactive:Destroy()
		controller:Destroy()
	end)
end)
