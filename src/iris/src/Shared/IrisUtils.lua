--!strict
--[=[
	@class IrisUtils
]=]

local IrisUtils = {}

local iris = assert(script.Parent.Parent:FindFirstChild("Iris", true), "Iris not found")
IrisUtils.Iris = iris

return IrisUtils
