--!strict
--[[
	Coverage for transferable ephemeral slots: loading one from a shared-store key, building the
	teleport slice that re-saves its live state, and re-selecting it on arrival from the trusted band
	only. Driven against separate player/shared mocked datastores plus the teleport-data test seams.

	@class HasSaveSlots.TransferableEphemeral.spec.lua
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

local EPHEMERAL_KEY = SaveSlotConstants.TELEPORT_DATA_EPHEMERAL_KEY
describe("HasSaveSlots.PromiseSelectTransferableEphemeralSlot", function()
	it("loads a transferable ephemeral slot from a shared-store key", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-1", { data = { Coins = 5, World_2 = { Eggs = 1 } }, slotName = "Snap" })

		local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectTransferableEphemeralSlot("code-1"))
		expect(hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		local data = controller.loadActiveSlotData()
		expect(data.Coins).toEqual(5)
		expect(data.World_2.Eggs).toEqual(1)

		local metadata = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(slotId))
		expect(metadata.IsEphemeral).toEqual(true)

		controller:Destroy()
	end)

	it("rejects when the key holds no export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSelectTransferableEphemeralSlot("missing"))

		controller:Destroy()
	end)

	it("rejects when the shared store holds a value that is not a valid export", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseWrite("corrupt", { notAnExport = true }))
		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSelectTransferableEphemeralSlot("corrupt"))

		controller:Destroy()
	end)

	it("rejects when the shared store read fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		controller.writeTransfer("code-x", { data = { Coins = 1 } })
		controller.sharedMock:FailNextRequests(1)
		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSelectTransferableEphemeralSlot("code-x"))

		controller:Destroy()
	end)

	it("refuses a share code, which is what keeps a leaked one from being played", function()
		local controller = HasSaveSlotsTestUtils.setup()
		-- The key reaching this path comes from the arriving client, so a code a player was handed
		-- must not load here. It is redeemed through PromiseImportEphemeralSaveSlotFromCode instead.
		PromiseTestUtils.awaitFulfilled(
			controller.sharedService:PromiseWrite(
				"shared-code",
				SaveSlotExportUtils.withKind({ data = { Coins = 5 } }, SaveSlotExportUtils.Kind.CODE)
			)
		)

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSelectTransferableEphemeralSlot("shared-code"))

		controller:Destroy()
	end)

	it("refuses an entry written before kinds existed, which may be a code", function()
		local controller = HasSaveSlotsTestUtils.setup()
		PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseWrite("legacy", { data = { Coins = 5 } }))

		PromiseTestUtils.awaitRejected(controller.hasSaveSlots:PromiseSelectTransferableEphemeralSlot("legacy"))

		controller:Destroy()
	end)
end)

describe("HasSaveSlots.PromiseImportEphemeralSaveSlotFromCode", function()
	it("redeems a share code into a transferable ephemeral slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeCode("code-redeem", { data = { Coins = 5 } })

		local slotId =
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode("code-redeem"))
		expect(hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)
		expect(controller.loadActiveSlotData().Coins).toEqual(5)

		controller:Destroy()
	end)

	it("still redeems a code written before kinds existed", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseWrite("legacy-code", { data = { Coins = 9 } }))

		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode("legacy-code"))
		expect(controller.loadActiveSlotData().Coins).toEqual(9)

		controller:Destroy()
	end)

	it("transfers onward under a fresh key, so the code itself is never published", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeCode("code-onward", { data = { Coins = 5 } })
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseImportEphemeralSaveSlotFromCode("code-onward"))

		-- The client carries this key across a teleport and every client can read it, so it must not
		-- be the code -- and the slice must not write a transfer over the code's entry.
		local transferKey = assert(hasSaveSlots.ActiveTransferableEphemeralKey.Value, "No transfer key")
		expect(transferKey).never.toEqual("code-onward")

		local slice = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseBuildEphemeralTransferSlice())
		expect(slice[EPHEMERAL_KEY]).toEqual(transferKey)

		local code = PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseRead("code-onward"))
		expect(code.kind).toEqual(SaveSlotExportUtils.Kind.CODE)

		-- And the fresh key holds a transfer, which is what the arrival path will accept.
		local transfer = PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseRead(transferKey))
		expect(transfer.kind).toEqual(SaveSlotExportUtils.Kind.TRANSFER)

		controller:Destroy()
	end)
