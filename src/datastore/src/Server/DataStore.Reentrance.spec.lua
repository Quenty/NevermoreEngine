--!nonstrict
--[[
	@class DataStore.Reentrance.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local DataStoreTestUtils = require("DataStoreTestUtils")
local Jest = require("Jest")
local PromiseTestUtils = require("PromiseTestUtils")
local SignalTestUtils = require("SignalTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("in-flight request cancellation (maid teardown)", function()
	it("cancels a yielding load thread when the DataStore is destroyed (no leaked thread)", function()
		local controller = DataStoreTestUtils.setup()
		controller.mock:BlockRequests()

		local dataStore = controller.newSessionLockedStore()
		local promise = dataStore:PromiseLoadSuccessful()

		expect(promise:IsPending()).toEqual(true)
		expect(controller.mock:GetCallCount("UpdateAsync")).toEqual(1)

		dataStore:Destroy()

		controller.mock:UnblockRequests()
		local everWrote = PromiseTestUtils.awaitValue(function()
			return controller.mock:GetRaw("player_1") ~= nil
		end, 2)
		expect(everWrote).toEqual(false)

		controller:Destroy()
	end)

	it("cancels a yielding save thread when the DataStore is destroyed", function()
		local controller = DataStoreTestUtils.setup()

		local dataStore = controller.newSessionLockedStore()
		expect(PromiseTestUtils.awaitSettled(dataStore:PromiseLoadSuccessful(), 10)).toEqual(true)

		controller.mock:BlockRequests()
		dataStore:Store("coins", 5)
		local savePromise = dataStore:Save()
		expect(savePromise:IsPending()).toEqual(true)

		local versionsBefore = controller.mock:GetCallCount("UpdateAsync")
		dataStore:Destroy()
		controller.mock:UnblockRequests()

		local extraWrites = PromiseTestUtils.awaitValue(function()
			return controller.mock:GetCallCount("UpdateAsync") > versionsBefore + 1
		end, 2)
		expect(extraWrites).toEqual(false)

		controller:Destroy()
	end)
end)

describe("lock command that does not settle", function()
	it("keeps the load pending while the lock command is outstanding, then completes when it settles", function()
		local controller = DataStoreTestUtils.setup()
		controller.mock:BlockRequests()

		local dataStore = controller.newSessionLockedStore()
		local promise = dataStore:PromiseLoadSuccessful()

		expect(promise:IsPending()).toEqual(true)

		controller.mock:UnblockRequests()
		expect(PromiseTestUtils.awaitFulfilled(promise, 10)).toEqual(true)

		controller:Destroy()
	end)

	it("re-loads cleanly on a fresh session after a cancelled in-flight lock command", function()
		local controller = DataStoreTestUtils.setup()
		controller.mock:BlockRequests()

		local first = controller.newSessionLockedStore()
		local firstPromise = first:PromiseLoadSuccessful()
		expect(firstPromise:IsPending()).toEqual(true)
		first:Destroy()
		controller.mock:UnblockRequests()

		local second = controller.newSessionLockedStore()
		expect(PromiseTestUtils.awaitFulfilled(second:PromiseLoadSuccessful(), 10)).toEqual(true)

		controller:Destroy()
	end)
end)

describe("queued update transforms", function()
	it("does not fire SessionStolen from the transform of a superseded save", function()
		local controller = DataStoreTestUtils.setup()

		local dataStore = controller.newSessionLockedStore()
		PromiseTestUtils.awaitFulfilled(dataStore:PromiseLoadSuccessful())
		local stolenList = SignalTestUtils.collectFireList(controller.maid, dataStore.SessionStolen)

		controller.mock:BlockRequests()
		dataStore:Store("coins", 1)
		local supersededSave = dataStore:Save()
		dataStore:Store("coins", 2)
		local latestSave = dataStore:Save()
		PromiseTestUtils.awaitRejected(supersededSave)

		controller.mock:SetRaw("player_1", {
			coins = 0,
			lock = {
				LastUpdateTime = os.time(),
				ActiveSession = {
					SessionId = "thief-session-id",
					PlaceId = 111222333,
					JobId = "thief-job-id",
				},
			},
		})
		controller.mock:UnblockRequests()
		PromiseTestUtils.awaitFulfilled(latestSave)

		expect(#stolenList).toEqual(1)

		controller:Destroy()
	end)

	it("does not fire SessionStolen from the transform of a save queued before Destroy", function()
		local controller = DataStoreTestUtils.setup()

		local dataStore = controller.newSessionLockedStore()
		PromiseTestUtils.awaitFulfilled(dataStore:PromiseLoadSuccessful())
		local stolenList = SignalTestUtils.collectFireList(controller.maid, dataStore.SessionStolen)

		controller.mock:BlockRequests()
		dataStore:Store("coins", 1)
		local savePromise = dataStore:Save()

		controller.mock:SetRaw("player_1", {
			coins = 0,
			lock = {
				LastUpdateTime = os.time(),
				ActiveSession = {
					SessionId = "thief-session-id",
					PlaceId = 111222333,
					JobId = "thief-job-id",
				},
			},
		})
		dataStore:Destroy()
		controller.mock:UnblockRequests()
		PromiseTestUtils.awaitSettled(savePromise, 2)

		expect(#stolenList).toEqual(0)
		expect(controller.mock:GetRaw("player_1").coins).toEqual(0)

		controller:Destroy()
	end)
end)
