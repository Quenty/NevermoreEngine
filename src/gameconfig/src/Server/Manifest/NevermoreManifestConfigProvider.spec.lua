--!strict
--[[
	Coverage for NevermoreManifestConfigProvider: it registers named manifest
	places as high-priority PLACE assets (so they win over a hand-authored place
	sharing the key) and skips nameless single-place-target entries.

	Registration is driven through the private _applyPlaces so the test controls
	the place table directly, rather than depending on a real deploy stamp on the
	manifest module. Each test uses distinct keys/ids; assets bind through global
	CollectionService tags under a shared parent, so they persist across tests in
	a run.

	@class NevermoreManifestConfigProvider.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigService = require("GameConfigService")
local Jest = require("Jest")
local NevermoreManifestConfigProvider = require("NevermoreManifestConfigProvider")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local PLACE: GameConfigAssetTypes.GameConfigAssetType = GameConfigAssetTypes.PLACE

local function setup()
	local serviceBag = ServiceBag.new()
	local gameConfigService: GameConfigService.GameConfigService = serviceBag:GetService(GameConfigService) :: any
	local provider: NevermoreManifestConfigProvider.NevermoreManifestConfigProvider =
		serviceBag:GetService(NevermoreManifestConfigProvider) :: any
	serviceBag:Init()
	serviceBag:Start()

	return {
		gameConfigService = gameConfigService,
		provider = provider,
		picker = gameConfigService:GetConfigPicker(),
		Destroy = function(_self)
			serviceBag:Destroy()
		end,
	}
end

describe("NevermoreManifestConfigProvider", function()
	it("registers a named place as a resolvable PLACE asset", function()
		local controller = setup()

		controller.provider:_applyPlaces({
			{ name = "provChapterA", placeId = 555, universeId = 1 },
		})

		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "provChapterA")
		expect(asset).never.toBeNil()
		assert(asset, "no asset")
		expect(asset:GetAssetId()).toEqual(555)

		controller:Destroy()
	end)

	it("wins over a hand-authored place sharing the key", function()
		local controller = setup()

		controller.gameConfigService:AddPlace("provChapterB", 111) -- hand-authored, priority 0
		controller.provider:_applyPlaces({
			{ name = "provChapterB", placeId = 999, universeId = 1 },
		})

		local asset = controller.picker:FindFirstActiveAssetOfKey(PLACE, "provChapterB")
		assert(asset, "no asset")
		expect(asset:GetAssetId()).toEqual(999)
		expect(asset:GetPriority() > 0).toEqual(true)

		controller:Destroy()
	end)

	it("skips nameless (single-place-target) entries", function()
		local controller = setup()

		expect(function()
			controller.provider:_applyPlaces({
				{ placeId = 777, universeId = 1 },
			})
		end).never.toThrow()

		expect(controller.picker:FindFirstActiveAssetOfId(PLACE, 777)).toBeNil()

		controller:Destroy()
	end)

	it("registers nothing for an empty place table", function()
		local controller = setup()

		controller.provider:_applyPlaces({})
		expect(controller.picker:FindFirstActiveAssetOfKey(PLACE, "provNeverAdded")).toBeNil()

		controller:Destroy()
	end)
end)
