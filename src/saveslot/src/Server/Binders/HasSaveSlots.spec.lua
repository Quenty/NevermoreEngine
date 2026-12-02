--!strict
--[[
	Integration coverage for the real HasSaveSlots binder, driven against a mocked datastore. A
	PlayerMock with a seeded UserId stands in for a Player -- the load path only reads the UserId,
	which PlayerDataStoreManager resolves natively from the mock; everything else exercises the
	real code.

	@class HasSaveSlots.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local DataStoreMock = require("DataStoreMock")
local HasSaveSlotsTestUtils = require("HasSaveSlotsTestUtils")
local Jest = require("Jest")
local Maid = require("Maid")
local Observable = require("Observable")
local ObservableSpy = require("ObservableSpy")
local PromiseTestUtils = require("PromiseTestUtils")
local Rx = require("Rx")
local RxBrioTestUtils = require("RxBrioTestUtils")
local SaveSlotDataService = require("SaveSlotDataService")
local ValueObject = require("ValueObject")

local HttpService = game:GetService("HttpService")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("HasSaveSlots against a fake player (healthy datastore)", function()
	it("should construct via the binder and load slots for a fresh player", function()
		local controller = HasSaveSlotsTestUtils.setup()
		expect(controller.hasSaveSlots).never.toBeNil()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSlotsLoaded(), 10)

		controller:Destroy()
	end)

	it("should create a slot and find it", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)
		expect(type(slotId)).toEqual("string")

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(slotId), 10)).toEqual(true)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSlotIdFromIndex(1), 10)).toEqual(slotId)

		controller:Destroy()
	end)

	it("should select a slot and report it active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseLastActiveSlotId(), 10)).toEqual(slotId)

		controller:Destroy()
	end)

	it("should observe the active slot store after selection", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		local stores =
			RxBrioTestUtils.collectAliveList(controller.maid, controller.hasSaveSlots:ObserveActiveSlotStoreBrio())

		expect(#stores).toEqual(1)

		controller:Destroy()
	end)

	it("ObserveActiveSlotStoreBrio tears its brio down once the active slot is deselected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		local stores =
			RxBrioTestUtils.collectAliveList(controller.maid, controller.hasSaveSlots:ObserveActiveSlotStoreBrio())

		expect(#stores).toEqual(1)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)

		expect(#stores).toEqual(0)

		controller:Destroy()
	end)

	it("ObserveActiveSlotStoreBrio swaps its brio when switching to another slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local firstSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		local secondSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstSlotId), 10)

		local stores =
			RxBrioTestUtils.collectAliveList(controller.maid, controller.hasSaveSlots:ObserveActiveSlotStoreBrio())

		expect(#stores).toEqual(1)
		local firstStore = stores[1]

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(secondSlotId), 10)

		expect(#stores).toEqual(1)
		expect(stores[1]).never.toBe(firstStore)

		controller:Destroy()
	end)

	it("should reject creating a slot beyond the max slot count", function()
		local controller = HasSaveSlotsTestUtils.setup()
		controller.hasSaveSlots.MaxSlotCount.Value = 1

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseCreateSlot(2), 10)

		controller:Destroy()
	end)

	it("should reject creating a duplicate slot index", function()
		local controller = HasSaveSlotsTestUtils.setup()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		controller:Destroy()
	end)

	it("should reject deleting the active slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseDeleteSlot(slotId), 10)

		controller:Destroy()
	end)

	it("should replicate the last active slot after selection", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(slotId)

		controller:Destroy()
	end)

	it("PromiseDeselectSlot clears the active slot but remembers the last active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()
		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(slotId)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseLastActiveSlotId(), 10)).toEqual(slotId)

		controller:Destroy()
	end)

	it("deleting the last-active slot clears the continue pointer", function()
		-- Repro for the `saveslot-delete *` bug: deleting the (deselected) active slot left
		-- LastActiveSlotId dangling, so the menu kept offering "Continue" for a slot that was gone.
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)

		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(slotId)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeleteSlot(slotId), 10)

		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toBeNil()

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseLastActiveSlotId(), 10)).toBeNil()

		controller:Destroy()
	end)

	it("deleting a non-last-active slot leaves the continue pointer intact", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local firstSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		local secondSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstSlotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeleteSlot(secondSlotId), 10)

		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(firstSlotId)

		controller:Destroy()
	end)

	it("PromiseDeselectSlot is a no-op when no slot is active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		controller:Destroy()
	end)

	it("PromiseDeselectSlot then PromiseSelectLastSaveSlot round-trips back into the slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectLastSaveSlot(), 10)).toEqual(slotId)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		controller:Destroy()
	end)

	it("PromiseSelectLastSaveSlot re-selects the last active slot after the active slot is cleared", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		controller.hasSaveSlots.ActiveSlotId.Value = nil
		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(slotId)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectLastSaveSlot(), 10)).toEqual(slotId)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		controller:Destroy()
	end)

	it("PromiseSelectLastSaveSlot resolves nil when there is nothing to continue", function()
		local controller = HasSaveSlotsTestUtils.setup()

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectLastSaveSlot(), 10)).toBeNil()
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		controller:Destroy()
	end)

	it("PromiseSelectNewSaveSlot creates and selects a fresh slot each time", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local firstSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectNewSaveSlot(), 10)
		expect(type(firstSlotId)).toEqual("string")
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(firstSlotId)

		local secondSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectNewSaveSlot(), 10)
		expect(type(secondSlotId)).toEqual("string")
		expect(secondSlotId ~= firstSlotId).toEqual(true)

		controller:Destroy()
	end)

	it("PromiseDeleteAllSlots wipes every slot and clears the selection", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local firstSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstSlotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeleteAllSlots(), 10)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()
		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toBeNil()

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(firstSlotId), 10)).toEqual(false)

		controller:Destroy()
	end)

	it("PromiseSelectNewSaveSlot reuses the lowest free index after a deletion", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotIdsByIndex = {}
		for index = 1, 3 do
			local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(index), 10)
			slotIdsByIndex[index] = slotId
		end

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeleteSlot(slotIdsByIndex[2]), 10)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectNewSaveSlot(), 10)
		expect(type(newSlotId)).toEqual("string")

		expect(
			(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId), 10)).SlotIndex
		).toEqual(2)

		controller:Destroy()
	end)

	it("PromiseDuplicateSlot copies saved data into a fresh slot and marks the name", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(
			controller.hasSaveSlots:PromiseCreateSlot(1, { SlotName = "Adventure" }),
			10
		)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_getSlotStore(slotId):Store("Coins", 500)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDuplicateSlot(slotId), 10)
		expect(type(newSlotId)).toEqual("string")
		expect(newSlotId ~= slotId).toEqual(true)

		local metadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId), 10)
		expect(metadata.SlotIndex).toEqual(2)
		expect(metadata.SlotName).toEqual("Adventure (Copy)")

		expect(PromiseTestUtils.awaitFulfilled(tracker:_getSlotStore(newSlotId):Load("Coins"), 10)).toEqual(500)

		controller:Destroy()
	end)

	it("PromiseDuplicateSlot into the default slot preserves the system store", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId =
			PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2, { SlotName = "Save" }), 10)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_getSlotStore(slotId):Store("Coins", 750)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDuplicateSlot(slotId), 10)

		expect(
			(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId), 10)).SlotIndex
		).toEqual(1)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSlotIdFromIndex(2), 10)).toEqual(slotId)

		expect(PromiseTestUtils.awaitFulfilled(tracker:_getSlotStore(newSlotId):Load("Coins"), 10)).toEqual(750)

		controller:Destroy()
	end)

	it("PromiseDuplicateSlot rejects when the source slot is missing", function()
		local controller = HasSaveSlotsTestUtils.setup()

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseDuplicateSlot("does-not-exist"), 10)

		controller:Destroy()
	end)

	it("PromiseResetActiveSlot wipes saved data but keeps the slot's index and name", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(
			controller.hasSaveSlots:PromiseCreateSlot(2, { SlotName = "Adventure" }),
			10
		)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_getSlotStore(slotId):Store("Coins", 500)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseResetActiveSlot(), 10)
		expect(type(newSlotId)).toEqual("string")
		expect(newSlotId ~= slotId).toEqual(true)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(newSlotId)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(slotId), 10)).toEqual(false)

		local metadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId), 10)
		expect(metadata.SlotIndex).toEqual(2)
		expect(metadata.SlotName).toEqual("Adventure")

		expect(PromiseTestUtils.awaitFulfilled(tracker:_getSlotStore(newSlotId):Load("Coins"), 10)).toBeNil()

		controller:Destroy()
	end)

	it("PromiseResetActiveSlot resets the default slot in place, preserving the system store", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId =
			PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1, { SlotName = "Save" }), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_getSlotStore(slotId):Store("Coins", 750)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseResetActiveSlot(), 10)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSlotIdFromIndex(1), 10)).toEqual(
			newSlotId
		)

		expect(PromiseTestUtils.awaitFulfilled(tracker:_getSlotStore(newSlotId):Load("Coins"), 10)).toBeNil()

		controller:Destroy()
	end)

	it("PromiseResetActiveSlot is a no-op resolving nil when no slot is active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseResetActiveSlot(), 10)).toBeNil()
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		controller:Destroy()
	end)

	it("PromiseResetSlot wipes a non-active slot without touching the active selection", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local activeSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(activeSlotId), 10)

		local targetSlotId = PromiseTestUtils.awaitFulfilled(
			controller.hasSaveSlots:PromiseCreateSlot(2, { SlotName = "Adventure" }),
			10
		)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_getSlotStore(targetSlotId):Store("Coins", 500)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseResetSlot(targetSlotId), 10)
		expect(type(newSlotId)).toEqual("string")
		expect(newSlotId ~= targetSlotId).toEqual(true)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(activeSlotId)

		local metadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId), 10)
		expect(metadata.SlotIndex).toEqual(2)
		expect(metadata.SlotName).toEqual("Adventure")

		expect(PromiseTestUtils.awaitFulfilled(tracker:_getSlotStore(newSlotId):Load("Coins"), 10)).toBeNil()

		controller:Destroy()
	end)

	it("PromiseResetSlot keeps the continue pointer on the reset slot when it was last-active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)
		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(slotId)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseResetSlot(slotId), 10)

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()
		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(newSlotId)

		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseLastActiveSlotId(), 10)).toEqual(
			newSlotId
		)

		controller:Destroy()
	end)

	it("PromiseResetSlot rejects when the slot is missing", function()
		local controller = HasSaveSlotsTestUtils.setup()

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseResetSlot("does-not-exist"), 10)

		controller:Destroy()
	end)

	it("allows creating a slot past a finite cap when the count is unbounded", function()
		local controller = HasSaveSlotsTestUtils.setup()
		controller.hasSaveSlots.MaxSlotCount.Value = math.huge

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(6), 10)
		expect(type(slotId)).toEqual("string")

		controller:Destroy()
	end)

	it("PromiseSelectNewSaveSlot never runs out of slots when unbounded", function()
		local controller = HasSaveSlotsTestUtils.setup()
		controller.hasSaveSlots.MaxSlotCount.Value = math.huge

		for _ = 1, 7 do
			expect(type(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectNewSaveSlot(), 10))).toEqual(
				"string"
			)
		end

		controller:Destroy()
	end)
