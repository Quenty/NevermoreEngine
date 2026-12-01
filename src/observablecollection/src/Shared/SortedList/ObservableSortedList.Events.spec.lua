--!strict
--[[
	@class ObservableSortedList.Events.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ObservableSortedList = require("ObservableSortedList")
local ObservableSpy = require("ObservableSpy")
local SignalTestUtils = require("SignalTestUtils")
local ValueObject = require("ValueObject")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ObservableSortedList", function()
	describe("add and remove timing", function()
		it("should not fire events when item is added and removed in same frame", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:Add("a", 1)
			list:_testForceFireEvents()

			local addCount = SignalTestUtils.countFires(maid, list.ItemAdded)
			local removeCount = SignalTestUtils.countFires(maid, list.ItemRemoved)

			local remove = list:Add("b", 2)
			remove()

			list:_testForceFireEvents()

			expect(addCount()).toEqual(0)
			expect(removeCount()).toEqual(0)
			expect(list:GetList()).toEqual({ "a" })

			maid:Destroy()
		end)

		it("should kill the brio of an item added and removed in the same frame", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local remove = list:Add("a", 1)

			local brios = maid:Add(ObservableSpy.new(list:ObserveItemsBrio()))

			expect(#brios).toEqual(1)
			expect(brios[1]:IsDead()).toEqual(false)

			remove()

			expect(brios[1]:IsDead()).toEqual(true)
			expect(list:GetList()).toEqual({})

			list:_testForceFireEvents()

			expect(brios[1]:IsDead()).toEqual(true)

			maid:Destroy()
		end)

		it("should kill the brio of an item removed after its add has fired", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local remove = list:Add("a", 1)
			list:_testForceFireEvents()

			local brios = maid:Add(ObservableSpy.new(list:ObserveItemsBrio()))

			expect(#brios).toEqual(1)

			remove()

			expect(brios[1]:IsDead()).toEqual(true)

			maid:Destroy()
		end)

		it("should not announce an item added and removed before anyone subscribed", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local remove = list:Add("a", 1)
			remove()

			local brios = maid:Add(ObservableSpy.new(list:ObserveItemsBrio()))

			list:_testForceFireEvents()

			expect(#brios).toEqual(0)

			maid:Destroy()
		end)

		it("should announce an item once when subscribing before its add fires", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)

			local brios = maid:Add(ObservableSpy.new(list:ObserveItemsBrio()))

			expect(#brios).toEqual(1)

			list:_testForceFireEvents()

			expect(#brios).toEqual(1)
			expect(brios[1]:IsDead()).toEqual(false)

			maid:Destroy()
		end)

		it("should keep announcing items added after the subscription", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local brios = maid:Add(ObservableSpy.new(list:ObserveItemsBrio()))

			list:Add("a", 1)
			list:_testForceFireEvents()

			expect(#brios).toEqual(1)
			expect((brios[1]:GetValue())).toEqual("a")

			maid:Destroy()
		end)

		it("should handle removing during a sort value change", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2, "number"))
			local remove = list:Add("b", sortValue:Observe())
			list:Add("a", 1)
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			remove()

			expect(list:GetList()).toEqual({ "a", "c" })

			sortValue.Value = 10
			expect(list:GetList()).toEqual({ "a", "c" })

			maid:Destroy()
		end)

		it("should handle adding items between deferred event fires", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local counts = ObservableSpy.new(list:ObserveCount())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)

			list:_testForceFireEvents()

			expect(counts[1]).toEqual(0)
			expect(counts[2]).toEqual(3)
			expect(#counts).toEqual(2)

			counts:Destroy()
			maid:Destroy()
		end)

		it("should handle interleaved adds and removes before events fire", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:_testForceFireEvents()

			local counts = ObservableSpy.new(list:ObserveCount())
			expect(counts[1]).toEqual(0)

			local removeA = list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			removeA() -- remove A before events fire
			list:Add("d", 4)

			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "b", "c", "d" })
			expect(counts[2]).toEqual(3)

			counts:Destroy()
			maid:Destroy()
		end)

		it("should handle removal via cleanup while sort value emits nil simultaneously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2))
			local remove = list:Add("b", sortValue:Observe())
			list:Add("a", 1)

			expect(list:GetList()).toEqual({ "a", "b" })

			sortValue.Value = nil :: any
			remove()

			expect(list:GetList()).toEqual({ "a" })
			expect(list:Contains("b")).toEqual(false)

			list:_testForceFireEvents()
			expect(list:GetList()).toEqual({ "a" })

			maid:Destroy()
		end)
	end)

	describe("signal firing", function()
		it("should fire signals in correct order: count, add, remove, order", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:_testForceFireEvents()

			local events: { string } = {}

			maid:Add(list.ItemAdded:Connect(function()
				table.insert(events, "add")
			end))
			maid:Add(list.ItemRemoved:Connect(function()
				table.insert(events, "remove")
			end))
			maid:Add(list.OrderChanged:Connect(function()
				table.insert(events, "order")
			end))

			list:Add("a", 1)
			list:_testForceFireEvents()

			expect(events).toEqual({ "add", "order" })

			maid:Destroy()
		end)

		it("should fire correct count of ItemAdded events on batch add", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:_testForceFireEvents()

			local addedItems = SignalTestUtils.collectFireList(maid, list.ItemAdded)

			list:Add("c", 3)
			list:Add("a", 1)
			list:Add("b", 2)
			list:_testForceFireEvents()

			expect(#addedItems).toEqual(3)
			maid:Destroy()
		end)

		it("should not fire ObserveIndex when sort value changes but position is unchanged", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortB = maid:Add(ValueObject.new(5, "number"))
			list:Add("a", 1)
			list:Add("b", sortB:Observe())
			list:Add("c", 10)
			list:_testForceFireEvents()

			local indexChanges = ObservableSpy.new(list:ObserveIndex(2))
			expect(#indexChanges).toEqual(1)

			sortB.Value = 8
			list:_testForceFireEvents()

			expect(#indexChanges).toEqual(1)
			expect(list:Get(2)).toEqual("b")

			indexChanges:Destroy()
			maid:Destroy()
		end)

		it("should update ObserveAtIndex when resort moves items", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortA = maid:Add(ValueObject.new(1, "number"))
			list:Add("a", sortA:Observe())
			list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local seenAtIndex1 = ObservableSpy.new(list:ObserveAtIndex(1))
			expect(seenAtIndex1[1]).toEqual("a")

			sortA.Value = 10
			list:_testForceFireEvents()

			expect(seenAtIndex1[2]).toEqual("b")

			seenAtIndex1:Destroy()
			maid:Destroy()
		end)

		it("should fire new brio when item is removed via nil and re-added via value", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())

			expect(#seenBrios).toEqual(2)

			sortValue.Value = nil :: any
			list:_testForceFireEvents()

			expect(seenBrios[2]:IsDead()).toEqual(true)

			sortValue.Value = 2
			list:_testForceFireEvents()

			expect(#seenBrios).toEqual(3)
			expect(seenBrios[3]:IsDead()).toEqual(false)

			seenBrios:Destroy()
			maid:Destroy()
		end)

		it("should survive listener destroying the list during event processing", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())
			list:_testForceFireEvents()

			maid:Add(list.ItemAdded:Connect(function()
				maid:Destroy()
			end))

			list:Add("a", 1)
			list:_testForceFireEvents()

			maid:Destroy()
		end)
	end)
end)