end)

describe("HasSaveSlots.PromiseBuildEphemeralTransferSlice", function()
	it("re-saves the live state and carries the key", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-2", { data = { Coins = 5 } })
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectTransferableEphemeralSlot("code-2"))

		-- Mutate live state after loading.
		local store = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseActiveSlotStore())
		store:Store("Coins", 99)

		local slice = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseBuildEphemeralTransferSlice())
		expect(slice[EPHEMERAL_KEY]).toEqual("code-2")

		-- The shared store now holds the mutated live state, not the state we loaded.
		local saved = PromiseTestUtils.awaitFulfilled(controller.sharedService:PromiseRead("code-2"))
		expect(saved.data.Coins).toEqual(99)

		controller:Destroy()
	end)

	it("resolves nil when the active slot is not a transferable ephemeral slot", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(2))
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectSlot(slotId))

		expect(PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseBuildEphemeralTransferSlice())).toBeNil()

		controller:Destroy()
	end)

	it("degrades to nil (does not block the teleport) when the re-save fails", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-5", { data = { Coins = 5 } })
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectTransferableEphemeralSlot("code-5"))

		-- The re-save write fails; the slice must resolve nil rather than reject.
		controller.sharedMock:FailNextRequests(1)
		expect(PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseBuildEphemeralTransferSlice())).toBeNil()

		controller:Destroy()
	end)
end)

describe("HasSaveSlots.PromiseLoadTransferableEphemeralSlotFromTeleport", function()
	it("re-selects the slot from a key in the trusted band", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-3", { data = { Coins = 7 } })

		controller.teleportDataService:SetTrustedArrivedTeleportDataForTesting(
			controller.fakePlayer,
			{ [EPHEMERAL_KEY] = "code-3" }
		)
		controller.teleportDataService:SetNonTrustedArrivedTeleportDataForTesting(controller.fakePlayer, nil) -- seal

		local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseLoadTransferableEphemeralSlotFromTeleport())
		expect(type(slotId)).toEqual("string")
		expect(controller.loadActiveSlotData().Coins).toEqual(7)

		controller:Destroy()
	end)

	it("re-selects the slot from a key in the client band (client-initiated teleport)", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-4", { data = { Coins = 7 } })

		-- Egg-hunt's menu resume is a client-initiated teleport, so the key rides the client band; the
		-- unified arrival read honors it (see PromiseLoadTransferableEphemeralSlotFromTeleport).
		controller.teleportDataService:SetNonTrustedArrivedTeleportDataForTesting(
			controller.fakePlayer,
			{ [EPHEMERAL_KEY] = "code-4" }
		)

		local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseLoadTransferableEphemeralSlotFromTeleport())
		expect(type(slotId)).toEqual("string")
		expect(controller.loadActiveSlotData().Coins).toEqual(7)

		controller:Destroy()
	end)
end)

describe("HasSaveSlots.ActiveTransferableEphemeralKey (replicated for the client teleport provider)", function()
	it("reflects the active transferable-ephemeral key and clears it on deselect", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		controller.writeTransfer("code-6", { data = { Coins = 1 } })

		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectTransferableEphemeralSlot("code-6"))
		expect(hasSaveSlots.ActiveTransferableEphemeralKey.Value).toEqual("code-6")

		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseDeselectSlot())
		expect(hasSaveSlots.ActiveTransferableEphemeralKey.Value).toBeNil()

		controller:Destroy()
	end)

	it("is nil while a normal (non-transferable) slot is active", function()
		local controller = HasSaveSlotsTestUtils.setup()
		local hasSaveSlots = controller.hasSaveSlots
		local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(2))
		PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectSlot(slotId))

		expect(hasSaveSlots.ActiveTransferableEphemeralKey.Value).toBeNil()

		controller:Destroy()
	end)
end)
