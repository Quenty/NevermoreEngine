--!strict
--[=[
	Shared helpers for the [ObservableSortedList] specs.

	@class ObservableSortedListTestUtils
]=]

local require = require(script.Parent.loader).load(script)

local ObservableSortedList = require("ObservableSortedList")

local ObservableSortedListTestUtils = {}

--[=[
	Builds a list holding each value, sorted by its position in `list`.

	@param list { T }
	@return ObservableSortedList<T>
]=]
function ObservableSortedListTestUtils.fromList<T>(list: { T }): ObservableSortedList.ObservableSortedList<T>
	local sortedList = ObservableSortedList.new()

	for index, value in list do
		sortedList:Add(value, index)
	end

	return sortedList
end

return ObservableSortedListTestUtils
