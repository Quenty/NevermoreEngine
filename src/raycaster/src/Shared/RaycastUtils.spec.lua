--!strict
--[[
	@class RaycastUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local RaycastUtils = require("RaycastUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local ORIGIN = Vector3.new(0, 20000, 0)
local DOWN = Vector3.new(0, -100, 0)

type Controller = {
	newPart: (depth: number) -> BasePart,
	newStack: (count: number) -> { BasePart },
	Destroy: (self: Controller) -> (),
}

local function setup(): Controller
	local maid = Maid.new()

	local function newPart(depth: number): BasePart
		local part = Instance.new("Part")
		part.Anchored = true
		part.Size = Vector3.new(4, 1, 4)
		part.Position = ORIGIN - Vector3.new(0, depth, 0)
		part.Parent = Workspace
		maid:GiveTask(part)
		return part
	end

	local controller: Controller = {
		newPart = newPart,

		newStack = function(count)
			local parts = {}
			for index = 1, count do
				local part = newPart(index * 10)
				part.Name = "Layer" .. index
				table.insert(parts, part)
			end
			return parts
		end,

		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("RaycastUtils.raycastSingleExit", function()
	it("returns where the segment leaves the part", function()
		local controller = setup()
		local part = controller.newPart(10)

		local result = RaycastUtils.raycastSingleExit(ORIGIN, DOWN, part)
		assert(result, "Expected an exit")

		expect(result.Instance).toBe(part)
		expect(result.Position.Y).toBeCloseTo(part.Position.Y - 0.5, 3)
		expect(result.Normal:FuzzyEq(-Vector3.yAxis)).toBe(true)
		controller:Destroy()
	end)

	it("only considers the given part", function()
		local controller = setup()
		local parts = controller.newStack(2)

		local result = RaycastUtils.raycastSingleExit(ORIGIN, DOWN, parts[1])
		assert(result, "Expected an exit")

		expect(result.Instance).toBe(parts[1])
		controller:Destroy()
	end)

	it("returns nil when the segment misses the part", function()
		local controller = setup()
		local part = controller.newPart(10)

		expect(RaycastUtils.raycastSingleExit(ORIGIN, Vector3.new(0, 100, 0), part)).toBe(nil)
		controller:Destroy()
	end)
end)

describe("RaycastUtils.ignoreCanCollideFalse", function()
	it("ignores parts that can't collide", function()
		local controller = setup()
		local part = controller.newPart(10)

		part.CanCollide = false
		expect(RaycastUtils.ignoreCanCollideFalse(part)).toBe(true)

		part.CanCollide = true
		expect(RaycastUtils.ignoreCanCollideFalse(part)).toBe(false)
		controller:Destroy()
	end)
end)

describe("RaycastUtils.raycast", function()
	it("returns nil when nothing is hit", function()
		expect(RaycastUtils.raycast(ORIGIN, DOWN, {})).toBe(nil)
	end)

	it("returns the nearest part", function()
		local controller = setup()
		local parts = controller.newStack(2)

		local result = RaycastUtils.raycast(ORIGIN, DOWN, {})
		assert(result, "Expected a hit")

		expect(result.Instance).toBe(parts[1])
		expect(result.Position.Y).toBeCloseTo(parts[1].Position.Y + 0.5, 3)
		controller:Destroy()
	end)

	it("skips parts in the ignore list", function()
		local controller = setup()
		local parts = controller.newStack(2)

		local result = RaycastUtils.raycast(ORIGIN, DOWN, { parts[1] })
		assert(result, "Expected a hit")

		expect(result.Instance).toBe(parts[2])
		controller:Destroy()
	end)

	it("casts past parts the ignore function rejects", function()
		local controller = setup()
		local parts = controller.newStack(3)
		parts[1].CanCollide = false
		parts[2].CanCollide = false

		local result = RaycastUtils.raycast(ORIGIN, DOWN, {}, RaycastUtils.ignoreCanCollideFalse)
		assert(result, "Expected a hit")

		expect(result.Instance).toBe(parts[3])
		controller:Destroy()
	end)

	it("returns nil when the ignore function rejects everything", function()
		local controller = setup()
		controller.newStack(2)

		local result = RaycastUtils.raycast(ORIGIN, DOWN, {}, function()
			return true
		end)

		expect(result).toBe(nil)
		controller:Destroy()
	end)

	it("restores the ignore list by default", function()
		local controller = setup()
		local kept = controller.newPart(1000)
		local parts = controller.newStack(2)
		parts[1].CanCollide = false
		local ignoreList: { Instance } = { kept }

		RaycastUtils.raycast(ORIGIN, DOWN, ignoreList, RaycastUtils.ignoreCanCollideFalse)

		expect(ignoreList).toEqual({ kept })
		controller:Destroy()
	end)

	it("keeps parts the ignore function rejected when asked to", function()
		local controller = setup()
		local kept = controller.newPart(1000)
		local parts = controller.newStack(2)
		parts[1].CanCollide = false
		local ignoreList: { Instance } = { kept }

		RaycastUtils.raycast(ORIGIN, DOWN, ignoreList, RaycastUtils.ignoreCanCollideFalse, true)

		expect(ignoreList).toEqual({ kept, parts[1] })
		controller:Destroy()
	end)
end)