end)

describe("HasSaveSlots playtime tracking", function()
	it("increments PlayCount to 1 the first time a slot is selected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.createAndSelectSlot(1)
		expect(controller.getSlotMetadata(slotId).PlayCount).toEqual(1)

		controller:Destroy()
	end)

	it("counts a fresh session each time a slot is re-selected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local firstSlotId = controller.createAndSelectSlot(1)
		local secondSlotId = controller.createAndSelectSlot(2)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstSlotId), 10)

		expect(controller.getSlotMetadata(firstSlotId).PlayCount).toEqual(2)
		expect(controller.getSlotMetadata(secondSlotId).PlayCount).toEqual(1)

		controller:Destroy()
	end)

	it("accrues elapsed wall time into TimePlayed and LastSessionLength for the active slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.createAndSelectSlot(1)

		-- Rewind the live session's clock so a flush observes ~120s elapsed without waiting on it. The
		-- flush adds now - lastFlush, so the total is >= 120 (real time may nudge it a second higher).
		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120
		tracker:_flushPlaytime()

		local metadata = controller.getSlotMetadata(slotId)
		expect(metadata.TimePlayed ~= nil and metadata.TimePlayed >= 120).toEqual(true)
		expect(metadata.LastSessionLength ~= nil and metadata.LastSessionLength >= 120).toEqual(true)

		controller:Destroy()
	end)

	it("zeroes LastSessionLength when a session begins, keeping the total minus it as the pre-session time", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.createAndSelectSlot(1)
		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120
		tracker:_flushPlaytime()

		-- Switching away ends the session with its length recorded; coming back must not carry it over
		controller.createAndSelectSlot(2)
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId), 10)

		local metadata = controller.getSlotMetadata(slotId)
		expect(metadata.TimePlayed ~= nil and metadata.TimePlayed >= 120).toEqual(true)
		expect(metadata.LastSessionLength).toEqual(0)

		controller:Destroy()
	end)

	it("does not accrue time before any slot is selected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker:_flushPlaytime()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		expect(controller.getSlotMetadata(slotId).TimePlayed).toBeNil()

		controller:Destroy()
	end)

	it("stops accruing into a slot once it is deselected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.createAndSelectSlot(1)

		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120
		tracker:_flushPlaytime()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot(), 10)

		local afterDeselect = controller.getSlotMetadata(slotId).TimePlayed

		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120
		tracker:_flushPlaytime()
		expect(controller.getSlotMetadata(slotId).TimePlayed).toEqual(afterDeselect)

		controller:Destroy()
	end)

	it("carries the source slot's playtime onto a duplicate, live session included", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.createAndSelectSlot(1)

		-- Rewind the live session's clock so the duplicate observes ~120s that no flush has written yet.
		local tracker: any = controller.hasSaveSlots:GetSlotsDataStore()
		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDuplicateSlot(slotId), 10)

		local copied = controller.getSlotMetadata(newSlotId).TimePlayed
		expect(copied ~= nil and copied >= 120).toEqual(true)

		controller:Destroy()
	end)

	it("leaves a duplicate of a never-played slot without playtime", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1), 10)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDuplicateSlot(slotId), 10)

		expect(controller.getSlotMetadata(newSlotId).TimePlayed).toBeNil()

		controller:Destroy()
	end)
