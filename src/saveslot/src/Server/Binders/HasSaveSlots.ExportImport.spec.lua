--!strict
--[[
	Export/import coverage for the real HasSaveSlots binder against a mocked datastore. The central
	safety property: export/import never touch the main/default slot (whose store is the shared root
	datastore holding global player data), and imported slots always land at a non-main index.

	@class HasSaveSlots.ExportImport.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local HasSaveSlotsTestUtils = require("HasSaveSlotsTestUtils")
local Jest = require("Jest")
local PromiseTestUtils = require("PromiseTestUtils")
local SaveSlotConstants = require("SaveSlotConstants")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("HasSaveSlots.PromiseExportSlot / PromiseImportSlot", function()
	it("round-trips a non-main slot's data into a fresh non-main slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local sourceSlotId = controller.createSelectAndWrite(2)

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(sourceSlotId))
		expect(export.data.Coins).toEqual(7)
		expect(export.data.World_2.Eggs).toEqual(3)

		local newSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlot(export))
		expect(newSlotId).never.toEqual(sourceSlotId)

		-- Re-export the imported slot to prove its store carries the seeded data (public-API only).
		local reexport = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(newSlotId))
		expect(reexport.data.Coins).toEqual(7)
		expect(reexport.data.World_2.Eggs).toEqual(3)

		controller:Destroy()
	end)

	it("imports into a non-main index even when the main index is free", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local newSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlot({ data = { Coins = 1 } }))

		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(newSlotId))
		expect(metadata.SlotIndex).toEqual(SaveSlotConstants.DEFAULT_SLOT_INDEX + 1)
		expect(metadata.SlotIndex).never.toEqual(SaveSlotConstants.DEFAULT_SLOT_INDEX)

		controller:Destroy()
	end)

	it("carries slot name and summary through the export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local sourceSlotId = PromiseTestUtils.awaitFulfilled(
			hasSaveSlots:PromiseCreateSlot(2, { SlotName = "Hero", Summary = { pct = 42 } })
		)

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(sourceSlotId))
		expect(export.slotName).toEqual("Hero")
		expect(export.summary.pct).toEqual(42)

		local newSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlot(export))
		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(newSlotId))
		expect(metadata.SlotName).toEqual("Hero")

		controller:Destroy()
	end)

	it("carries accrued playtime through the export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local sourceSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(2, { TimePlayed = 3600 }))

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(sourceSlotId))
		expect(export.timePlayed).toEqual(3600)

		local newSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlot(export))
		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(newSlotId))
		expect(metadata.TimePlayed).toEqual(3600)

		controller:Destroy()
	end)

	it("exports the live session's playtime, not just what was last saved", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local sourceSlotId = controller.createSelectAndWrite(2)

		-- Rewind the live session's clock so the export observes ~120s of unflushed play.
		local tracker: any = hasSaveSlots:GetSlotsDataStore()
		tracker._playSessionStart = os.time() - 120
		tracker._playSessionLastFlush = os.time() - 120

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(sourceSlotId))
		expect(export.timePlayed ~= nil and export.timePlayed >= 120).toEqual(true)

		controller:Destroy()
	end)

	it("imports an export written before playtime was carried", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local newSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlot({ data = { Coins = 1 }, slotName = "Hero" }))

		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(newSlotId))
		expect(metadata.SlotName).toEqual("Hero")
		expect(metadata.TimePlayed).toBeNil()

		controller:Destroy()
	end)

	it("refuses to import an export whose timePlayed is not a number", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportSlot(({ data = {}, timePlayed = "600" }) :: any))

		controller:Destroy()
	end)

	it("refuses to export the main slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local mainSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(SaveSlotConstants.DEFAULT_SLOT_INDEX))
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSlot(mainSlotId))

		controller:Destroy()
	end)

	it("exports the main slot when allowMainSlot is set", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local mainSlotId = controller.createSelectAndWrite(SaveSlotConstants.DEFAULT_SLOT_INDEX)

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(mainSlotId, true))
		expect(export.data.Coins).toEqual(7)
		expect(export.data.World_2.Eggs).toEqual(3)

		controller:Destroy()
	end)

	it("strips the SaveSlots system data from a main slot export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local mainSlotId = controller.createSelectAndWrite(SaveSlotConstants.DEFAULT_SLOT_INDEX)
		controller.createSelectAndWrite(2)

		local export = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(mainSlotId, true))
		expect(export.data[SaveSlotConstants.SYSTEM_STORE_KEY]).toBeNil()

		controller:Destroy()
	end)

	it("still refuses the main slot when allowMainSlot is false", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local mainSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(SaveSlotConstants.DEFAULT_SLOT_INDEX))
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSlot(mainSlotId, false))

		controller:Destroy()
	end)

	it("refuses to export a missing slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSlot("does-not-exist"))

		controller:Destroy()
	end)

	it("refuses to import a malformed export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportSlot(({}) :: any))
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportSlot(({ data = 5 }) :: any))

		controller:Destroy()
	end)

	it("rejects import when no non-main index is free", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		-- Only the main index is allowed, so there is no safe (non-main) home for an import.
		hasSaveSlots.MaxSlotCount.Value = 1
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportSlot({ data = { Coins = 1 } }))

		controller:Destroy()
	end)
end)
