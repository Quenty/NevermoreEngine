--!strict
--[[
	Coverage for the server chat-tag API against a PlayerMock. No real player joins a headless Open
	Cloud place, so a mock has to be able to reach a chat tag the same way a joined player does --
	through the PlayerBinder-backed HasChatTags, with the test creating nothing by hand but the mock.

	The built-in (dev) and (mod) tags are switched off per test: they resolve through PermissionService,
	which is a different question than whether a mock can be tagged at all.

	@class ChatProviderService.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local ChatProviderService = require("ChatProviderService")
local ChatTagConstants = require("ChatTagConstants")
local ChatTagDataUtils = require("ChatTagDataUtils")
local HasChatTagsConstants = require("HasChatTagsConstants")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PermissionProviderUtils = require("PermissionProviderUtils")
local PermissionService = require("PermissionService")
local PlayerMockService = require("PlayerMockService")
local PromiseTestUtils = require("PromiseTestUtils")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local DEMO_TAG = ChatTagDataUtils.createChatTagData({
	TagText = "[DEMO]",
	TagPriority = 5,
	TagColor = Color3.fromRGB(245, 163, 27),
})

local remoteNameCounter = 0

type SetupOptions = {
	creatorUserId: number?,
}

local function setup(options: SetupOptions?)
	local creatorUserId = if options then options.creatorUserId else nil
	local maid = Maid.new()

	local serviceBag = ServiceBag.new()
	local container = Instance.new("Folder")
	container.Name = "ChatProviderServiceSpecContainer"
	container.Parent = Workspace

	local chatProviderService: any = serviceBag:GetService(ChatProviderService)
	local permissionService: any = serviceBag:GetService(PermissionService)
	local playerMockService: any = serviceBag:GetService(PlayerMockService)

	serviceBag:Init()

	if creatorUserId then
		remoteNameCounter += 1
		permissionService:SetProviderFromConfig(PermissionProviderUtils.createSingleUserConfig({
			userId = creatorUserId,
			remoteFunctionName = string.format("ChatProviderServiceSpecRemote%d", remoteNameCounter),
		}))
	end

	serviceBag:Start()

	if not creatorUserId then
		chatProviderService:SetDeveloperTag(nil)
		chatProviderService:SetAdminTag(nil)
	end

	local mocks: { Player } = {}
	local bagDestroyed = false

	local function destroyBag()
		if not bagDestroyed then
			bagDestroyed = true
			serviceBag:Destroy()
		end
	end

	maid:GiveTask(function()
		destroyBag()

		for _, mock in mocks do
			mock:Destroy()
		end
		table.clear(mocks)

		container:Destroy()
	end)

	local controller = {
		chatProviderService = chatProviderService,
		newMock = function(userId: number?): Player
			local mock = playerMockService:CreatePlayer(if userId then { UserId = userId } else nil)
			mock.Parent = container
			table.insert(mocks, mock)
			return mock
		end,
		destroyBag = destroyBag,
		getTagCount = function(player: Player): number
			local tagContainer = player:FindFirstChild(HasChatTagsConstants.TAG_CONTAINER_NAME)
			return if tagContainer then #tagContainer:GetChildren() else 0
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("ChatProviderService.PromiseAddChatTag", function()
	it("tags a player mock", function()
		local controller = setup()
		local player = controller.newMock()

		local tag = PromiseTestUtils.awaitFulfilled(controller.chatProviderService:PromiseAddChatTag(player, DEMO_TAG))

		expect(tag:GetAttribute(ChatTagConstants.TAG_TEXT_ATTRIBUTE)).toBe(DEMO_TAG.TagText)
		expect(tag:IsDescendantOf(player)).toBe(true)

		controller:Destroy()
	end)

	it("drops the tag when the instance is destroyed", function()
		local controller = setup()
		local player = controller.newMock()

		local tag = PromiseTestUtils.awaitFulfilled(controller.chatProviderService:PromiseAddChatTag(player, DEMO_TAG))
		tag:Destroy()

		expect(tag:IsDescendantOf(player)).toBe(false)

		controller:Destroy()
	end)
end)

describe("ChatProviderService.SetDeveloperTag", function()
	local CREATOR_USER_ID = 4242

	it("tags the creator", function()
		local controller = setup({ creatorUserId = CREATOR_USER_ID })
		local player = controller.newMock(CREATOR_USER_ID)

		expect(controller.getTagCount(player)).toBe(1)

		controller:Destroy()
	end)

	it("leaves everybody else alone", function()
		local controller = setup({ creatorUserId = CREATOR_USER_ID })
		local player = controller.newMock(CREATOR_USER_ID + 1)

		expect(controller.getTagCount(player)).toBe(0)

		controller:Destroy()
	end)

	it("stops tagging once its bag is destroyed", function()
		local controller = setup({ creatorUserId = CREATOR_USER_ID })
		controller.destroyBag()

		local player = controller.newMock(CREATOR_USER_ID)

		expect(controller.getTagCount(player)).toBe(0)

		controller:Destroy()
	end)
end)

describe("ChatProviderService.ClearChatTags", function()
	it("clears a player mock's tags", function()
		local controller = setup()
		local player = controller.newMock()

		local tag = PromiseTestUtils.awaitFulfilled(controller.chatProviderService:PromiseAddChatTag(player, DEMO_TAG))
		controller.chatProviderService:ClearChatTags(player)

		expect(tag.Parent).toBe(nil)

		controller:Destroy()
	end)
end)