end)

describe("HasSaveSlots summary providers", function()
	it("aggregates every registered provider into the Summary, keyed by name", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.hasSaveSlots:RegisterSummaryProvider("coins", function()
			return Rx.of(100)
		end)
		controller.hasSaveSlots:RegisterSummaryProvider("world", function()
			return Rx.of(3)
		end)

		local slotId = controller.createAndSelectSlot(1)
		local matched, summary = controller.matchSummary(slotId, function(s)
			return s.coins == 100 and s.world == 3
		end)

		expect(matched).toEqual(true)
		expect(summary.coins).toEqual(100)
		expect(summary.world).toEqual(3)

		controller:Destroy()
	end)

	it("drops a provider's key from the Summary once it is unregistered", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.hasSaveSlots:RegisterSummaryProvider("coins", function()
			return Rx.of(100)
		end)
		local unregisterWorld = controller.hasSaveSlots:RegisterSummaryProvider("world", function()
			return Rx.of(3)
		end)

		local slotId = controller.createAndSelectSlot(1)
		expect((controller.matchSummary(slotId, function(s)
			return s.coins == 100 and s.world == 3
		end))).toEqual(true)

		unregisterWorld()

		local matched, summary = controller.matchSummary(slotId, function(s)
			return s.coins == 100 and s.world == nil
		end)
		expect(matched).toEqual(true)
		expect(summary.world).toBeNil()

		controller:Destroy()
	end)

	it("isolates a provider that errors when called so the others still contribute", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.hasSaveSlots:RegisterSummaryProvider("good", function()
			return Rx.of(1)
		end)
		controller.hasSaveSlots:RegisterSummaryProvider("bad", function()
			error("provider boom")
		end)

		local slotId = controller.createAndSelectSlot(1)
		local matched, summary = controller.matchSummary(slotId, function(s)
			return s.good == 1
		end)

		expect(matched).toEqual(true)
		expect(summary.bad).toBeNil()

		controller:Destroy()
	end)

	it("isolates a provider whose stream fails so the others still contribute", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.hasSaveSlots:RegisterSummaryProvider("good", function()
			return Rx.of(1)
		end)
		controller.hasSaveSlots:RegisterSummaryProvider("bad", function()
			return Observable.new(function(sub)
				sub:Fail("stream boom")
				return nil
			end)
		end)

		local slotId = controller.createAndSelectSlot(1)
		local matched, summary = controller.matchSummary(slotId, function(s)
			return s.good == 1
		end)

		expect(matched).toEqual(true)
		expect(summary.bad).toBeNil()

		controller:Destroy()
	end)

	it("clears the Summary when every provider is unregistered", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local unregister = controller.hasSaveSlots:RegisterSummaryProvider("coins", function()
			return Rx.of(100)
		end)

		local slotId = controller.createAndSelectSlot(1)
		expect((controller.matchSummary(slotId, function(s)
			return s.coins == 100
		end))).toEqual(true)

		unregister()

		local cleared = controller.readSummary(slotId) == nil
		expect(cleared).toEqual(true)

		controller:Destroy()
	end)
end)

