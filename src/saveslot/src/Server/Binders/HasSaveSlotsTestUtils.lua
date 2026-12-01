--!strict
--[=[
	Shared setup for the [HasSaveSlots] server specs: the binder bound to a [PlayerMock], over mocked
	player and shared datastores.

	@class HasSaveSlotsTestUtils
]=]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local BindToCloseService = require("BindToCloseService")
local DataStoreMock = require("DataStoreMock")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PlayerDataStoreService = require("PlayerDataStoreService")
local PlayerMock = require("PlayerMock")
local PromiseTestUtils = require("PromiseTestUtils")
local SaveSlotExportUtils = require("SaveSlotExportUtils")
local SaveSlotSharedDataStoreService = require("SaveSlotSharedDataStoreService")
local ServiceBag = require("ServiceBag")

local DEFAULT_USER_ID = 424242
local MAX_SLOT_COUNT = 5

local HasSaveSlotsTestUtils = {}

--[=[
	@interface HasSaveSlotsTestOptions
	.mock DataStoreMock? -- the player datastore, defaults to a fresh mock
	@within HasSaveSlotsTestUtils
]=]
export type HasSaveSlotsTestOptions = {
	mock: DataStoreMock.DataStoreMock?,
}

export type HasSaveSlotsTestController = {
	maid: Maid.Maid,
	serviceBag: ServiceBag.ServiceBag,
	binder: any,
	fakePlayer: Player,
	userId: number,
	hasSaveSlots: any,
	mock: DataStoreMock.DataStoreMock,
	sharedMock: DataStoreMock.DataStoreMock,
	sharedService: SaveSlotSharedDataStoreService.SaveSlotSharedDataStoreService,
	teleportDataService: any,
	createAndSelectSlot: (slotIndex: number) -> string,
	createSelectAndWrite: (slotIndex: number) -> string,
	selectEphemeralSlot: (metadata: any?) -> string,
	getSlotMetadata: (slotId: string) -> any,
	readSummary: (slotId: string) -> any,
	matchSummary: (slotId: string, predicate: (any) -> boolean) -> (boolean, any),
	hasSlotFolder: (slotId: string) -> boolean,
	loadActiveSlotData: () -> any,
	writeCode: (key: string, export: SaveSlotExportUtils.SaveSlotExport) -> any,
	writeTransfer: (key: string, export: SaveSlotExportUtils.SaveSlotExport) -> any,
	Destroy: (self: HasSaveSlotsTestController) -> (),
}

--[=[
	Boots a [ServiceBag] with the HasSaveSlots binder and binds it to a fresh [PlayerMock], with room
	for five slots. `Destroy` closes the game before cleaning up, so the player's datastore stops
	saving.

	@param options HasSaveSlotsTestOptions?
	@return HasSaveSlotsTestController
]=]
function HasSaveSlotsTestUtils.setup(options: HasSaveSlotsTestOptions?): HasSaveSlotsTestController
	local maid = Maid.new()

	local mock = (options and options.mock) or DataStoreMock.new()
	local sharedMock = DataStoreMock.new()

	local serviceBag = ServiceBag.new()
	local teleportDataService: any = serviceBag:GetService(require("TeleportDataService"))
	local bindToCloseService: BindToCloseService.BindToCloseService = serviceBag:GetService(BindToCloseService) :: any
	local playerDataStoreService: PlayerDataStoreService.PlayerDataStoreService =
		serviceBag:GetService(PlayerDataStoreService) :: any
	local sharedService: SaveSlotSharedDataStoreService.SaveSlotSharedDataStoreService =
		serviceBag:GetService(SaveSlotSharedDataStoreService) :: any
	local binder = serviceBag:GetService(require("HasSaveSlots"))
	serviceBag:Init()
	playerDataStoreService:SetRobloxDataStore(mock)
	sharedService:SetRobloxDataStore(sharedMock)
	serviceBag:Start()

	local fakePlayer = PlayerMock.new({ UserId = DEFAULT_USER_ID })
	fakePlayer.Parent = Workspace

	local hasSaveSlots = assert(binder:Bind(fakePlayer), "Failed to bind HasSaveSlots")
	hasSaveSlots.MaxSlotCount.Value = MAX_SLOT_COUNT

	maid:GiveTask(function()
		PromiseTestUtils.awaitFulfilled(bindToCloseService:PromiseClose())
		fakePlayer:Destroy()
		serviceBag:Destroy()
	end)

	local controller: HasSaveSlotsTestController
	controller = {
		maid = maid,
		serviceBag = serviceBag,
		binder = binder,
		fakePlayer = fakePlayer,
		userId = DEFAULT_USER_ID,
		hasSaveSlots = hasSaveSlots,
		mock = mock,
		sharedMock = sharedMock,
		sharedService = sharedService,
		teleportDataService = teleportDataService,

		createAndSelectSlot = function(slotIndex: number): string
			local slotId = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseCreateSlot(slotIndex))
			PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectSlot(slotId))
			return slotId
		end,

		createSelectAndWrite = function(slotIndex: number): string
			local slotId = controller.createAndSelectSlot(slotIndex)
			local store = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseActiveSlotStore())
			store:Store("Coins", 7)
			store:GetSubStore("World_2"):Store("Eggs", 3)
			return slotId
		end,

		selectEphemeralSlot = function(metadata: any?): string
			return PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseSelectEphemeralSlot(metadata))
		end,

		getSlotMetadata = function(slotId: string): any
			return PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseGetSlotMetadata(slotId))
		end,

		readSummary = function(slotId: string): any
			local metadata = controller.getSlotMetadata(slotId)
			return metadata and metadata.Summary
		end,

		matchSummary = function(slotId: string, predicate: (any) -> boolean): (boolean, any)
			local summary = controller.readSummary(slotId)
			return summary ~= nil and predicate(summary), summary
		end,

		hasSlotFolder = function(slotId: string): boolean
			local container = fakePlayer:FindFirstChild("SaveSlots")
			return container ~= nil and container:FindFirstChild(slotId) ~= nil
		end,

		loadActiveSlotData = function(): any
			local store = PromiseTestUtils.awaitFulfilled(hasSaveSlots:PromiseActiveSlotStore())
			return PromiseTestUtils.awaitFulfilled(store:LoadAll({}))
		end,

		writeCode = function(key: string, export: SaveSlotExportUtils.SaveSlotExport): any
			return PromiseTestUtils.awaitFulfilled(
				sharedService:PromiseWrite(key, SaveSlotExportUtils.withKind(export, SaveSlotExportUtils.Kind.CODE))
			)
		end,

		writeTransfer = function(key: string, export: SaveSlotExportUtils.SaveSlotExport): any
			return PromiseTestUtils.awaitFulfilled(
				sharedService:PromiseWrite(key, SaveSlotExportUtils.withKind(export, SaveSlotExportUtils.Kind.TRANSFER))
			)
		end,

		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

return HasSaveSlotsTestUtils
