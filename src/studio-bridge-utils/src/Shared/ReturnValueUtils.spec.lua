--!strict
--[[
	@class ReturnValueUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local ReturnValueUtils = require("ReturnValueUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ReturnValueUtils.serialize", function()
	it("should carry every value in order", function()
		expect(ReturnValueUtils.serialize(table.pack(1, "two", true))).toEqual({ 1, "two", true } :: { any })
	end)

	it("should keep nested tables and arrays", function()
		expect(ReturnValueUtils.serialize(table.pack({ a = { b = 1 } }, { 1, 2, 3 }))).toEqual({
			{ a = { b = 1 } },
			{ 1, 2, 3 },
		} :: { any })
	end)

	it("should turn non-string keys into strings", function()
		expect(ReturnValueUtils.serialize(table.pack({ [1] = "a", [5] = "b" }))).toEqual({
			{ ["1"] = "a", ["5"] = "b" },
		})
	end)

	it("should keep a nil in its position", function()
		expect(ReturnValueUtils.serialize(table.pack(1, nil, 3))).toEqual({ 1, { type = "Nil" }, 3 } :: { any })
	end)

	it("should serialize nothing as an empty list", function()
		expect(ReturnValueUtils.serialize({ n = 0 })).toEqual({})
	end)

	it("should report a cycle instead of recursing forever", function()
		local cycle = {}
		cycle.self = cycle

		local serialized = ReturnValueUtils.serialize(table.pack(cycle))

		expect(serialized[1].self).toEqual({ type = "Unsupported", typeName = "table", toString = "<cycle>" })
	end)

	it("should mark non-finite numbers", function()
		local serialized = ReturnValueUtils.serialize(table.pack(math.huge, 0 / 0))

		expect(serialized[1]).toEqual({ type = "Unsupported", typeName = "number", toString = "inf" })
		expect(serialized[2].type).toEqual("Unsupported")
	end)

	it("should mark functions unsupported", function()
		local serialized = ReturnValueUtils.serialize(table.pack(print))

		expect(serialized[1].type).toEqual("Unsupported")
		expect(serialized[1].typeName).toEqual("function")
	end)

	it("should serialize Roblox values", function()
		local serialized = ReturnValueUtils.serialize(
			table.pack(Vector3.new(1, 2, 3), Color3.new(1, 0, 0), Enum.KeyCode.E, UDim2.new(0.5, 10, 1, 20), workspace)
		)

		expect(serialized).toEqual({
			{ type = "Vector3", value = { 1, 2, 3 } },
			{ type = "Color3", value = { 1, 0, 0 } },
			{ type = "EnumItem", enum = "KeyCode", name = "E", value = Enum.KeyCode.E.Value },
			{ type = "UDim2", value = { 0.5, 10, 1, 20 } },
			{ type = "Instance", className = "Workspace", path = "Workspace" },
		} :: { any })
	end)
end)
