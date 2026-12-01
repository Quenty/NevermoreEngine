--!strict
--[[
	Coverage for the code convenience: exporting a slot to a generated code and loading that code into
	a fresh transferable ephemeral slot. Driven against separate player/shared mocked datastores.

	@class HasSaveSlots.Code.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local HasSaveSlotsTestUtils = require("HasSaveSlotsTestUtils")
local Jest = require("Jest")
local PromiseTestUtils = require("PromiseTestUtils")
local SaveSlotConstants = require("SaveSlotConstants")

local HttpService = game:GetService("HttpService")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("HasSaveSlots export-to-code / load-from-code", function()
	it("round-trips a slot through a code into a fresh ephemeral slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local sourceSlotId = controller.createSelectAndWrite(2)

		local code = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToCode(sourceSlotId))
		expect(type(code)).toEqual("string")

		local ephemeralSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode(code))
		expect(hasSaveSlots.ActiveSlotId.Value).toEqual(ephemeralSlotId)

		local data = controller.loadActiveSlotData()
		expect(data.Coins).toEqual(7)
		expect(data.World_2.Eggs).toEqual(3)

		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(ephemeralSlotId))
		expect(metadata.IsEphemeral).toEqual(true)

		controller:Destroy()
	end)

	it("defaults the exported slot to the active slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.createSelectAndWrite(2)

		local code = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToCode())
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode(code))
		expect(controller.loadActiveSlotData().Coins).toEqual(7)

		controller:Destroy()
	end)

	it("refuses to export the main slot to a code", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local mainSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(SaveSlotConstants.DEFAULT_SLOT_INDEX))
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectSlot(mainSlotId))

		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSaveSlotToCode())

		controller:Destroy()
	end)

	it("rejects loading an unknown code", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode("nope"))

		controller:Destroy()
	end)

	it("exports a slot as JSON that decodes back to its data", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.createSelectAndWrite(2)

		local json = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToJson())
		expect(type(json)).toEqual("string")

		local decoded = HttpService:JSONDecode(json)
		expect(decoded.data.Coins).toEqual(7)
		expect(decoded.data.World_2.Eggs).toEqual(3)

		controller:Destroy()
	end)

	it("refuses to export the main slot as JSON", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local mainSlotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(SaveSlotConstants.DEFAULT_SLOT_INDEX))
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectSlot(mainSlotId))

		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSaveSlotToJson())

		controller:Destroy()
	end)

	it("generates a sanity-checkable default code (date-state-user-token)", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.createSelectAndWrite(2)

		local code = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToCode())
		-- Date-prefixed, lowercase alphanumeric + hyphens, safe as a datastore key.
		expect(string.match(code, "^%d%d%d%d%d%d%d%d%-") ~= nil).toEqual(true)
		expect(string.match(code, "^[a-z0-9%-]+$") ~= nil).toEqual(true)
		expect(#code <= 50).toEqual(true)

		controller:Destroy()
	end)

	it("honors an injected code generator", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		hasSaveSlots:SetCodeGenerator(function(generatorContext)
			return `custom-{generatorContext.slotIndex}`
		end)
		local sourceSlotId = controller.createSelectAndWrite(2)

		local code = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToCode(sourceSlotId))
		expect(code).toEqual("custom-2")

		-- The custom code still round-trips through the shared store.
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode(code))
		expect(controller.loadActiveSlotData().Coins).toEqual(7)

		controller:Destroy()
	end)

	it("rejects export-to-code when the shared store write fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.createSelectAndWrite(2)

		controller.sharedMock:FailNextRequests(1)
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseExportSaveSlotToCode())

		controller:Destroy()
	end)

	it("rejects load-from-code when the shared store read fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.createSelectAndWrite(2)
		local code = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseExportSaveSlotToCode())

		controller.sharedMock:FailNextRequests(1)
		PromiseTestUtils.awaitRejected(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode(code))

		controller:Destroy()
	end)
end)
