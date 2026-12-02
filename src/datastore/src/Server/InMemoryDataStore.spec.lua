--!nonstrict
--[[
	@class InMemoryDataStore.spec.lua
]]
local require = require(script.Parent.loader).load(script)

local DataStoreTestUtils = require("DataStoreTestUtils")
local InMemoryDataStore = require("InMemoryDataStore")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local ObservableSpy = require("ObservableSpy")
local PromiseTestUtils = require("PromiseTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local CASE_NAME_BY_BACKEND = {
	DataStore = "matrix: DataStore over DataStoreMock",
	InMemoryDataStore = "matrix: InMemoryDataStore",
}

local function setup(options: { backend: "DataStore" | "InMemoryDataStore" })
	local maid = Maid.new()

	local newStore
	if options.backend == "DataStore" then
		local dataStoreController = maid:Add(DataStoreTestUtils.setup())
		newStore = function()
			return dataStoreController.newDataStore()
		end
	else
		newStore = function()
			return maid:Add(InMemoryDataStore.new())
		end
	end

	local controller = {
		maid = maid,
		newStore = newStore,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

for _, backend in { "DataStore", "InMemoryDataStore" } do
	describe(CASE_NAME_BY_BACKEND[backend], function()
		it("loads the default value when the key is empty", function()
			local controller = setup({ backend = backend })
			expect(PromiseTestUtils.awaitFulfilled(controller.newStore():Load("coins", 99))).toEqual(99)
			controller:Destroy()
		end)

		it("round-trips a stored value", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("coins", 5)
			expect(PromiseTestUtils.awaitFulfilled(store:Load("coins"))).toEqual(5)
			controller:Destroy()
		end)

		it("round-trips multiple keys and loads defaults for missing ones", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("coins", 5)
			store:Store("gems", 10)

			local all = PromiseTestUtils.awaitFulfilled(store:LoadAll())
			expect(all.coins).toEqual(5)
			expect(all.gems).toEqual(10)
			expect(PromiseTestUtils.awaitFulfilled(store:Load("missing", "default"))).toEqual("default")
			controller:Destroy()
		end)

		it("deletes a key so it no longer loads", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("a", 1)
			store:Store("b", 2)
			store:Delete("a")

			local all = PromiseTestUtils.awaitFulfilled(store:LoadAll())
			expect(all.a).toEqual(nil)
			expect(all.b).toEqual(2)
			controller:Destroy()
		end)

		it("overwrites the whole view", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("a", 1)
			store:Store("b", 2)
			store:Overwrite({ c = 3 })

			local all = PromiseTestUtils.awaitFulfilled(store:LoadAll())
			expect(all.a).toEqual(nil)
			expect(all.b).toEqual(nil)
			expect(all.c).toEqual(3)
			controller:Destroy()
		end)

		it("wipes to empty", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("a", 1)
			store:Wipe()
			expect(PromiseTestUtils.awaitFulfilled(store:LoadAll({}))).toEqual({})
			controller:Destroy()
		end)

		it("round-trips substore values and nests them under the parent", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:GetSubStore("inventory"):Store("sword", true)

			expect(PromiseTestUtils.awaitFulfilled(store:GetSubStore("inventory"):Load("sword"))).toEqual(true)

			local all = PromiseTestUtils.awaitFulfilled(store:LoadAll())
			expect(all.inventory.sword).toEqual(true)
			controller:Destroy()
		end)

		it("lists the top-level keys", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			store:Store("a", 1)
			store:Store("b", 2)

			local keys = PromiseTestUtils.awaitFulfilled(store:PromiseKeyList())
			table.sort(keys)
			expect(keys).toEqual({ "a", "b" })
			controller:Destroy()
		end)

		it("stores table values by deep copy, immune to later mutation of the source", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()
			local source = { count = 1 }
			store:Store("data", source)
			source.count = 999

			expect(PromiseTestUtils.awaitFulfilled(store:Load("data")).count).toEqual(1)
			controller:Destroy()
		end)

		it("observes a key: emits the initial value then updates on store", function()
			local controller = setup({ backend = backend })
			local store = controller.newStore()

			local seen = controller.maid:Add(ObservableSpy.new(store:Observe("coins", 0)))

			expect(#seen >= 1).toBe(true)
			expect(seen[1]).toEqual(0)

			store:Store("coins", 7)
			expect(seen[#seen]).toEqual(7)

			controller:Destroy()
		end)
	end)
end

describe("matrix: cross-implementation consistency", function()
	it("yields the same view for the same op sequence on both roots", function()
		local dataStoreController = setup({ backend = "DataStore" })
		local inMemoryController = setup({ backend = "InMemoryDataStore" })

		local function runOps(store)
			store:Store("coins", 5)
			store:Store("gems", 10)
			store:GetSubStore("inventory"):Store("sword", true)
			store:Delete("gems")
			return PromiseTestUtils.awaitFulfilled(store:LoadAll())
		end

		local persistedView = runOps(dataStoreController.newStore())
		local inMemoryView = runOps(inMemoryController.newStore())

		expect(inMemoryView).toEqual(persistedView)

		dataStoreController:Destroy()
		inMemoryController:Destroy()
	end)
end)

describe("InMemoryDataStore isolation and non-persistence", function()
	it("does not share data between separate instances", function()
		local controller = setup({ backend = "InMemoryDataStore" })
		local first = controller.newStore()
		first:Store("coins", 5)

		local second = controller.newStore()
		expect(PromiseTestUtils.awaitFulfilled(second:Load("coins", 0))).toEqual(0)

		controller:Destroy()
	end)

	it("resolves Save as a no-op", function()
		local controller = setup({ backend = "InMemoryDataStore" })
		local store = controller.newStore()
		store:Store("coins", 5)

		expect(PromiseTestUtils.awaitFulfilled(store:Save())).toEqual(nil)
		expect(PromiseTestUtils.awaitFulfilled(store:Load("coins"))).toEqual(5)

		controller:Destroy()
	end)

	it("resolves reads immediately with no parent to sync from", function()
		local controller = setup({ backend = "InMemoryDataStore" })
		local store = controller.newStore()

		expect(PromiseTestUtils.awaitFulfilled(store:LoadAll({}))).toEqual({})

		controller:Destroy()
	end)
end)

return nil
