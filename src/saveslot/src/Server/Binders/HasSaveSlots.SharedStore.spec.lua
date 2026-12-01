--!strict
--[[
	Coverage for saving/importing slots through the shared store: the real HasSaveSlots binder
	composed with SaveSlotSharedDataStoreService, each backed by its own mocked datastore.

	@class HasSaveSlots.SharedStore.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local HasSaveSlotsTestUtils = require("HasSaveSlotsTestUtils")
local Jest = require("Jest")
local PromiseTestUtils = require("PromiseTestUtils")
local SaveSlotConstants = require("SaveSlotConstants")
local SaveSlotExportUtils = require("SaveSlotExportUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("HasSaveSlots shared-store save/import", function()
	it("saves a non-main slot to the shared store and imports it into a fresh non-main slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local sourceSlotId = controller.createSelectAndWrite(2)
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSaveSlotToSharedDataStore(sourceSlotId, "code-abc"))

		local newSlotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportSlotFromSharedDataStore("code-abc"))
		expect(newSlotId).never.toEqual(sourceSlotId)

		local reexport = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSlot(newSlotId))
		expect(reexport.data.Coins).toEqual(7)
		expect(reexport.data.World_2.Eggs).toEqual(3)

		controller:Destroy()
	end)

	it("rejects import from a missing key", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseImportSlotFromSharedDataStore("nope"))

		controller:Destroy()
	end)

	it("tags what it writes as a share code, keeping it out of the teleport arrival path", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local sourceSlotId = controller.createSelectAndWrite(2)
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSaveSlotToSharedDataStore(sourceSlotId, "code-kind"))

		local stored = PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseRead("code-kind"))
		expect(stored.kind).toEqual(SaveSlotExportUtils.Kind.CODE)

		controller:Destroy()
	end)

	it("refuses to import a transfer snapshot, whose key every client can read", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitFulfilled(
			controller.sharedService:PromiseWrite(
				"transfer-key",
				SaveSlotExportUtils.withKind({ data = { Coins = 5 } }, SaveSlotExportUtils.Kind.TRANSFER)
			)
		)

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseImportSlotFromSharedDataStore("transfer-key"))

		controller:Destroy()
	end)

	it("still imports an entry written before kinds existed", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseWrite("legacy-code", { data = { Coins = 5 } }))

		local newSlotId =
			PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseImportSlotFromSharedDataStore("legacy-code"))
		local reexport = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseExportSlot(newSlotId))
		expect(reexport.data.Coins).toEqual(5)

		controller:Destroy()
	end)

	it("propagates the main-slot guard through a shared-store save", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots

		local mainSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(SaveSlotConstants.DEFAULT_SLOT_INDEX))
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseSaveSlotToSharedDataStore(mainSlotId, "k"))

		controller:Destroy()
	end)

	it("rejects a save when the shared store write fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local sourceSlotId = controller.createSelectAndWrite(2)

		controller.sharedMock:FailNextRequests(1)
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseSaveSlotToSharedDataStore(sourceSlotId, "code-fail"))

		controller:Destroy()
	end)

	it("rejects an import when the shared store read fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local sourceSlotId = controller.createSelectAndWrite(2)
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSaveSlotToSharedDataStore(sourceSlotId, "code-read"))

		controller.sharedMock:FailNextRequests(1)
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportSlotFromSharedDataStore("code-read"))

		controller:Destroy()
	end)
end)
