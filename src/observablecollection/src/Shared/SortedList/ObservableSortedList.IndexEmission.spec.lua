--!strict
--[[
	@class ObservableSortedList.IndexEmission.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local ObservableSortedList = require("ObservableSortedList")
local ObservableSpy = require("ObservableSpy")
local ObservableSubscriptionTable = require("ObservableSubscriptionTable")
local ValueObject = require("ValueObject")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ObservableSortedList", function()
	describe("excess event emission", function()
		it("should not fire ObserveAtIndex for distant indices on narrow resort", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortB = maid:Add(ValueObject.new(2, "number"))
			list:Add("a", 1)
			list:Add("b", sortB:Observe())
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires5 = ObservableSpy.new(list:ObserveAtIndex(5))

			expect(#fires1).toEqual(1)
			expect(#fires5).toEqual(1)

			sortB.Value = 4.5
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "c", "d", "b", "e" })
			expect(#fires1).toEqual(1)
			expect(#fires5).toEqual(1)

			fires1:Destroy()
			fires5:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveIndexByKey for nodes outside changed span on resort", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortB = maid:Add(ValueObject.new(2, "number"))
			list:Add("a", 1)
			list:Add("b", sortB:Observe())
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local nodeA = list:FindFirstKey("a")
			local nodeE = list:FindFirstKey("e")
			assert(nodeA and nodeE, "Expected nodes")

			local firesA = ObservableSpy.new(list:ObserveIndexByKey(nodeA))
			local firesE = ObservableSpy.new(list:ObserveIndexByKey(nodeE))

			expect(#firesA).toEqual(1)
			expect(#firesE).toEqual(1)

			sortB.Value = 4.5
			list:_testForceFireEvents()

			expect(#firesA).toEqual(1)
			expect(#firesE).toEqual(1)

			firesA:Destroy()
			firesE:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex for earlier indices when removing from end", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			local removeE = list:Add("e", 5)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))

			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)
			expect(#fires3).toEqual(1)
			expect(#fires4).toEqual(1)

			removeE()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c", "d" })
			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)
			expect(#fires3).toEqual(1)
			expect(#fires4).toEqual(1)

			fires1:Destroy()
			fires2:Destroy()
			fires3:Destroy()
			fires4:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex for existing indices when adding at end", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))

			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)
			expect(#fires3).toEqual(1)

			list:Add("d", 4)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c", "d" })
			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)
			expect(#fires3).toEqual(1)

			fires1:Destroy()
			fires2:Destroy()
			fires3:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex for index before removed middle element", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))

			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)

			removeC()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "d", "e" })
			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)

			fires1:Destroy()
			fires2:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex for indices shifted by middle removal", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))
			expect(#fires4).toEqual(1)
			expect(fires4[1]).toEqual("d")

			removeC()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "d", "e" })
			expect(#fires4).toEqual(2)
			expect(fires4[2]).toEqual("e")

			fires4:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveIndexByKey for nodes shifted by middle removal", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local nodeD = list:FindFirstKey("d")
			local nodeE = list:FindFirstKey("e")
			assert(nodeD and nodeE, "Expected nodes")

			local firesD = ObservableSpy.new(list:ObserveIndexByKey(nodeD))
			local firesE = ObservableSpy.new(list:ObserveIndexByKey(nodeE))

			expect(firesD[1]).toEqual(4)
			expect(firesE[1]).toEqual(5)

			removeC()
			list:_testForceFireEvents()

			expect(#firesD).toEqual(2)
			expect(firesD[2]).toEqual(3)
			expect(#firesE).toEqual(2)
			expect(firesE[2]).toEqual(4)

			firesD:Destroy()
			firesE:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex for distant indices when replacing at same position", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))
			local fires5 = ObservableSpy.new(list:ObserveAtIndex(5))

			expect(#fires3).toEqual(1)
			expect(#fires4).toEqual(1)
			expect(#fires5).toEqual(1)

			removeB()
			list:Add("f", 2)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "f", "c", "d", "e" })

			expect(#fires3).toEqual(1)
			expect(#fires4).toEqual(1)
			expect(#fires5).toEqual(1)

			fires3:Destroy()
			fires4:Destroy()
			fires5:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveIndexByKey for unaffected nodes when replacing at same position", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local nodeC = list:FindFirstKey("c")
			local nodeD = list:FindFirstKey("d")
			local nodeE = list:FindFirstKey("e")
			assert(nodeC and nodeD and nodeE, "Expected nodes")

			local firesC = ObservableSpy.new(list:ObserveIndexByKey(nodeC))
			local firesD = ObservableSpy.new(list:ObserveIndexByKey(nodeD))
			local firesE = ObservableSpy.new(list:ObserveIndexByKey(nodeE))

			expect(#firesC).toEqual(1)
			expect(#firesD).toEqual(1)
			expect(#firesE).toEqual(1)

			removeB()
			list:Add("f", 2)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "f", "c", "d", "e" })
			expect(#firesC).toEqual(1)
			expect(#firesD).toEqual(1)
			expect(#firesE).toEqual(1)

			firesC:Destroy()
			firesD:Destroy()
			firesE:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex for shifted indices when removing and adding at different positions", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			expect(#fires3).toEqual(1)
			expect(fires3[1]).toEqual("c")

			removeB()
			list:Add("f", 4.5)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "c", "d", "f", "e" })

			expect(#fires3).toEqual(2)
			expect(fires3[2]).toEqual("d")

			fires3:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveIndexByKey for shifted nodes when removing and adding at different positions", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local nodeC = list:FindFirstKey("c")
			local nodeD = list:FindFirstKey("d")
			assert(nodeC and nodeD, "Expected nodes")

			local firesC = ObservableSpy.new(list:ObserveIndexByKey(nodeC))
			local firesD = ObservableSpy.new(list:ObserveIndexByKey(nodeD))

			expect(firesC[1]).toEqual(3)
			expect(firesD[1]).toEqual(4)

			removeB()
			list:Add("f", 4.5)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "c", "d", "f", "e" })

			expect(#firesC).toEqual(2)
			expect(firesC[2]).toEqual(2)
			expect(#firesD).toEqual(2)
			expect(firesD[2]).toEqual(3)

			firesC:Destroy()
			firesD:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex correctly when removing two and adding two at different positions", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			local removeD = list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			expect(fires3[1]).toEqual("c")

			removeB()
			removeD()
			list:Add("f", 1.5)
			list:Add("g", 4.5)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "f", "c", "g", "e" })

			expect(#fires3).toEqual(1)

			fires3:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex for ALL shifted indices when removing from beginning", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))

			expect(fires1[1]).toEqual("a")
			expect(fires2[1]).toEqual("b")
			expect(fires3[1]).toEqual("c")

			removeA()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "b", "c", "d" })
			expect(#fires1).toEqual(2)
			expect(fires1[2]).toEqual("b")
			expect(#fires2).toEqual(2)
			expect(fires2[2]).toEqual("c")
			expect(#fires3).toEqual(2)
			expect(fires3[2]).toEqual("d")

			fires1:Destroy()
			fires2:Destroy()
			fires3:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex when two adjacent items are removed", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))

			expect(fires2[1]).toEqual("b")
			expect(fires3[1]).toEqual("c")
			expect(fires4[1]).toEqual("d")

			removeB()
			removeC()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "d", "e" })
			expect(#fires2).toEqual(2)
			expect(fires2[2]).toEqual("d")
			expect(#fires3).toEqual(2)
			expect(fires3[2]).toEqual("e")
			expect(#fires4).toEqual(2)
			expect(fires4[2]).toBeNil()

			fires2:Destroy()
			fires3:Destroy()
			fires4:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex when adding at beginning shifts everything", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))

			expect(fires1[1]).toEqual("b")
			expect(fires2[1]).toEqual("c")
			expect(fires3[1]).toEqual("d")

			list:Add("a", 1)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c", "d" })
			expect(#fires1).toEqual(2)
			expect(fires1[2]).toEqual("a")
			expect(#fires2).toEqual(2)
			expect(fires2[2]).toEqual("b")
			expect(#fires3).toEqual(2)
			expect(fires3[2]).toEqual("c")

			fires1:Destroy()
			fires2:Destroy()
			fires3:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveIndexByKey for all nodes when resort crosses entire list", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortA = maid:Add(ValueObject.new(1, "number"))
			list:Add("a", sortA:Observe())
			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:_testForceFireEvents()

			local nodeB = list:FindFirstKey("b")
			local nodeC = list:FindFirstKey("c")
			local nodeD = list:FindFirstKey("d")
			assert(nodeB and nodeC and nodeD, "Expected nodes")

			local firesB = ObservableSpy.new(list:ObserveIndexByKey(nodeB))
			local firesC = ObservableSpy.new(list:ObserveIndexByKey(nodeC))
			local firesD = ObservableSpy.new(list:ObserveIndexByKey(nodeD))

			expect(firesB[1]).toEqual(2)
			expect(firesC[1]).toEqual(3)
			expect(firesD[1]).toEqual(4)

			sortA.Value = 10
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "b", "c", "d", "a" })
			expect(#firesB).toEqual(2)
			expect(firesB[2]).toEqual(1)
			expect(#firesC).toEqual(2)
			expect(firesC[2]).toEqual(2)
			expect(#firesD).toEqual(2)
			expect(firesD[2]).toEqual(3)

			firesB:Destroy()
			firesC:Destroy()
			firesD:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex when remove+add cancel out at the same index", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			local removeB = list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))

			expect(fires1[1]).toEqual("a")
			expect(fires3[1]).toEqual("c")
			expect(fires4[1]).toEqual("d")

			removeB()
			list:Add("f", 2)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "f", "c", "d" })
			expect(#fires1).toEqual(1)
			expect(#fires3).toEqual(1)
			expect(#fires4).toEqual(1)

			fires1:Destroy()
			fires3:Destroy()
			fires4:Destroy()
			maid:Destroy()
		end)

		it("should not fire ObserveAtIndex for index 1 when only last two items swap", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortD = maid:Add(ValueObject.new(4, "number"))
			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", sortD:Observe())
			list:Add("e", 5)
			list:_testForceFireEvents()

			local fires1 = ObservableSpy.new(list:ObserveAtIndex(1))
			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))

			expect(fires1[1]).toEqual("a")
			expect(fires2[1]).toEqual("b")
			expect(fires3[1]).toEqual("c")

			sortD.Value = 6
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c", "e", "d" })
			expect(#fires1).toEqual(1)
			expect(#fires2).toEqual(1)
			expect(#fires3).toEqual(1)

			fires1:Destroy()
			fires2:Destroy()
			fires3:Destroy()
			maid:Destroy()
		end)

		it(
			"should not fire ObserveIndexByKey for nodes outside range when two adjacent items are removed and two added nearby",
			function()
				local maid = Maid.new()
				local list = maid:Add(ObservableSortedList.new())

				list:Add("a", 1)
				local removeB = list:Add("b", 2)
				local removeC = list:Add("c", 3)
				list:Add("d", 4)
				list:Add("e", 5)
				list:_testForceFireEvents()

				local nodeA = list:FindFirstKey("a")
				local nodeE = list:FindFirstKey("e")
				assert(nodeA and nodeE, "Expected nodes")

				local firesA = ObservableSpy.new(list:ObserveIndexByKey(nodeA))
				local firesE = ObservableSpy.new(list:ObserveIndexByKey(nodeE))

				expect(firesA[1]).toEqual(1)
				expect(firesE[1]).toEqual(5)

				removeB()
				removeC()
				list:Add("f", 2)
				list:Add("g", 3)
				list:_testForceFireEvents()

				expect(list:GetList()).toEqual({ "a", "f", "g", "d", "e" })
				expect(#firesA).toEqual(1)
				expect(#firesE).toEqual(1)

				firesA:Destroy()
				firesE:Destroy()
				maid:Destroy()
			end
		)

		it(
			"should not fire ObserveAtIndex when item at observed index is unchanged despite surrounding mutations",
			function()
				local maid = Maid.new()
				local list = maid:Add(ObservableSortedList.new())

				local removeA = list:Add("a", 1)
				list:Add("b", 2)
				list:Add("c", 3)
				list:Add("d", 4)
				local removeE = list:Add("e", 5)
				list:_testForceFireEvents()

				local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
				local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
				local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))

				expect(fires2[1]).toEqual("b")
				expect(fires3[1]).toEqual("c")
				expect(fires4[1]).toEqual("d")

				removeA()
				removeE()
				list:Add("f", 0.5)
				list:Add("g", 5.5)
				list:_testForceFireEvents()

				expect(list:GetList()).toEqual({ "f", "b", "c", "d", "g" })
				expect(#fires2).toEqual(1)
				expect(#fires3).toEqual(1)
				expect(#fires4).toEqual(1)

				fires2:Destroy()
				fires3:Destroy()
				fires4:Destroy()
				maid:Destroy()
			end
		)

		it("should not fire ObserveAtIndex when two swaps on opposite ends leave middle unchanged", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local sortA = maid:Add(ValueObject.new(1, "number"))
			local sortE = maid:Add(ValueObject.new(5, "number"))
			list:Add("a", sortA:Observe())
			list:Add("b", 2)
			list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", sortE:Observe())
			list:_testForceFireEvents()

			local fires2 = ObservableSpy.new(list:ObserveAtIndex(2))
			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))

			expect(fires2[1]).toEqual("b")
			expect(fires3[1]).toEqual("c")
			expect(fires4[1]).toEqual("d")

			sortA.Value = 2.5
			sortE.Value = 3.5
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "b", "a", "c", "e", "d" })
			expect(#fires3).toEqual(1)

			fires2:Destroy()
			fires3:Destroy()
			fires4:Destroy()
			maid:Destroy()
		end)

		it(
			"should not fire ObserveIndexByKey for a node that remains at the same index after balanced add+remove on each side",
			function()
				local maid = Maid.new()
				local list = maid:Add(ObservableSortedList.new())

				local removeA = list:Add("a", 1)
				list:Add("b", 2)
				list:Add("c", 3)
				list:Add("d", 4)
				local removeE = list:Add("e", 5)
				list:_testForceFireEvents()

				local nodeC = list:FindFirstKey("c")
				assert(nodeC, "Expected node for c")

				local firesC = ObservableSpy.new(list:ObserveIndexByKey(nodeC))
				expect(firesC[1]).toEqual(3)

				removeA()
				removeE()
				list:Add("f", 0.5)
				list:Add("g", 5.5)
				list:_testForceFireEvents()

				expect(list:GetList()).toEqual({ "f", "b", "c", "d", "g" })
				expect(#firesC).toEqual(1)

				firesC:Destroy()
				maid:Destroy()
			end
		)
	end)

	describe("coordinate system correctness", function()
		it("should fire ObserveAtIndex for tail index when two removes collapse recorded indices", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			local removeD = list:Add("d", 4)
			local removeE = list:Add("e", 5)
			list:_testForceFireEvents()

			local fires5 = ObservableSpy.new(list:ObserveAtIndex(5))
			expect(fires5[1]).toEqual("e")

			removeD()
			removeE()
			list:Add("f", 1.5)
			list:Add("g", 2.5)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "f", "b", "g", "c" })

			expect(#fires5).toEqual(2)
			expect(fires5[2]).toEqual("c")

			fires5:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveIndexByKey for node shifted beyond recorded span", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			local removeD = list:Add("d", 4)
			local removeE = list:Add("e", 5)
			list:Add("f", 6)
			list:_testForceFireEvents()

			local nodeF = list:FindFirstKey("f")
			assert(nodeF, "Expected node for f")

			local firesF = ObservableSpy.new(list:ObserveIndexByKey(nodeF))
			expect(firesF[1]).toEqual(6)

			removeD()
			removeE()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "c", "f" })

			expect(#firesF).toEqual(2)
			expect(firesF[2]).toEqual(4)

			firesF:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex for all affected indices when three consecutive items are removed", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			local removeC = list:Add("c", 3)
			local removeD = list:Add("d", 4)
			local removeE = list:Add("e", 5)
			list:Add("f", 6)
			list:Add("g", 7)
			list:_testForceFireEvents()

			local fires4 = ObservableSpy.new(list:ObserveAtIndex(4))
			local fires5 = ObservableSpy.new(list:ObserveAtIndex(5))

			expect(fires4[1]).toEqual("d")
			expect(fires5[1]).toEqual("e")

			removeC()
			removeD()
			removeE()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "a", "b", "f", "g" })

			expect(#fires4).toEqual(2)
			expect(fires4[2]).toEqual("g")

			expect(#fires5).toEqual(2)
			expect(fires5[2]).toBeNil()

			fires4:Destroy()
			fires5:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveAtIndex when adding at beginning shifts tail beyond recorded add index", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			list:Add("a", 1)
			list:Add("b", 2)
			list:Add("c", 3)
			list:_testForceFireEvents()

			local fires3 = ObservableSpy.new(list:ObserveAtIndex(3))
			expect(fires3[1]).toEqual("c")

			list:Add("x", 0.1)
			list:Add("y", 0.2)
			list:Add("z", 0.3)
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "x", "y", "z", "a", "b", "c" })

			expect(#fires3).toEqual(2)
			expect(fires3[2]).toEqual("z")

			fires3:Destroy()
			maid:Destroy()
		end)

		it("should fire ObserveIndexByKey when multiple removes from same position shift a distant node", function()
			local maid = Maid.new()
			local list = maid:Add(ObservableSortedList.new())

			local removeA = list:Add("a", 1)
			local removeB = list:Add("b", 2)
			local removeC = list:Add("c", 3)
			list:Add("d", 4)
			list:Add("e", 5)
			list:_testForceFireEvents()

			local nodeE = list:FindFirstKey("e")
			assert(nodeE, "Expected node for e")

			local firesE = ObservableSpy.new(list:ObserveIndexByKey(nodeE))
			expect(firesE[1]).toEqual(5)

			removeA()
			removeB()
			removeC()
			list:_testForceFireEvents()

			expect(list:GetList()).toEqual({ "d", "e" })

			expect(#firesE).toEqual(2)
			expect(firesE[2]).toEqual(2)

			firesE:Destroy()
			maid:Destroy()
		end)
	end)
end)

describe("ObservableSortedList emission cost (mirrors ObservableList)", function()
	local function countFires(callback: () -> ()): number
		local originalFire = ObservableSubscriptionTable.Fire
		local count = 0
		ObservableSubscriptionTable.Fire = function(...)
			count += 1
			return originalFire(...)
		end

		local ok, err = pcall(callback :: () -> any)
		ObservableSubscriptionTable.Fire = originalFire

		if not ok then
			error(err)
		end

		return count
	end

	local ITEMS = 100

	it("fires a bounded number of observers per Add with a last-item observer", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local sub = list:ObserveAtIndex(-1):Subscribe()

		local fires = countFires(function()
			for i = 1, ITEMS do
				list:Add(i, i)
				list:_testForceFireEvents()
			end
		end)

		expect(fires).toBeLessThanOrEqual(4 * ITEMS)

		sub:Destroy()
		maid:Destroy()
	end)

	it("fires a bounded number of observers per pop from the back with a last-item observer", function()
		local maid = Maid.new()
		local list = maid:Add(ObservableSortedList.new())
		local removers = {}
		for i = 1, ITEMS do
			removers[i] = list:Add(i, i)
		end
		list:_testForceFireEvents()
		local sub = list:ObserveAtIndex(-1):Subscribe()

		local fires = countFires(function()
			for i = ITEMS, 1, -1 do
				removers[i]()
				list:_testForceFireEvents()
			end
		end)

		expect(fires).toBeLessThanOrEqual(4 * ITEMS)

		sub:Destroy()
		maid:Destroy()
	end)
end)
