--!strict
--[[
	@class ObservableSortedList.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ObservableSortedList = require("ObservableSortedList")
local ObservableSortedListTestUtils = require("ObservableSortedListTestUtils")
local ObservableSpy = require("ObservableSpy")
local Rx = require("Rx")
local ValueObject = require("ValueObject")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ObservableSortedList", function()
	describe("Add", function()
		it("should insert a value synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("b", 2)

			expect(list:Get(1)).toEqual("b")
			maid:Destroy()
		end)

		it("should accept an observable as sort value", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			-- Cast: the recursive Observable type does not unify structurally inside Add's union.
			list:Add("b", Rx.of(2) :: any)
			list:Add("a", Rx.of(1) :: any)

			expect(list:Get(1)).toEqual("a")
			expect(list:Get(2)).toEqual("b")
			maid:Destroy()
		end)

		it("should sort items by value synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("b", 2)
			list:Add("a", 1)

			expect(list:Get(1)).toEqual("a")
			expect(list:Get(2)).toEqual("b")
			maid:Destroy()
		end)

		it("should preserve insertion order for equal sort values", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 0)
			list:Add("b", 0)
			list:Add("c", 0)

			expect(list:GetList()).toEqual({ "a", "b", "c" })
			maid:Destroy()
		end)

		it("should remove items via cleanup function", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)

			removeB()

			expect(list:GetList()).toEqual({ "a", "c" })

			removeA()

			expect(list:GetList()).toEqual({ "c" })
			maid:Destroy()
		end)

		it("should re-sort when sort value changes", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValueA = maid:Add(ValueObject.new(1, "number"))
			local sortValueB = maid:Add(ValueObject.new(2, "number"))
			local sortValueC = maid:Add(ValueObject.new(3, "number"))

			list:Add("a", sortValueA:Observe())
			list:Add("b", sortValueB:Observe())
			list:Add("c", sortValueC:Observe())

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortValueA.Value = 10

			expect(list:GetList()).toEqual({ "b", "c", "a" })

			sortValueA:Destroy()
			sortValueB:Destroy()
			sortValueC:Destroy()
			maid:Destroy()
		end)

		it("should support reversed sort order", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new(true))
			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "c", "b", "a" })
			maid:Destroy()
		end)
	end)

	describe("Get", function()
		it("should return nil for unset values", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			expect(list:Get(1)).toEqual(nil)
			maid:Destroy()
		end)
	end)

	describe("GetCount", function()
		it("should update after deferred events fire", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))

			list:_testForceFireEvents()

			expect(list:GetCount()).toEqual(2)
			maid:Destroy()
		end)
	end)

	describe("GetList", function()
		it("should return a sorted list synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("c", 3)
			list:Add("a", 1)
			list:Add("b", 2)

			local result = list:GetList()
			expect(#result).toEqual(3)
			expect(result[1]).toEqual("a")
			expect(result[2]).toEqual("b")
			expect(result[3]).toEqual("c")
			maid:Destroy()
		end)
	end)

	describe("Contains", function()
		it("should return true for items in the list synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))

			expect(list:Contains("a")).toEqual(true)
			expect(list:Contains("b")).toEqual(true)
			expect(list:Contains("c")).toEqual(false)
			maid:Destroy()
		end)
	end)

	describe("ObserveCount", function()
		it("should fire on add and remove", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local seenCounts = ObservableSpy.new(list:ObserveCount())

			local removeA = list:Add("a", 1)
			list:_testForceFireEvents()

			list:Add("b", 2)
			list:_testForceFireEvents()

			removeA()
			list:_testForceFireEvents()

			seenCounts:Destroy()

			expect(seenCounts[1]).toEqual(0)
			expect(seenCounts[2]).toEqual(1)
			expect(seenCounts[3]).toEqual(2)
			expect(seenCounts[4]).toEqual(1)
			maid:Destroy()
		end)
	end)

	describe("ObserveIndex", function()
		it("should fire for adjacent element on removal", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local seenIndices = ObservableSpy.new(list:ObserveIndex(3))

			expect(#seenIndices).toEqual(1)
			expect(seenIndices[1]).toEqual(3)

			removeB()
			list:_testForceFireEvents()

			seenIndices:Destroy()

			expect(#seenIndices).toEqual(2)
			expect(seenIndices[2]).toEqual(2)
			maid:Destroy()
		end)

		it("should fire for all elements after a removed element", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			expect(list:GetCount()).toEqual(5)

			local seenIndicesForE = ObservableSpy.new(list:ObserveIndex(5))

			expect(#seenIndicesForE).toEqual(1)
			expect(seenIndicesForE[1]).toEqual(5)

			removeB()
			list:_testForceFireEvents()

			expect(list:GetCount()).toEqual(4)
			expect(list:GetList()).toEqual({ "a", "c", "d", "e" })

			expect(#seenIndicesForE).toEqual(2)
			expect(seenIndicesForE[2]).toEqual(4)

			seenIndicesForE:Destroy()
			maid:Destroy()
		end)
	end)

	describe("ObserveAtIndex", function()
		it("should fire when item at position changes", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local seenItems = ObservableSpy.new(list:ObserveAtIndex(2))

			expect(#seenItems).toEqual(1)
			expect(seenItems[1]).toEqual("b")

			removeB()
			list:_testForceFireEvents()

			seenItems:Destroy()

			expect(#seenItems).toEqual(2)
			expect(seenItems[2]).toEqual("c")
			maid:Destroy()
		end)
	end)

	describe("ObserveItemsBrio", function()
		it("should fire for existing and new items", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())

			expect(#seenBrios).toEqual(2)

			list:Add("c", 3)
			list:_testForceFireEvents()

			expect(#seenBrios).toEqual(3)

			seenBrios:Destroy()
			maid:Destroy()
		end)

		it("should kill brio when item is removed", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())

			expect(#seenBrios).toEqual(1)
			expect(seenBrios[1]:IsDead()).toEqual(false)

			removeA()
			list:_testForceFireEvents()

			expect(seenBrios[1]:IsDead()).toEqual(true)

			seenBrios:Destroy()
			maid:Destroy()
		end)
	end)

	describe("isObservableSortedList", function()
		it("should return true for an ObservableSortedList", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			expect(ObservableSortedList.isObservableSortedList(list)).toEqual(true)
			maid:Destroy()
		end)

		it("should return false for other values", function()
			expect(ObservableSortedList.isObservableSortedList({})).toEqual(false)
			expect(ObservableSortedList.isObservableSortedList(nil)).toEqual(false)
			expect(ObservableSortedList.isObservableSortedList("hello")).toEqual(false)
		end)
	end)

	describe("Observe", function()
		it("should fire with the full list on change", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local seen = ObservableSpy.new(list:Observe())

			list:Add("b", 2)
			list:_testForceFireEvents()

			list:Add("a", 1)
			list:_testForceFireEvents()

			seen:Destroy()

			expect(#seen).toEqual(3)
			expect(#seen[1]).toEqual(0)
			expect(seen[2][1]).toEqual("b")
			expect(seen[3][1]).toEqual("a")
			expect(seen[3][2]).toEqual("b")
			maid:Destroy()
		end)
	end)

	describe("IterateRange", function()
		it("should iterate a subset of the list synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b", "c" }))
			list:Add("d", 4)

			-- selene: allow(manual_table_clone)
			local result = {}
			for index, value in list:IterateRange(2, 3) do
				result[index] = value
			end

			expect(result[2]).toEqual("b")
			expect(result[3]).toEqual("c")
			expect(result[1]).toEqual(nil)
			expect(result[4]).toEqual(nil)
			maid:Destroy()
		end)
	end)

	describe("FindFirstKey", function()
		it("should return the node for existing data", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))

			local node = list:FindFirstKey("a")
			expect(node).never.toEqual(nil)

			local missing = list:FindFirstKey("c")
			expect(missing).toEqual(nil)
			maid:Destroy()
		end)
	end)

	describe("GetIndexByKey", function()
		it("should return the index for a node synchronously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b", "c" }))

			local node = list:FindFirstKey("b")
			assert(node ~= nil, "Expected to find node for 'b'")

			expect(list:GetIndexByKey(node)).toEqual(2)
			maid:Destroy()
		end)
	end)

	describe("RemoveByKey", function()
		it("should remove an item by its node key", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b", "c" }))

			local node = list:FindFirstKey("b")
			assert(node ~= nil, "Expected to find node for 'b'")

			list:RemoveByKey(node)

			expect(list:GetList()).toEqual({ "a", "c" })
			maid:Destroy()
		end)
	end)

	describe("ObserveIndexByKey", function()
		it("should track index of a specific node", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b", "c" }))
			list:_testForceFireEvents()

			local node = list:FindFirstKey("c")
			assert(node ~= nil, "Expected to find node for 'c'")

			local seenIndices = ObservableSpy.new(list:ObserveIndexByKey(node))

			expect(#seenIndices).toEqual(1)
			expect(seenIndices[1]).toEqual(3)

			seenIndices:Destroy()
			maid:Destroy()
		end)
	end)

	describe("Destroy", function()
		it("should clean up", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)

			expect(list:Get(1)).toEqual("a")

			maid:Destroy()
		end)

		it("should kill all brios on Destroy", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())

			expect(#seenBrios).toEqual(2)
			expect(seenBrios[1]:IsDead()).toEqual(false)
			expect(seenBrios[2]:IsDead()).toEqual(false)

			maid:Destroy()

			expect(seenBrios[1]:IsDead()).toEqual(true)
			expect(seenBrios[2]:IsDead()).toEqual(true)
			seenBrios:Destroy()
		end)
	end)

	describe("edge cases", function()
		it("should handle duplicate data values as separate entries", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)
			local removeSecondA = list:Add("a", 2)
			list:Add("a", 3)

			expect(list:GetList()).toEqual({ "a", "a", "a" })

			removeSecondA()

			expect(list:GetList()).toEqual({ "a", "a" })
			maid:Destroy()
		end)

		it("should handle double-remove safely", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local remove = list:Add("a", 1)

			remove()
			remove()

			expect(list:Get(1)).toEqual(nil)
			maid:Destroy()
		end)

		it("should return nil for Get on out-of-bounds indices", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a" }))

			expect(list:Get(-2)).toEqual(nil)
			expect(list:Get(100)).toEqual(nil)
			maid:Destroy()
		end)

		it("should support negative indices in Get", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))

			expect(list:Get(-1)).toEqual("b")
			expect(list:Get(-2)).toEqual("a")
			maid:Destroy()
		end)

		it("should error for Get(0)", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)

			expect(function()
				list:Get(0)
			end).toThrow()
			maid:Destroy()
		end)

		it("should return nil for FindFirstKey after removal", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local remove = list:Add("a", 1)

			expect(list:FindFirstKey("a")).never.toEqual(nil)

			remove()

			expect(list:FindFirstKey("a")).toEqual(nil)
			maid:Destroy()
		end)

		it("should return nil for GetIndexByKey after removal", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))

			local node = list:FindFirstKey("b")
			assert(node ~= nil, "Expected to find node for 'b'")

			expect(list:GetIndexByKey(node)).toEqual(2)

			list:RemoveByKey(node)

			expect(list:GetIndexByKey(node)).toEqual(nil)
			maid:Destroy()
		end)

		it("should fire nil for ObserveAtIndex when index goes out of bounds", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			list:Add("b", 2)
			list:_testForceFireEvents()

			local seenItems = ObservableSpy.new(list:ObserveAtIndex(2))

			expect(#seenItems).toEqual(1)
			expect(seenItems[1]).toEqual("b")

			removeA()
			list:_testForceFireEvents()

			seenItems:Destroy()

			expect(#seenItems).toEqual(2)
			expect(seenItems[2]).toBeNil()
			maid:Destroy()
		end)

		it("should batch multiple changes into one deferred event", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValueA = maid:Add(ValueObject.new(1, "number"))
			local sortValueB = maid:Add(ValueObject.new(2, "number"))
			local sortValueC = maid:Add(ValueObject.new(3, "number"))

			list:Add("a", sortValueA:Observe())
			list:Add("b", sortValueB:Observe())
			list:Add("c", sortValueC:Observe())
			list:_testForceFireEvents()

			local emissions = ObservableSpy.new(list:Observe())

			expect(#emissions).toEqual(1)

			sortValueA.Value = 30
			sortValueB.Value = 20
			sortValueC.Value = 10

			list:_testForceFireEvents()

			expect(#emissions).toEqual(2)
			expect(list:GetList()).toEqual({ "c", "b", "a" })

			emissions:Destroy()
			maid:Destroy()
		end)

		it("should complete ObserveIndex when the tracked node is removed", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			list:Add("b", 2)
			list:_testForceFireEvents()

			local indexes = ObservableSpy.new(list:ObserveIndex(1))

			expect(indexes:IsComplete()).toEqual(false)

			removeA()
			list:_testForceFireEvents()

			expect(indexes:IsComplete()).toEqual(true)
			indexes:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveItemsBrio synchronously for existing items on subscribe", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedListTestUtils.fromList({ "a", "b" }))
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())

			expect(#seenBrios).toEqual(2)

			seenBrios:Destroy()
			maid:Destroy()
		end)

		it("should handle operations on empty list", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			expect(list:Get(1)).toEqual(nil)
			expect(list:Contains("a")).toEqual(false)
			expect(list:FindFirstKey("a")).toEqual(nil)
			expect(#list:GetList()).toEqual(0)

			-- selene: allow(manual_table_clone)
			local result = {}
			for index, value in list:IterateRange(1, 10) do
				result[index] = value
			end
			expect(next(result)).toEqual(nil)

			maid:Destroy()
		end)
	end)
end)
