--!strict
--[[
	@class ObservableSortedList.SortValue.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ObservableSortedList = require("ObservableSortedList")
local ObservableSpy = require("ObservableSpy")
local Rx = require("Rx")
local ValueObject = require("ValueObject")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ObservableSortedList", function()
	describe("resorting", function()
		it("should not fire events when sort value changes to same value", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2, "number"))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:Add("c", 3)
			list:_testForceFireEvents()

			local emissions = ObservableSpy.new(list:Observe())

			expect(#emissions).toEqual(1)

			sortValue.Value = 2
			list:_testForceFireEvents()

			expect(#emissions).toEqual(1)
			expect(list:GetList()).toEqual({ "a", "b", "c" })

			emissions:Destroy()
			maid:Destroy()
		end)

		it("should handle sort value changing multiple times in one frame", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(1, "number"))
			list:Add("a", sortValue:Observe())
			list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortValue.Value = 10 -- a goes to end
			sortValue.Value = 0 -- a goes back to start
			sortValue.Value = 5 -- a ends up in the middle

			expect(list:GetList()).toEqual({ "b", "c", "a" })

			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "b", "c", "a" })

			maid:Destroy()
		end)

		it("should handle sort value oscillating back to original value in one frame", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(1, "number"))
			list:Add("a", sortValue:Observe())
			list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local emissions = ObservableSpy.new(list:Observe())
			expect(#emissions).toEqual(1)

			sortValue.Value = 10
			sortValue.Value = 1

			expect(list:GetList()).toEqual({ "a", "b", "c" })
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			emissions:Destroy()
			maid:Destroy()
		end)

		it("should maintain correct order when multiple items resort simultaneously", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortA = maid:Add(ValueObject.new(1, "number"))
			local sortB = maid:Add(ValueObject.new(2, "number"))
			local sortC = maid:Add(ValueObject.new(3, "number"))
			local sortD = maid:Add(ValueObject.new(4, "number"))

			list:Add("a", sortA:Observe())
			list:Add("b", sortB:Observe())
			list:Add("c", sortC:Observe())
			list:Add("d", sortD:Observe())

			expect(list:GetList()).toEqual({ "a", "b", "c", "d" })

			sortA.Value = 4
			sortB.Value = 3
			sortC.Value = 2
			sortD.Value = 1

			expect(list:GetList()).toEqual({ "d", "c", "b", "a" })
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "d", "c", "b", "a" })

			maid:Destroy()
		end)

		it("should preserve insertion order when items resort to equal values", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortA = maid:Add(ValueObject.new(1, "number"))
			local sortB = maid:Add(ValueObject.new(2, "number"))
			local sortC = maid:Add(ValueObject.new(3, "number"))

			list:Add("a", sortA:Observe())
			list:Add("b", sortB:Observe())
			list:Add("c", sortC:Observe())

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortA.Value = 5
			sortB.Value = 5
			sortC.Value = 5

			local result = list:GetList()
			expect(#result).toEqual(3)
			expect(list:Contains("a")).toEqual(true)
			expect(list:Contains("b")).toEqual(true)
			expect(list:Contains("c")).toEqual(true)

			maid:Destroy()
		end)

		it("should not move a node when value changes but position stays valid", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortB = maid:Add(ValueObject.new(5, "number"))
			list:Add("a", 1)
			list:Add("b", sortB:Observe())
			list:Add("c", 10)
			list:_testForceFireEvents()

			local seenIndices = ObservableSpy.new(list:ObserveIndex(2))
			expect(seenIndices[1]).toEqual(2)

			sortB.Value = 7
			list:_testForceFireEvents()

			expect(#seenIndices).toEqual(1)
			expect(list:GetList()).toEqual({ "a", "b", "c" })

			seenIndices:Destroy()
			maid:Destroy()
		end)
	end)

	describe("sort value observable edge cases", function()
		it("should not insert node when observable emits nil", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(nil :: number?))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "a", "c" })
			expect(list:Contains("b")).toEqual(false)

			sortValue.Value = 2
			expect(list:GetList()).toEqual({ "a", "b", "c" })
			expect(list:Contains("b")).toEqual(true)

			maid:Destroy()
		end)

		it("should remove node when observable emits nil after having a value", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortValue.Value = nil :: any
			expect(list:GetList()).toEqual({ "a", "c" })
			expect(list:Contains("b")).toEqual(false)

			sortValue.Value = 2
			expect(list:GetList()).toEqual({ "a", "b", "c" })

			maid:Destroy()
		end)

		it("should fire ItemRemoved when sort value becomes nil", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:_testForceFireEvents()

			local seenBrios = ObservableSpy.new(list:ObserveItemsBrio())
			expect(#seenBrios).toEqual(2)
			expect(seenBrios[1]:IsDead()).toEqual(false)
			expect(seenBrios[2]:IsDead()).toEqual(false)

			sortValue.Value = nil :: any
			list:_testForceFireEvents()

			expect(seenBrios[2]:IsDead()).toEqual(true)
			expect(seenBrios[1]:IsDead()).toEqual(false)

			seenBrios:Destroy()
			maid:Destroy()
		end)

		it("should handle observable that never emits", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", Rx.EMPTY :: any)
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "a", "c" })
			expect(list:Contains("b")).toEqual(false)

			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "c" })

			maid:Destroy()
		end)

		it("should handle nil-value-nil-value cycle", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(nil :: number?))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:Add("c", 3)

			expect(list:GetList()).toEqual({ "a", "c" })

			sortValue.Value = 2
			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortValue.Value = nil :: any
			expect(list:GetList()).toEqual({ "a", "c" })

			sortValue.Value = 4
			expect(list:GetList()).toEqual({ "a", "c", "b" })

			maid:Destroy()
		end)

		it("should handle sort value going nil and back in one frame", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortValue = maid:Add(ValueObject.new(2))
			list:Add("a", 1)
			list:Add("b", sortValue:Observe())
			list:Add("c", 3)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			sortValue.Value = nil :: any
			sortValue.Value = 2

			expect(list:GetList()).toEqual({ "a", "b", "c" })

			list:_testForceFireEvents()
			expect(list:GetList()).toEqual({ "a", "b", "c" })

			maid:Destroy()
		end)
	end)

	describe("order preservation", function()
		it("should maintain insertion order for many items with equal sort values", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local items = { "a", "b", "c", "d", "e", "f", "g", "h" }
			for _, item in items do
				list:Add(item, 0)
			end

			expect(list:GetList()).toEqual(items)
			maid:Destroy()
		end)

		it("should maintain relative order of unaffected items during resort", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortC = maid:Add(ValueObject.new(3, "number"))
			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", sortC:Observe())
			list:Add("d", 4)
			list:Add("e", 5)

			expect(list:GetList()).toEqual({ "a", "b", "c", "d", "e" })

			sortC.Value = 10

			expect(list:GetList()).toEqual({ "a", "b", "d", "e", "c" })

			sortC:Destroy()
			maid:Destroy()
		end)

		it("should preserve order with interleaved static and dynamic sort values", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortB = maid:Add(ValueObject.new(2, "number"))
			local sortD = maid:Add(ValueObject.new(4, "number"))

			list:Add("a", 1)
			list:Add("b", sortB:Observe())
			list:Add("c", 3)
			list:Add("d", sortD:Observe())
			list:Add("e", 5)

			expect(list:GetList()).toEqual({ "a", "b", "c", "d", "e" })

			sortB.Value = 4
			sortD.Value = 2

			list:_testForceFireEvents()

			expect(list:Get(2)).toEqual("d")
			expect(list:Get(4)).toEqual("b")
			expect(list:GetList()).toEqual({ "a", "d", "c", "b", "e" })

			maid:Destroy()
		end)

		it("should handle removing first, middle, and last items", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			local removeE = list:Add("e", 5)

			removeE()
			expect(list:GetList()).toEqual({ "a", "b", "c", "d" })

			removeA()
			expect(list:GetList()).toEqual({ "b", "c", "d" })

			removeC()
			expect(list:GetList()).toEqual({ "b", "d" })

			maid:Destroy()
		end)
	end)
end)
