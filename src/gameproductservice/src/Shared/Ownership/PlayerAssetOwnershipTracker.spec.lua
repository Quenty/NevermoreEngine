--!strict
--[[
	Unit coverage for PlayerAssetOwnershipTracker. The tracker is constructed directly with a fake
	config picker (key -> id lookup) and a fake market tracker exposing only a Purchased signal, so
	no ServiceBag, GameConfig, or real MarketplaceService is involved. A PlayerMock stands in for
	the player because the tracker only stores the player, never reads properties off it in the code
	paths under test.

	@class PlayerAssetOwnershipTracker.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local Brio = require("Brio")
local GameConfigAssetTypes = require("GameConfigAssetTypes")
local GameConfigPicker = require("GameConfigPicker")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Observable = require("Observable")
local ObservableSpy = require("ObservableSpy")
local PlayerAssetOwnershipTracker = require("PlayerAssetOwnershipTracker")
local PlayerMock = require("PlayerMock")
local PlayerProductOwnershipOverrideUtils = require("PlayerProductOwnershipOverrideUtils")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")
local RxTestUtils = require("RxTestUtils")
local Signal = require("Signal")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local KEY_TO_ID = {
	swordKey = 111,
	shieldKey = 222,
}

local function setup()
	local maid = Maid.new()

	local function toId(idOrKey)
		if type(idOrKey) == "number" then
			return idOrKey
		end
		return KEY_TO_ID[idOrKey]
	end

	local function newConfigPicker(): GameConfigPicker.GameConfigPicker
		return {
			ToAssetId = function(_self, _assetType, idOrKey)
				return toId(idOrKey)
			end,
			ObserveToAssetIdBrio = function(_self, _assetType, idOrKey)
				return Observable.new(function(sub)
					local id = toId(idOrKey)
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
			end,
		} :: any
	end

	local purchased = Signal.new()
	local marketTracker = { Purchased = purchased }
	local player = PlayerMock.new()
	player.Name = "FakePlayer"

	local tracker = PlayerAssetOwnershipTracker.new(
		(player :: any) :: Player,
		newConfigPicker(),
		GameConfigAssetTypes.PASS,
		marketTracker
	)

	maid:GiveTask(function()
		tracker:Destroy()
		purchased:Destroy()
		player:Destroy()
	end)

	local controller = {
		maid = maid,
		tracker = tracker,
		marketTracker = marketTracker,
		newTracker = function(trackedPlayer: Instance): PlayerAssetOwnershipTracker.PlayerAssetOwnershipTracker
			local trackerPurchased = maid:Add(Signal.new())
			return maid:Add(
				PlayerAssetOwnershipTracker.new(
					(trackedPlayer :: any) :: Player,
					newConfigPicker(),
					GameConfigAssetTypes.PASS,
					{ Purchased = trackerPurchased }
				)
			)
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("PlayerAssetOwnershipTracker:PromiseOwnsAsset()", function()
	it("should reject for an unknown key", function()
		local controller = setup()

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromiseOwnsAsset("doesNotExist"), 5)
		expect(outcome).toEqual("rejected")
		controller:Destroy()
	end)

	it("should reject when no ownership callback is set and the asset is not already owned", function()
		local controller = setup()

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(outcome).toEqual("rejected")
		controller:Destroy()
	end)

	it("should resolve true when the callback reports ownership", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(true)
		end)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)

	it("should resolve false when the callback reports no ownership", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should cache the callback result and not query twice", function()
		local controller = setup()

		local callCount = 0
		controller.tracker:SetQueryOwnershipCallback(function()
			callCount += 1
			return Promise.resolved(true)
		end)

		PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))
		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))

		expect(callCount).toEqual(1)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:SetOwnership()", function()
	it("should mark an asset owned so PromiseOwnsAsset resolves true without a callback", function()
		local controller = setup()

		controller.tracker:SetOwnership(KEY_TO_ID.swordKey, true)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)

	it("should ignore an unknown key without erroring", function()
		local controller = setup()
		controller.tracker:SetOwnership("doesNotExist", true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker market tracker integration", function()
	it("should mark ownership when the market tracker fires Purchased", function()
		local controller = setup()

		controller.marketTracker.Purchased:Fire(KEY_TO_ID.swordKey)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:SetQueryOwnershipCallback()", function()
	it("should clear the cache so a new callback is consulted", function()
		local controller = setup()

		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)
		expect(PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))).toEqual(false)

		local secondCallbackCalls = 0
		controller.tracker:SetQueryOwnershipCallback(function()
			secondCallbackCalls += 1
			return Promise.resolved(true)
		end)

		local secondOwns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))
		expect(secondCallbackCalls).toEqual(1)
		expect(secondOwns).toEqual(true)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:ObserveOwnsAsset()", function()
	it("should emit false, then true once ownership is set", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		local values = ObservableSpy.new(controller.tracker:ObserveOwnsAsset(KEY_TO_ID.swordKey))

		expect(#values >= 1).toBe(true)
		expect(values[1]).toEqual(false)

		controller.tracker:SetOwnership(KEY_TO_ID.swordKey, true)

		expect(values[#values]).toBe(true)
		values:Destroy()
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:SetOwnershipOverride() ownership wins", function()
	it("should resolve true for a true override even when the callback reports no ownership", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", true)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)

	it("should resolve false for a false override even when the callback reports ownership", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(true)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", false)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should resolve true for a true override even with no callback set", function()
		local controller = setup()

		controller.tracker:SetOwnershipOverride("swordKey", true)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)

	it("should let a false override revoke an asset already in the owned set", function()
		local controller = setup()
		controller.tracker:SetOwnership(KEY_TO_ID.swordKey, true)

		controller.tracker:SetOwnershipOverride("swordKey", false)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should let a false override revoke an asset after a purchase fires", function()
		local controller = setup()
		controller.marketTracker.Purchased:Fire(KEY_TO_ID.swordKey)

		controller.tracker:SetOwnershipOverride(KEY_TO_ID.swordKey, false)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should not invoke the cloud callback while an override is set", function()
		local controller = setup()

		local callCount = 0
		controller.tracker:SetQueryOwnershipCallback(function()
			callCount += 1
			return Promise.resolved(true)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", true)
		expect(PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))).toEqual(true)

		expect(callCount).toEqual(0)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:SetOwnershipOverride() lifecycle", function()
	it("should fall back to the cloud query once the override is cleared", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", true)
		local ownsWhileOverridden = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(ownsWhileOverridden).toEqual(true)

		controller.tracker:ClearOwnershipOverride("swordKey")
		local ownsAfterClear = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(ownsAfterClear).toEqual(false)
		controller:Destroy()
	end)

	it("should treat SetOwnershipOverride(nil) as clearing the override", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", true)
		controller.tracker:SetOwnershipOverride("swordKey", nil)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should flip when the override is re-set", function()
		local controller = setup()

		controller.tracker:SetOwnershipOverride("swordKey", true)
		expect(PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))).toEqual(true)

		controller.tracker:SetOwnershipOverride("swordKey", false)
		expect(PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"))).toEqual(false)
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:SetOwnershipOverride() combined keys", function()
	it("should honor an override set by key when queried by id", function()
		local controller = setup()

		controller.tracker:SetOwnershipOverride("swordKey", true)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset(KEY_TO_ID.swordKey), 5)
		expect(owns).toEqual(true)
		controller:Destroy()
	end)

	it("should honor an override set by id when queried by key", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(true)
		end)

		controller.tracker:SetOwnershipOverride(KEY_TO_ID.swordKey, false)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should not affect a different asset", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		controller.tracker:SetOwnershipOverride("swordKey", true)

		local owns = PromiseTestUtils.awaitFulfilled(controller.tracker:PromiseOwnsAsset("shieldKey"), 5)
		expect(owns).toEqual(false)
		controller:Destroy()
	end)

	it("should ignore an override for an unknown key without erroring", function()
		local controller = setup()
		controller.tracker:SetOwnershipOverride("doesNotExist", true)

		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromiseOwnsAsset("doesNotExist"), 5)
		expect(outcome).toEqual("rejected")
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker query failures", function()
	--[[
		Both seams the tracker handles a failure through, counted rather than watched: `warn` cannot be
		intercepted from here, and an unhandled rejection announces itself in the log rather than to the
		test. So the claim is pinned structurally -- the failure is reported once at the query, and every
		subscriber's continuation is consumed -- which is exactly what deleting either handler undoes.

		Spied on the class, so an instance built inside `func` is already covered. Restored through
		afterThis: a test killed mid-yield would otherwise leave the recorder installed for the whole run.
	]]
	local trackerClass: any = PlayerAssetOwnershipTracker
	local realWarn = trackerClass._warnQueryFailed
	local realConsume = trackerClass._consumeObservedQueryFailure

	local reports: { any } = {}
	local consumed: { any } = {}

	local function recordFailureHandling(): ()
		table.clear(reports)
		table.clear(consumed)

		trackerClass._warnQueryFailed = function(_self, assetId, err)
			table.insert(reports, { assetId = assetId, err = err })
		end
		trackerClass._consumeObservedQueryFailure = function(_self, err)
			table.insert(consumed, err)
		end

		JestUtils.afterThis(function()
			trackerClass._warnQueryFailed = realWarn
			trackerClass._consumeObservedQueryFailure = realConsume
		end)
	end

	it("should report once at the query and consume every subscriber's copy", function()
		local controller = setup()
		recordFailureHandling()

		-- Pending until we say otherwise, which is the shape the live failure had: a marketplace call
		-- still out when the subscribers attach. An already-rejected promise would let Then hand back the
		-- parent instead of a child, so no consumer would have a rejection to leave unhandled and the
		-- test would pass with the handlers deleted.
		local pending = Promise.new()
		controller.tracker:SetQueryOwnershipCallback(function()
			return pending
		end)

		local emitted = {}
		for _ = 1, 3 do
			table.insert(
				emitted,
				RxTestUtils.collectList(controller.maid, controller.tracker:ObserveOwnsAsset(KEY_TO_ID.swordKey))
			)
		end

		local asked = controller.tracker:PromiseOwnsAsset("swordKey")
		pending:Reject("cloud refused")

		PromiseTestUtils.awaitRejected(asked)

		expect(#consumed >= 3).toBe(true)

		-- One report for the query, one consumption per subscriber.
		expect(#reports).toEqual(1)
		expect(reports[1].assetId).toEqual(KEY_TO_ID.swordKey)
		expect(reports[1].err).toEqual("cloud refused")
		expect(#consumed).toEqual(3)

		-- An unresolvable asset emits nothing at all: silence reads as unresolved, where `false` would
		-- read as "does not own it" and turn a failed lookup into a refusal.
		expect(emitted).toEqual({ {}, {}, {} })

		controller:Destroy()
	end)

	it("should not report an asset it was never given a callback to query", function()
		local controller = setup()
		recordFailureHandling()

		-- No callback set: this realm cannot ask, rather than having asked and failed, so the rejection
		-- explains itself and nothing is reported.
		local outcome = PromiseTestUtils.awaitOutcome(controller.tracker:PromiseOwnsAsset("swordKey"), 5)
		expect(outcome).toEqual("rejected")

		expect(#reports).toEqual(0)
		controller:Destroy()
	end)

	it("should not report a query cancelled by teardown as a failure", function()
		local controller = setup()
		recordFailureHandling()

		local pending = Promise.new()
		controller.tracker:SetQueryOwnershipCallback(function()
			return pending
		end)

		local asked = controller.tracker:PromiseOwnsAsset("swordKey")

		-- Destroying the tracker rejects the query with nothing, which is teardown rather than a refusal.
		-- The real _warnQueryFailed drops it on the nil check; here we see it arrive and assert the shape.
		controller:Destroy()
		PromiseTestUtils.awaitRejected(asked, 5)

		for _, report in reports do
			expect(report.err).toEqual(nil)
		end

		pending:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker:ObserveOwnsAsset() overrides", function()
	it("should emit the override value and revert to the cloud query when cleared", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(false)
		end)

		local values = ObservableSpy.new(controller.tracker:ObserveOwnsAsset(KEY_TO_ID.swordKey))

		expect(values[#values]).toBe(false)

		controller.tracker:SetOwnershipOverride(KEY_TO_ID.swordKey, true)
		expect(values[#values]).toBe(true)

		controller.tracker:ClearOwnershipOverride(KEY_TO_ID.swordKey)
		expect(values[#values]).toBe(false)

		values:Destroy()
		controller:Destroy()
	end)

	it("should emit false for a false override even when the cloud query reports ownership", function()
		local controller = setup()
		controller.tracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(true)
		end)

		controller.tracker:SetOwnershipOverride(KEY_TO_ID.swordKey, false)

		local values = ObservableSpy.new(controller.tracker:ObserveOwnsAsset(KEY_TO_ID.swordKey))

		expect(values[#values]).toBe(false)

		values:Destroy()
		controller:Destroy()
	end)
end)

describe("PlayerAssetOwnershipTracker override replication", function()
	-- Two trackers over the SAME player share the replicated attribute. Roblox attribute
	-- replication means a client sees exactly the attribute the server wrote, so a second tracker
	-- binding to the same player is the replication-receive path.
	local ATTRIBUTE_NAME = PlayerProductOwnershipOverrideUtils.attributeName(GameConfigAssetTypes.PASS)

	it("should apply an override already present when a new tracker binds to the same player", function()
		local controller = setup()
		local player = PlayerMock.new()

		local serverTracker = controller.newTracker(player)
		serverTracker:SetOwnershipOverride("swordKey", true)

		local clientTracker = controller.newTracker(player)
		local owns = PromiseTestUtils.awaitFulfilled(clientTracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(true)

		controller:Destroy()
		player:Destroy()
	end)

	it("should apply a false override present at bind time even when the cloud query owns", function()
		local controller = setup()
		local player = PlayerMock.new()

		local serverTracker = controller.newTracker(player)
		serverTracker:SetOwnershipOverride("swordKey", false)

		local clientTracker = controller.newTracker(player)
		clientTracker:SetQueryOwnershipCallback(function()
			return Promise.resolved(true)
		end)
		local owns = PromiseTestUtils.awaitFulfilled(clientTracker:PromiseOwnsAsset("swordKey"), 5)
		expect(owns).toEqual(false)

		controller:Destroy()
		player:Destroy()
	end)

	it("should not write the attribute for an unknown key", function()
		local controller = setup()
		local player = PlayerMock.new()
		local tracker = controller.newTracker(player)

		tracker:SetOwnershipOverride("doesNotExist", true)
		expect(player:GetAttribute(ATTRIBUTE_NAME)).toEqual(nil)

		controller:Destroy()
		player:Destroy()
	end)

	it("should remove the attribute once the only override is cleared", function()
		local controller = setup()
		local player = PlayerMock.new()
		local tracker = controller.newTracker(player)

		tracker:SetOwnershipOverride("swordKey", true)
		expect(player:GetAttribute(ATTRIBUTE_NAME) == nil).toEqual(false)

		tracker:ClearOwnershipOverride("swordKey")
		expect(player:GetAttribute(ATTRIBUTE_NAME)).toEqual(nil)

		controller:Destroy()
		player:Destroy()
	end)
end)