describe("HasSaveSlots against a fake player (datastore down)", function()
	it("PromiseSlotsLoaded rejects fast instead of hanging when datastores are down", function()
		local mock = DataStoreMock.new()
		mock:FailAllRequests()

		local controller = HasSaveSlotsTestUtils.setup({ mock = mock })
		expect(controller.hasSaveSlots).never.toBeNil()

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSlotsLoaded(), 5)

		controller:Destroy()
	end)
end)

describe("HasSaveSlots ephemeral slots", function()
	it("selects an ephemeral slot and reports it active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotId = controller.selectEphemeralSlot()
		expect(type(slotId)).toEqual("string")
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(slotId))).toEqual(true)

		controller:Destroy()
	end)

	it("marks the slot with the IsEphemeral property, and real slots without it", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(1)
		local ephemeralId = controller.selectEphemeralSlot()

		local realMetadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(realId))
		local ephemeralMetadata =
			PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(ephemeralId))

		expect(ephemeralMetadata.IsEphemeral).toEqual(true)
		expect(realMetadata.IsEphemeral).never.toEqual(true)

		controller:Destroy()
	end)

	it("keeps the ephemeral slot out of the slot list while still replicating it", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(2)
		local ephemeralId = controller.selectEphemeralSlot()

		local listedIds = {}
		for _, metadata in (SaveSlotDataService :: any):GetSlotList(controller.fakePlayer) do
			listedIds[metadata.SlotId] = true
		end

		expect(listedIds[realId]).toEqual(true)
		expect(listedIds[ephemeralId]).toBeNil()
		expect(controller.hasSlotFolder(realId)).toEqual(true)
		expect(controller.hasSlotFolder(ephemeralId)).toEqual(true)

		controller:Destroy()
	end)

	it("replicates the ephemeral slot's metadata so it is readable off the instance tree", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot({ SlotName = "Lobby run" })

		local metadata = (SaveSlotDataService :: any):GetSlotMetadata(controller.fakePlayer, ephemeralId)
		expect(metadata).never.toBeNil()
		expect(metadata.SlotId).toEqual(ephemeralId)
		expect(metadata.SlotName).toEqual("Lobby run")
		expect(metadata.IsEphemeral).toEqual(true)

		controller:Destroy()
	end)

	it("replicates the ephemeral slot's summary as its providers update it", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local coins = ValueObject.new(7)
		controller.hasSaveSlots:RegisterSummaryProvider("coins", function()
			return coins:Observe()
		end)

		local ephemeralId = controller.selectEphemeralSlot()

		local function summaryCoins(): number?
			local metadata = (SaveSlotDataService :: any):GetSlotMetadata(controller.fakePlayer, ephemeralId)
			return metadata and metadata.Summary and metadata.Summary.coins
		end

		expect(summaryCoins()).toEqual(7)

		coins.Value = 9
		expect(summaryCoins()).toEqual(9)

		coins:Destroy()
		controller:Destroy()
	end)

	it("emits the ephemeral slot through ObserveSlotMetadata, and nil once it is retired", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot({ SlotName = "Lobby run" })

		local observed = controller.maid:Add(
			ObservableSpy.new((SaveSlotDataService :: any):ObserveSlotMetadata(controller.fakePlayer, ephemeralId))
		)

		local metadata = observed:GetLastValue()
		expect(metadata and metadata.SlotName).toEqual("Lobby run")

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot())

		expect(observed:GetLastValue()).toBeNil()

		controller:Destroy()
	end)

	it("excludes the ephemeral slot from ObserveSlotList without dropping the real slots", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(2)

		local maid = Maid.new()
		local observedIds: { [string]: boolean } = {}
		maid:GiveTask(
			(SaveSlotDataService :: any):ObserveSlotList(controller.fakePlayer):Subscribe(function(slotList: any)
				observedIds = {}
				for _, metadata in (slotList or {}) :: { any } do
					observedIds[metadata.SlotId] = true
				end
			end)
		)

		expect(observedIds[realId]).toBe(true)

		local ephemeralId = controller.selectEphemeralSlot()

		-- Adding a real slot after the ephemeral one forces a re-emission that must have seen both, so the
		-- ephemeral slot's absence below is a filtered list rather than a list that never updated.
		local laterRealId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(3))
		expect(observedIds[laterRealId]).toBe(true)

		expect(observedIds[ephemeralId]).toBeNil()
		expect(observedIds[realId]).toEqual(true)

		maid:DoCleaning()
		controller:Destroy()
	end)

	it("persists a real slot's data but never an ephemeral slot's", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(2)
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore()):Store("coins", 12321)

		local ephemeralId = controller.selectEphemeralSlot()
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore()):Store("coins", 98789)

		local raw = (controller.mock :: any):GetRaw(tostring(controller.userId))
		local encoded = if raw ~= nil then HttpService:JSONEncode(raw) else ""

		-- string.find returns multiple values, so bind the first before asserting (expect takes one arg).
		local realIdFound = string.find(encoded, realId, 1, true) ~= nil
		local realValueFound = string.find(encoded, "12321", 1, true) ~= nil
		local ephemeralIdFound = string.find(encoded, ephemeralId, 1, true) ~= nil
		local ephemeralValueFound = string.find(encoded, "98789", 1, true) ~= nil

		expect(realIdFound).toEqual(true)
		expect(realValueFound).toEqual(true)
		expect(ephemeralIdFound).toEqual(false)
		expect(ephemeralValueFound).toEqual(false)

		controller:Destroy()
	end)

	it("destroys the ephemeral slot's in-memory store when it is retired", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.selectEphemeralSlot()
		local store = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore())
		expect(getmetatable(store)).never.toBeNil()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot())

		-- BaseObject.Destroy clears the metatable, so a nil metatable means the store was torn down (and is
		-- now GC-eligible) when the slot was retired, rather than lingering.
		expect(getmetatable(store)).toBeNil()

		controller:Destroy()
	end)

	it("does not disturb the Continue pointer when an ephemeral slot is selected", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(1)
		controller.selectEphemeralSlot()

		expect(controller.hasSaveSlots.LastActiveSlotId.Value).toEqual(realId)

		controller:Destroy()
	end)

	it("tears the ephemeral slot down once it stops being active", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot()
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(ephemeralId))).toEqual(true)

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot())

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(nil)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(ephemeralId))).toEqual(false)
		expect(controller.hasSlotFolder(ephemeralId)).toEqual(false)

		controller:Destroy()
	end)

	it("retires the ephemeral slot when switching to a real slot, keeping the real slots", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local slotA = controller.createAndSelectSlot(1)
		local slotB = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2))
		local ephemeralId = controller.selectEphemeralSlot()

		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotB))

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotB)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(ephemeralId))).toEqual(false)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(slotA))).toEqual(true)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(slotB))).toEqual(true)

		controller:Destroy()
	end)

	it("drives summaries through the ephemeral slot's in-memory store", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.hasSaveSlots:RegisterSummaryProvider("coins", function()
			return Rx.of(42)
		end)

		local ephemeralId = controller.selectEphemeralSlot()

		local metadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(ephemeralId))
		expect(metadata.Summary.coins).toEqual(42)

		controller:Destroy()
	end)

	it("refuses to reset an ephemeral slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot()

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseResetSlot(ephemeralId), 10)

		controller:Destroy()
	end)

	it("duplicates an ephemeral slot into a real slot carrying its live data", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.createAndSelectSlot(1)
		local ephemeralId = controller.selectEphemeralSlot({ SlotName = "Lobby run" })
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore()):Store("Coins", 12)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDuplicateSlot(ephemeralId))

		local metadata = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseGetSlotMetadata(newSlotId))
		expect(metadata.IsEphemeral).never.toEqual(true)
		expect(metadata.SlotName).toEqual("Lobby run")

		local export = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseExportSlot(newSlotId))
		expect(export.data.Coins).toEqual(12)

		-- Duplicating leaves the session running on the ephemeral slot, like any other duplicate.
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(ephemeralId)

		controller:Destroy()
	end)

	it("persists the ephemeral slot and continues play on the new real slot", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot({ SlotName = "Lobby run" })
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore()):Store("Coins", 12)

		local newSlotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromisePersistEphemeralSlot())

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(newSlotId)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(ephemeralId))).toEqual(false)

		local listedIds = {}
		for _, metadata in (SaveSlotDataService :: any):GetSlotList(controller.fakePlayer) do
			listedIds[metadata.SlotId] = true
		end
		expect(listedIds[newSlotId]).toEqual(true)

		-- The copy landed on the default index, whose store is the player's root: the session's data is
		-- there and the SaveSlots system data alongside it survived the merge.
		local data = PromiseTestUtils.awaitFulfilled(
			PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseActiveSlotStore()):LoadAll({})
		)
		expect(data.Coins).toEqual(12)
		expect(data.SaveSlots).never.toBeNil()

		controller:Destroy()
	end)

	it("refuses to persist when the active slot is a real one", function()
		local controller = HasSaveSlotsTestUtils.setup()

		controller.createAndSelectSlot(1)

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromisePersistEphemeralSlot(), 10)

		controller:Destroy()
	end)

	it("ends the session when the ephemeral slot is deleted", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local ephemeralId = controller.selectEphemeralSlot()
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeleteSlot(ephemeralId))

		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(nil)
		expect(PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseHasSlot(ephemeralId))).toEqual(false)
		expect(controller.hasSlotFolder(ephemeralId)).toEqual(false)

		controller:Destroy()
	end)

	it("still resumes the real slot with Continue after an ephemeral session", function()
		local controller = HasSaveSlotsTestUtils.setup()

		local realId = controller.createAndSelectSlot(2)
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot())

		controller.selectEphemeralSlot()
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseDeselectSlot())

		local continuedId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectLastSaveSlot())
		expect(continuedId).toEqual(realId)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(realId)

		controller:Destroy()
	end)
end)
