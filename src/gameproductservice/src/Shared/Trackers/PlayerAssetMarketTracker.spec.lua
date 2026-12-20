--!strict
--[[
	Unit coverage for PlayerAssetMarketTracker. The tracker is constructed directly with a fake
	id-conversion table and a synchronous brio observable, so no ServiceBag, GameConfig, or real
	MarketplaceService is involved.

	@class PlayerAssetMarketTracker.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local Brio = require("Brio")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Observable = require("Observable")
local ObservableSpy = require("ObservableSpy")
local PlayerAssetMarketTracker = require("PlayerAssetMarketTracker")
local PromiseTestUtils = require("PromiseTestUtils")
local SignalTestUtils = require("SignalTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local KEY_TO_ID = {
	swordKey = 111,
	shieldKey = 222,
}

type Controller = {
	maid: Maid.Maid,
	tracker: PlayerAssetMarketTracker.PlayerAssetMarketTracker,
	promptAndCapture: (idOrKey: string | number) -> (any, any),
	Destroy: (self: Controller) -> (),
}

type SetupOptions = {
	promptable: boolean?,
}

local function setup(options: SetupOptions?): Controller
	local promptable = if options and options.promptable ~= nil then options.promptable else true
	local maid = Maid.new()

	local function convertIds(idOrKey)
		if type(idOrKey) == "number" then
			return idOrKey
		end
		return KEY_TO_ID[idOrKey]
	end

	local function observeIdsBrio(idOrKey)
		return Observable.new(function(sub)
			local id = convertIds(idOrKey)
			if not id then
				sub:Complete()
				return nil
			end

			local brio = Brio.new(id)
			sub:Fire(brio)

			return function()
				brio:Destroy()
			end
		end)
	end

	local tracker
	if promptable then
		tracker = PlayerAssetMarketTracker.new(GameConfigAssetTypes.PRODUCT, convertIds, observeIdsBrio)
	else
		tracker = PlayerAssetMarketTracker.new(GameConfigAssetTypes.GAME, convertIds, observeIdsBrio, false)
	end
	maid:GiveTask(tracker)

	local controller: Controller = {
		maid = maid,
		tracker = tracker,
		promptAndCapture = function(idOrKey: string | number)
			local requestedIds = SignalTestUtils.collectFireList(maid, tracker.ShowPromptRequested)

			local promise = tracker:PromisePromptPurchase(idOrKey)
			expect(requestedIds[1]).never.toBeNil()

			return promise, requestedIds[1]
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("PlayerAssetMarketTracker basics", function()
	it("should report its asset type", function()
		local controller = setup()
		expect(controller.tracker:GetAssetType()).toEqual(GameConfigAssetTypes.PRODUCT)
		controller:Destroy()
	end)

	it("should start with no prompt open", function()
		local controller = setup()
		expect(controller.tracker:IsPromptOpen()).toEqual(false)
		controller:Destroy()
	end)

	it("should hold and return an ownership tracker", function()
		local controller = setup()
		expect(controller.tracker:GetOwnershipTracker()).toBeNil()

		local fakeOwnershipTracker = {}
		controller.tracker:SetOwnershipTracker(fakeOwnershipTracker :: any)
		expect(controller.tracker:GetOwnershipTracker()).toEqual(fakeOwnershipTracker)

		controller.tracker:SetOwnershipTracker(nil)
		expect(controller.tracker:GetOwnershipTracker()).toBeNil()
		controller:Destroy()
	end)

	it("should be promptable by default", function()
		local controller = setup()
		expect(controller.tracker:IsPromptable()).toEqual(true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker non-promptable asset types", function()
	it("should report IsPromptable() as false", function()
		local controller = setup({ promptable = false })
		expect(controller.tracker:IsPromptable()).toEqual(false)
		controller:Destroy()
	end)

	it("should reject PromisePromptPurchase for a known id without opening a prompt", function()
		local controller = setup({ promptable = false })

		local promptRequested = SignalTestUtils.countFires(controller.maid, controller.tracker.ShowPromptRequested)

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromisePromptPurchase("swordKey"), 5)

		expect(outcome).toEqual("rejected")
		expect(promptRequested()).toEqual(0)
		expect(controller.tracker:IsPromptOpen()).toEqual(false)
		controller:Destroy()
	end)

	it("should reject PromisePromptPurchase for an unknown key too", function()
		local controller = setup({ promptable = false })

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromisePromptPurchase("doesNotExist"), 5)
		expect(outcome).toEqual("rejected")
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker:HasPurchasedThisSession()", function()
	it("should return false before anything is purchased", function()
		local controller = setup()
		expect(controller.tracker:HasPurchasedThisSession("swordKey")).toEqual(false)
		controller:Destroy()
	end)

	it("should return true after a purchase event for that id", function()
		local controller = setup()
		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, true)
		expect(controller.tracker:HasPurchasedThisSession("swordKey")).toEqual(true)
		controller:Destroy()
	end)

	it("should stay false for a different id than the one purchased", function()
		local controller = setup()
		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, true)
		expect(controller.tracker:HasPurchasedThisSession("shieldKey")).toEqual(false)
		controller:Destroy()
	end)

	it("should return false for an unknown key", function()
		local controller = setup()
		expect(controller.tracker:HasPurchasedThisSession("doesNotExist")).toEqual(false)
		controller:Destroy()
	end)

	it("should not mark a failed purchase as purchased", function()
		local controller = setup()
		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, false)
		expect(controller.tracker:HasPurchasedThisSession("swordKey")).toEqual(false)
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker:HandlePurchaseEvent()", function()
	it("should fire the Purchased signal with the id on a successful purchase", function()
		local controller = setup()

		local fired = SignalTestUtils.collectFireList(controller.maid, controller.tracker.Purchased)

		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, true)

		expect(#fired).toEqual(1)
		expect(fired[1]).toEqual(KEY_TO_ID.swordKey)
		controller:Destroy()
	end)

	it("should not fire Purchased on a failed purchase", function()
		local controller = setup()

		local firedCount = SignalTestUtils.countFires(controller.maid, controller.tracker.Purchased)

		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, false)

		expect(firedCount()).toEqual(0)
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker:PromisePromptPurchase()", function()
	it("should reject for an unknown key", function()
		local controller = setup()

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromisePromptPurchase("doesNotExist"), 5)
		expect(outcome).toEqual("rejected")
		controller:Destroy()
	end)

	it("should request a prompt and resolve true once the purchase succeeds", function()
		local controller = setup()

		local promise, capturedId = controller.promptAndCapture("swordKey")
		expect(capturedId).toEqual(KEY_TO_ID.swordKey)
		expect(controller.tracker:IsPromptOpen()).toEqual(true)

		controller.tracker:HandlePurchaseEvent(capturedId, true)
		controller.tracker:HandlePromptClosedEvent(capturedId)

		local purchased = PromiseTestUtils.awaitFulfilled(promise, 5)
		expect(purchased).toEqual(true)
		controller:Destroy()
	end)

	it("should resolve false when the purchase is declined", function()
		local controller = setup()

		local promise, capturedId = controller.promptAndCapture("swordKey")
		controller.tracker:HandlePurchaseEvent(capturedId, false)
		controller.tracker:HandlePromptClosedEvent(capturedId)

		local purchased = PromiseTestUtils.awaitFulfilled(promise, 5)
		expect(purchased).toEqual(false)
		controller:Destroy()
	end)

	it("should resolve a second prompt while one is already open as not purchased", function()
		local controller = setup()

		local firstPromise, firstId = controller.promptAndCapture("swordKey")
		expect(controller.tracker:IsPromptOpen()).toEqual(true)

		local secondPurchased =
			PromiseTestUtils.awaitFulfilled(controller.tracker:PromisePromptPurchase("shieldKey"), 5)
		expect(secondPurchased).toEqual(false)

		controller.tracker:HandlePurchaseEvent(firstId, true)
		controller.tracker:HandlePromptClosedEvent(firstId)
		PromiseTestUtils.awaitFulfilled(firstPromise)
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker prompt open counting", function()
	it("should report the prompt closed after HandlePromptClosedEvent", function()
		local controller = setup()

		local promise, capturedId = controller.promptAndCapture("swordKey")
		expect(controller.tracker:IsPromptOpen()).toEqual(true)

		controller.tracker:HandlePurchaseEvent(capturedId, true)
		controller.tracker:HandlePromptClosedEvent(capturedId)
		PromiseTestUtils.awaitFulfilled(promise)

		expect(not controller.tracker:IsPromptOpen()).toBe(true)
		controller:Destroy()
	end)

	it("should surface the open count through ObservePromptOpenCount", function()
		local controller = setup()

		local counts = ObservableSpy.new(controller.tracker:ObservePromptOpenCount())

		local promise, capturedId = controller.promptAndCapture("swordKey")
		controller.tracker:HandlePurchaseEvent(capturedId, true)
		controller.tracker:HandlePromptClosedEvent(capturedId)
		PromiseTestUtils.awaitFulfilled(promise)
		counts:Destroy()

		expect(counts[1]).toEqual(0)
		local sawOpen = false
		for _, value in counts do
			if value >= 1 then
				sawOpen = true
			end
		end
		expect(sawOpen).toEqual(true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetMarketTracker:ObserveAssetPurchased()", function()
	it("should fire when the tracked id is purchased", function()
		local controller = setup()

		local emissions = ObservableSpy.new(controller.tracker:ObserveAssetPurchased("swordKey") :: any)

		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.swordKey, true)

		expect(#emissions > 0).toBe(true)
		emissions:Destroy()
		controller:Destroy()
	end)

	it("should not fire when a different id is purchased", function()
		local controller = setup()

		local emissions = ObservableSpy.new(controller.tracker:ObserveAssetPurchased("swordKey") :: any)

		controller.tracker:HandlePurchaseEvent(KEY_TO_ID.shieldKey, true)
		emissions:Destroy()

		expect(#emissions).toEqual(0)
		controller:Destroy()
	end)
end)
