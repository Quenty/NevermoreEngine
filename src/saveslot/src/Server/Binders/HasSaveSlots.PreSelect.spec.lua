--!strict
--[[
	Where a selection asks SaveSlotService whether it may proceed, and what it does with the answer. The
	fan-out behind that answer is covered in SaveSlotService.spec.

	@class HasSaveSlots.PreSelect.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local BindToCloseService = require("BindToCloseService")
local DataStoreMock = require("DataStoreMock")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PlayerDataStoreService = require("PlayerDataStoreService")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")
local ServiceBag = require("ServiceBag")

local Workspace = game:GetService("Workspace")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local FAKE_USER_ID = 424243

type Ask = { slotId: string, previousSlotId: string? }

local function setup()
	local maid = Maid.new()

	local serviceBag = ServiceBag.new()
	serviceBag:GetService(require("TeleportDataService"))
	serviceBag:GetService(require("SaveSlotSharedDataStoreService"))
	local bindToCloseService: BindToCloseService.BindToCloseService = serviceBag:GetService(BindToCloseService) :: any
	local playerDataStoreService: PlayerDataStoreService.PlayerDataStoreService =
		serviceBag:GetService(PlayerDataStoreService) :: any
	local binder = serviceBag:GetService(require("HasSaveSlots"))
	serviceBag:Init()
	playerDataStoreService:SetRobloxDataStore(DataStoreMock.new())
	serviceBag:Start()

	local fakePlayer = PlayerMock.new({ UserId = FAKE_USER_ID })
	fakePlayer.Parent = Workspace

	local hasSaveSlots = assert(binder:Bind(fakePlayer), "Failed to bind HasSaveSlots")
	hasSaveSlots.MaxSlotCount.Value = 5

	-- Booting SaveSlotService here would drag a second PlayerMockService into a DataModel another suite is
	-- already using one in, so the question put to it is answered by the test.
	local asks: { Ask } = {}
	local verdict: any = nil
	hasSaveSlots._promisePreSelectFromSaveSlotService = function(_self: any, slotId: string): any
		table.insert(asks, { slotId = slotId, previousSlotId = hasSaveSlots.ActiveSlotId.Value })

		return verdict or Promise.resolved(true)
	end

	maid:GiveTask(function()
		PromiseTestUtils.awaitFulfilled(bindToCloseService:PromiseClose())
		fakePlayer:Destroy()
		serviceBag:Destroy()
	end)

	local function Destroy(_self)
		maid:DoCleaning()
	end

	local controller = {
		serviceBag = serviceBag,
		fakePlayer = fakePlayer,
		hasSaveSlots = hasSaveSlots,
		asks = asks,
		answerWith = function(promise: any)
			verdict = promise
		end,
		Destroy = Destroy,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("HasSaveSlots pre-select", function()
	it("asks before the slot becomes active", function()
		local controller = setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId))

		expect(#controller.asks).toEqual(1)
		expect(controller.asks[1].slotId).toEqual(slotId)
		expect(controller.asks[1].previousSlotId).toBeNil()
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		controller:Destroy()
	end)

	it("reports the selection being replaced when switching slots", function()
		local controller = setup()

		local firstId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		local secondId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstId))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(secondId))

		expect(#controller.asks).toEqual(2)
		expect(controller.asks[2].slotId).toEqual(secondId)
		expect(controller.asks[2].previousSlotId).toEqual(firstId)

		controller:Destroy()
	end)

	it("asks for a new slot and for an ephemeral slot alike", function()
		local controller = setup()

		local newId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectNewSaveSlot())
		local ephemeralId = PromiseTestUtils.awaitFulfilled(
			controller.hasSaveSlots:PromiseSelectEphemeralSlot({ SlotName = "Throwaway" })
		)

		expect(#controller.asks).toEqual(2)
		expect(controller.asks[1].slotId).toEqual(newId)
		expect(controller.asks[2].slotId).toEqual(ephemeralId)

		controller:Destroy()
	end)

	it("does not ask when the slot is already active", function()
		local controller = setup()

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(slotId))

		expect(#controller.asks).toEqual(1)

		controller:Destroy()
	end)

	it("holds the selection until the answer settles", function()
		local controller = setup()

		local gate = Promise.new()
		controller.answerWith(gate)

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		local selection = controller.hasSaveSlots:PromiseSelectSlot(slotId)

		expect(#controller.asks).toEqual(1)
		expect(selection:IsPending()).toEqual(true)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		gate:Resolve(true)

		PromiseTestUtils.awaitFulfilled(selection)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(slotId)

		controller:Destroy()
	end)

	it("rejects the selection and leaves the active slot alone when refused", function()
		local controller = setup()

		controller.answerWith(Promise.resolved(false))

		local slotId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		local selection = controller.hasSaveSlots:PromiseSelectSlot(slotId)

		PromiseTestUtils.awaitRejected(selection, 10)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toBeNil()

		controller:Destroy()
	end)

	it("leaves the previous selection standing when a switch is refused", function()
		local controller = setup()

		local firstId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(1))
		local secondId = PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseCreateSlot(2))
		PromiseTestUtils.awaitFulfilled(controller.hasSaveSlots:PromiseSelectSlot(firstId))

		controller.answerWith(Promise.resolved(false))
		local selection = controller.hasSaveSlots:PromiseSelectSlot(secondId)

		PromiseTestUtils.awaitRejected(selection, 10)
		expect(controller.hasSaveSlots.ActiveSlotId.Value).toEqual(firstId)

		controller:Destroy()
	end)
end)
