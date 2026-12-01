--!strict
--[[
	@class ObservableSortedList.NegativeIndex.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ObservableSortedList = require("ObservableSortedList")
local ObservableSpy = require("ObservableSpy")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ObservableSortedList negative index observation (mirrors ObservableList)", function()
	it("moves the last item back when a later item is added", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		list:Add("a", 1)
		list:_testForceFireEvents()

		local seenLast = ObservableSpy.new(list:ObserveAtIndex(-1))
		local seenSecondLast = ObservableSpy.new(list:ObserveAtIndex(-2))

		list:Add("b", 2)
		list:_testForceFireEvents()

		expect(#seenLast).toEqual(2)
		expect(seenLast.Values).toEqual({ "a", "b" })
		expect(#seenSecondLast).toEqual(2)
		expect(seenSecondLast[1]).toBeNil()
		expect(seenSecondLast[2]).toEqual("a")

		seenLast:Destroy()
		seenSecondLast:Destroy()
		maid:Destroy()
	end)

	it("reveals the previous item when the last item is removed", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		list:Add("a", 1)
		local removeB = list:Add("b", 2)
		list:_testForceFireEvents()

		local seen = ObservableSpy.new(list:ObserveAtIndex(-1))

		removeB()
		list:_testForceFireEvents()

		expect(#seen).toEqual(2)
		expect(seen.Values).toEqual({ "b", "a" })

		seen:Destroy()
		maid:Destroy()
	end)

	it("emits nil for the most negative index once it falls off the end", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local removeA = list:Add("a", 1)
		list:Add("b", 2)
		list:_testForceFireEvents()

		local seen = ObservableSpy.new(list:ObserveAtIndex(-2))

		removeA()
		list:_testForceFireEvents()

		expect(#seen).toEqual(2)
		expect(seen[1]).toEqual("a")
		expect(seen[2]).toBeNil()

		seen:Destroy()
		maid:Destroy()
	end)

	it("leaves the last item alone when an earlier item is removed", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local removeA = list:Add("a", 1)
		list:Add("b", 2)
		list:_testForceFireEvents()

		local seen = ObservableSpy.new(list:ObserveAtIndex(-1))

		removeA()
		list:_testForceFireEvents()

		expect(#seen).toEqual(1)
		expect(seen.Values).toEqual({ "b" })

		seen:Destroy()
		maid:Destroy()
	end)

	it("emits nil for the vacated positive index when the last item is removed", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		list:Add("a", 1)
		local removeB = list:Add("b", 2)
		list:_testForceFireEvents()

		local seenFirst = ObservableSpy.new(list:ObserveAtIndex(1))
		local seenSecond = ObservableSpy.new(list:ObserveAtIndex(2))

		removeB()
		list:_testForceFireEvents()

		expect(#seenFirst).toEqual(1)
		expect(seenFirst.Values).toEqual({ "a" })
		expect(#seenSecond).toEqual(2)
		expect(seenSecond[1]).toEqual("b")
		expect(seenSecond[2]).toBeNil()

		seenFirst:Destroy()
		seenSecond:Destroy()
		maid:Destroy()
	end)

	it("shifts earlier items when an item is inserted in the middle", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		list:Add("a", 1)
		list:Add("b", 2)
		list:Add("c", 3)
		list:_testForceFireEvents()

		local seen4 = ObservableSpy.new(list:ObserveAtIndex(-4))
		local seen3 = ObservableSpy.new(list:ObserveAtIndex(-3))
		local seen2 = ObservableSpy.new(list:ObserveAtIndex(-2))
		local seen1 = ObservableSpy.new(list:ObserveAtIndex(-1))

		list:Add("x", 1.5)
		list:_testForceFireEvents()

		expect(list:GetList()).toEqual({ "a", "x", "b", "c" })
		expect(#seen4).toEqual(2)
		expect(seen4[1]).toBeNil()
		expect(seen4[2]).toEqual("a")
		expect(#seen3).toEqual(2)
		expect(seen3.Values).toEqual({ "a", "x" })
		expect(#seen2).toEqual(1)
		expect(seen2.Values).toEqual({ "b" })
		expect(#seen1).toEqual(1)
		expect(seen1.Values).toEqual({ "c" })

		seen4:Destroy()
		seen3:Destroy()
		seen2:Destroy()
		seen1:Destroy()
		maid:Destroy()
	end)

	it("shifts earlier items when a middle item is removed", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		list:Add("a", 1)
		local removeB = list:Add("b", 2)
		list:Add("c", 3)
		list:_testForceFireEvents()

		local seen3 = ObservableSpy.new(list:ObserveAtIndex(-3))
		local seen2 = ObservableSpy.new(list:ObserveAtIndex(-2))
		local seen1 = ObservableSpy.new(list:ObserveAtIndex(-1))

		removeB()
		list:_testForceFireEvents()

		expect(list:GetList()).toEqual({ "a", "c" })
		expect(#seen3).toEqual(2)
		expect(seen3[1]).toEqual("a")
		expect(seen3[2]).toBeNil()
		expect(#seen2).toEqual(2)
		expect(seen2.Values).toEqual({ "b", "a" })
		expect(#seen1).toEqual(1)
		expect(seen1.Values).toEqual({ "c" })

		seen3:Destroy()
		seen2:Destroy()
		seen1:Destroy()
		maid:Destroy()
	end)

	it("emits only the shifted value for a positive slot when an earlier item is removed", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local removeA = list:Add("a", 1)
		list:Add("b", 2)
		list:Add("c", 3)
		list:_testForceFireEvents()

		local seen = ObservableSpy.new(list:ObserveAtIndex(2))

		removeA()
		list:_testForceFireEvents()

		expect(#seen).toEqual(2)
		expect(seen.Values).toEqual({ "b", "c" })

		seen:Destroy()
		maid:Destroy()
	end)

	it("survives Destroy from an ItemRemoved handler", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local removeA = list:Add("a", 1)
		list:_testForceFireEvents()

		maid:Add(list.ItemRemoved:Connect(function()
			maid:Destroy()
		end))

		expect(function()
			removeA()
			list:_testForceFireEvents()
		end).never.toThrow()

		maid:Destroy()
	end)
end)
