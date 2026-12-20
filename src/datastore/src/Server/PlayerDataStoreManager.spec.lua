--!strict
--[[
	@class PlayerDataStoreManager.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local Players = game:GetService("Players")

local DataStoreTestUtils = require("DataStoreTestUtils")
local Jest = require("Jest")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")
local StepUtils = require("StepUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("PlayerDataStoreManager.GetDataStore", function()
	it("should return a datastore for a fresh user", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = controller.manager:GetDataStore(1)
		expect(dataStore).never.toBeNil()

		controller:Destroy()
	end)

	it("should cache the datastore per user", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local first = controller.manager:GetDataStore(1)
		local second = controller.manager:GetDataStore(1)
		expect(first).toEqual(second)

		local other = controller.manager:GetDataStore(2)
		expect((first == other)).toEqual(false)

		controller:Destroy()
	end)

	it("should apply the key generator", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect((dataStore:GetKey())).toEqual("user_1")

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager PlayerMock support", function()
	it("resolves a datastore for a PlayerMock keyed by its seeded UserId", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = PlayerMock.new({ UserId = 42 })
		local dataStore = assert(controller.manager:GetDataStore(player), "No dataStore")
		expect(dataStore).never.toBeNil()
		expect((dataStore:GetKey())).toEqual("user_42")

		player:Destroy()
		controller:Destroy()
	end)

	it("shares the same datastore between the mock and its numeric userId (unified state)", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = PlayerMock.new({ UserId = 42 })
		local viaMock = controller.manager:GetDataStore(player)
		local viaUserId = controller.manager:GetDataStore(42)
		expect(viaMock).toEqual(viaUserId)

		player:Destroy()
		controller:Destroy()
	end)

	it("rejects a plain Folder that is not a PlayerMock", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local folder = Instance.new("Folder")
		expect(function()
			controller.manager:GetDataStore(folder :: any)
		end).toThrow()

		folder:Destroy()
		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager.PromiseDataStore", function()
	it("should resolve the datastore and load successfully against a healthy mock", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = PromiseTestUtils.awaitFulfilled(controller.manager:PromiseDataStore(1), 10)
		expect(dataStore).never.toBeNil()

		expect(PromiseTestUtils.awaitFulfilled(dataStore:PromiseLoadSuccessful(), 10)).toEqual(true)

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager persistence", function()
	it("should round-trip a stored value across a removal/reload", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		dataStore:Store("coins", 5)

		controller.manager:RemovePlayerDataStore(1)

		local reloaded = PromiseTestUtils.awaitFulfilled(controller.manager:PromiseDataStore(1), 10)

		local value = PromiseTestUtils.awaitFulfilled(reloaded:Load("coins"), 10)
		expect(value).toEqual(5)

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager.AddRemovingCallback", function()
	it("should invoke the removing callback when a user's datastore is removed", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local ran = false
		controller.manager:AddRemovingCallback(function()
			ran = true
			return nil
		end)

		controller.manager:GetDataStore(1)

		PromiseTestUtils.awaitFulfilled(controller.manager:PromiseAllSaves(), 10)

		expect(ran).toEqual(true)

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager.PromiseAllSaves", function()
	it("should resolve after removing all datastores and flushing pending saves", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		assert(controller.manager:GetDataStore(1), "No dataStore"):Store("coins", 1)
		assert(controller.manager:GetDataStore(2), "No dataStore"):Store("coins", 2)

		PromiseTestUtils.awaitFulfilled(controller.manager:PromiseAllSaves(), 10)

		controller:Destroy()
	end)
end)

-- Models a closing server the way Roblox actually behaves: PlayerRemoving fires for everyone still in
-- the server and does the save-and-close, and the close is held open until those removals flush.
describe("PlayerDataStoreManager server shutdown", function()
	it("saves the staged data and releases the lock for the leaving player", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		expect(controller.storeAndAwaitLock()).toEqual(true)

		controller.manager:RemovePlayerDataStore(1)
		PromiseTestUtils.awaitFulfilled(controller.bindToCloseService:PromiseClose(), 10)

		local raw = controller.mock:GetRaw("user_1")
		expect(raw.coins).toEqual(5)
		expect(raw.lock).toEqual(nil)

		controller:Destroy()
	end)

	it("releases the lock for every player still in the server", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		assert(controller.manager:GetDataStore(1), "No dataStore"):Store("coins", 1)
		assert(controller.manager:GetDataStore(2), "No dataStore"):Store("coins", 2)

		expect(controller.mock:GetRaw("user_1").lock).never.toBeNil()
		expect(controller.mock:GetRaw("user_2").lock).never.toBeNil()

		controller.manager:RemovePlayerDataStore(1)
		controller.manager:RemovePlayerDataStore(2)
		PromiseTestUtils.awaitFulfilled(controller.bindToCloseService:PromiseClose(), 10)

		expect(controller.mock:GetRaw("user_1").lock).toEqual(nil)
		expect(controller.mock:GetRaw("user_2").lock).toEqual(nil)
		expect(controller.mock:GetRaw("user_1").coins).toEqual(1)
		expect(controller.mock:GetRaw("user_2").coins).toEqual(2)

		controller:Destroy()
	end)

	it("destroys each store once its removal has flushed", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect(PromiseTestUtils.awaitSettled(dataStore:PromiseLoadSuccessful(), 10)).toEqual(true)

		controller.manager:RemovePlayerDataStore(1)
		PromiseTestUtils.awaitFulfilled(controller.bindToCloseService:PromiseClose(), 10)

		expect(getmetatable(dataStore)).toBeNil()

		controller:Destroy()
	end)

	it("does not resolve the close while a PlayerRemoving save is still in flight", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		-- An async removing callback pushes the write past the moment the close is requested, which is
		-- exactly the window where waiting on pending saves alone finds nothing to wait for.
		local removing = Promise.new()
		controller.manager:AddRemovingCallback(function()
			return removing
		end)

		expect(controller.storeAndAwaitLock()).toEqual(true)

		-- PlayerRemoving lands first, then the server begins closing.
		controller.manager:RemovePlayerDataStore(1)

		local closePromise = controller.bindToCloseService:PromiseClose()
		expect(closePromise:IsPending()).toEqual(true)

		removing:Resolve()
		PromiseTestUtils.awaitFulfilled(closePromise, 10)

		-- The close resolving has to mean the write landed. If it can resolve first, the real server
		-- dies here with the session still locked and no other server able to release it.
		local raw = controller.mock:GetRaw("user_1")
		expect(raw.coins).toEqual(5)
		expect(raw.lock).toEqual(nil)

		controller:Destroy()
	end)

	it("closes cleanly when a store's load failed, leaking no rejection and writing no lock", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.mock:FailAllRequests()

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")

		expect(PromiseTestUtils.awaitFulfilled(dataStore:PromiseLoadSuccessful(), 10)).toEqual(false)

		controller.manager:RemovePlayerDataStore(1)
		PromiseTestUtils.awaitFulfilled(controller.bindToCloseService:PromiseClose(), 10)

		expect(controller.mock:GetRaw("user_1")).toBeNil()

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager datastore configuration", function()
	it("applies the configured autosave interval to created datastores", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.manager:SetAutoSaveTimeSeconds(14)

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect((dataStore:GetAutoSaveTimeSeconds())).toEqual(14)

		controller:Destroy()
	end)

	it("leaves the datastore default alone when unconfigured", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect((dataStore:GetAutoSaveTimeSeconds())).toEqual(60 * 5)

		controller:Destroy()
	end)

	it("applies nil autosave (syncing disabled) rather than treating it as unconfigured", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.manager:SetAutoSaveTimeSeconds(nil)

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect(dataStore:GetAutoSaveTimeSeconds()).toBeNil()

		controller:Destroy()
	end)

	it("configures every datastore it creates, not just the first", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.manager:SetAutoSaveTimeSeconds(14)

		controller.manager:GetDataStore(1)
		local second = assert(controller.manager:GetDataStore(2), "No dataStore")
		expect((second:GetAutoSaveTimeSeconds())).toEqual(14)

		controller:Destroy()
	end)

	it("rejects configuration once a datastore has been created", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.manager:GetDataStore(1)

		expect(function()
			controller.manager:SetAutoSaveTimeSeconds(14)
		end).toThrow()
		expect(function()
			controller.manager:SetLoadRetryOptions({ initialWaitTime = 1, maxAttempts = 2, printWarning = false })
		end).toThrow()
		expect(function()
			controller.manager:SetSessionMessagingCloseDelaySeconds(0.5)
		end).toThrow()

		controller:Destroy()
	end)

	it("forwards load retry options to created datastores", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local retryOptions = { exponential = 1, initialWaitTime = 0.1, maxAttempts = 2, printWarning = false }
		controller.manager:SetLoadRetryOptions(retryOptions)

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect((dataStore:GetLoadRetryOptions())).toEqual(retryOptions)

		controller:Destroy()
	end)

	it("forwards the session messaging close delay to created datastores", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		controller.manager:SetSessionMessagingCloseDelaySeconds(0.5)

		local dataStore = assert(controller.manager:GetDataStore(1), "No dataStore")
		expect((dataStore:GetSessionMessagingCloseDelaySeconds())).toEqual(0.5)

		controller:Destroy()
	end)
end)

describe("PlayerDataStoreManager.PromiseDataStore after a removal", function()
	it("opens the datastore again for a player who stays", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = controller.maid:Add(PlayerMock.new({ UserId = 42 }))
		player.Parent = Players
		local first = controller.manager:GetDataStore(player)
		controller.manager:RemovePlayerDataStore(player)

		local second = PromiseTestUtils.awaitFulfilled(controller.manager:PromiseDataStore(player))
		expect(second).never.toBeNil()
		expect((second == first)).toEqual(false)

		controller:Destroy()
	end)

	it("rejects for a player who left while their data was being removed", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = controller.maid:Add(PlayerMock.new({ UserId = 42 }))
		player.Parent = Players
		controller.manager:GetDataStore(player)
		controller.manager:RemovePlayerDataStore(42)
		PlayerMock.kick(player)

		PromiseTestUtils.awaitRejected(controller.manager:PromiseDataStore(player))

		controller:Destroy()
	end)

	it("rejects for a player who left after their data was removed", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = controller.maid:Add(PlayerMock.new({ UserId = 42 }))
		player.Parent = Players
		controller.manager:GetDataStore(player)
		PlayerMock.kick(player)
		StepUtils.deferWait()
		PromiseTestUtils.awaitFulfilled(controller.manager:PromiseSessionClosed(42))

		PromiseTestUtils.awaitRejected(controller.manager:PromiseDataStore(player))

		controller:Destroy()
	end)

	it("still opens the datastore by userId after the player left", function()
		local controller = DataStoreTestUtils.setupDataStoreManager()

		local player = controller.maid:Add(PlayerMock.new({ UserId = 42 }))
		player.Parent = Players
		controller.manager:GetDataStore(player)
		PlayerMock.kick(player)

		local dataStore = PromiseTestUtils.awaitFulfilled(controller.manager:PromiseDataStore(42))
		expect(dataStore).never.toBeNil()

		controller:Destroy()
	end)
end)
