--!strict
--[[
	@class Raycaster.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Raycaster = require("Raycaster")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local ORIGIN = Vector3.new(0, 10000, 0)
local DOWN_RAY = Ray.new(ORIGIN, Vector3.new(0, -100, 0))

type Controller = {
	newPart: () -> BasePart,
	newStack: (count: number) -> { BasePart },
	Destroy: (self: Controller) -> (),
}

local function setup(): Controller
	local maid = Maid.new()

	local function newPart(): BasePart
		local part = Instance.new("Part")
		part.Anchored = true
		part.Size = Vector3.new(4, 1, 4)
		maid:GiveTask(part)
		return part
	end

	local controller: Controller = {
		newPart = newPart,

		newStack = function(count)
			local parts = {}
			for index = 1, count do
				local part = newPart()
				part.Name = "Layer" .. index
				part.Position = ORIGIN - Vector3.new(0, index * 10, 0)
				part.Parent = Workspace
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

describe("Raycaster properties", function()
	it("has defaults", function()
		local raycaster = Raycaster.new()

		expect(raycaster.IgnoreWater).toBe(false)
		expect(raycaster.MaxCasts).toBe(5)
		expect(raycaster.Filter).toBe(nil)
		expect(raycaster.IgnoreList).toEqual({})
	end)

	it("takes the filter from the constructor", function()
		local function filter()
			return false
		end

		local raycaster = Raycaster.new(filter)

		expect(raycaster.Filter).toBe(filter)
	end)

	it("sets valid values", function()
		local raycaster = Raycaster.new()

		raycaster.IgnoreWater = true
		raycaster.MaxCasts = 2

		expect(raycaster.IgnoreWater).toBe(true)
		expect(raycaster.MaxCasts).toBe(2)
	end)

	it("rejects values of the wrong type", function()
		local raycaster: any = Raycaster.new()

		expect(function()
			raycaster.IgnoreWater = 1
		end).toThrow()
		expect(function()
			raycaster.MaxCasts = "5"
		end).toThrow()
		expect(function()
			raycaster.Filter = true
		end).toThrow()
	end)

	it("errors on unknown keys", function()
		local raycaster: any = Raycaster.new()

		expect(function()
			return raycaster.NotAProperty
		end).toThrow()
		expect(function()
			raycaster.NotAProperty = true
		end).toThrow()
	end)
end)

describe("Raycaster.Ignore", function()
	it("adds a single instance", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local part = controller.newPart()

		raycaster:Ignore(part)

		expect(raycaster.IgnoreList).toEqual({ part })
		controller:Destroy()
	end)

	it("adds every instance in a list", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local first = controller.newPart()
		local second = controller.newPart()

		local list: { Instance } = { first, second }
		raycaster:Ignore(list)

		expect(raycaster.IgnoreList).toEqual({ first, second })
		controller:Destroy()
	end)

	it("returns a cleanup that removes a single instance", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local kept = controller.newPart()
		local part = controller.newPart()

		raycaster:Ignore(kept)
		local cleanup = raycaster:Ignore(part)
		cleanup()

		expect(raycaster.IgnoreList).toEqual({ kept })
		controller:Destroy()
	end)

	it("returns a cleanup that removes the whole list", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local kept = controller.newPart()

		raycaster:Ignore(kept)
		local list: { Instance } = { controller.newPart(), controller.newPart() }
		local cleanup = raycaster:Ignore(list)
		cleanup()

		expect(raycaster.IgnoreList).toEqual({ kept })
		controller:Destroy()
	end)

	it("removes only one copy when the same instance was ignored twice", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local part = controller.newPart()

		raycaster:Ignore(part)
		local cleanup = raycaster:Ignore(part)
		cleanup()

		expect(raycaster.IgnoreList).toEqual({ part })
		controller:Destroy()
	end)

	it("is unaffected by later changes to the list passed in", function()
		local controller = setup()
		local raycaster = Raycaster.new()
		local first = controller.newPart()
		local second = controller.newPart()
		local list: { Instance } = { first }

		local cleanup = raycaster:Ignore(list)
		table.insert(list, second)

		expect(raycaster.IgnoreList).toEqual({ first })

		raycaster:Ignore(second)
		cleanup()

		expect(raycaster.IgnoreList).toEqual({ second })
		controller:Destroy()
	end)

	it("errors on a bad argument", function()
		local raycaster: any = Raycaster.new()

		expect(function()
			raycaster:Ignore(5)
		end).toThrow()
	end)
end)

describe("Raycaster.FindPartOnRay", function()
	it("returns nil when nothing is hit", function()
		local raycaster = Raycaster.new()

		expect(raycaster:FindPartOnRay(DOWN_RAY)).toBe(nil)
	end)

	it("returns the nearest part", function()
		local controller = setup()
		local parts = controller.newStack(2)
		local raycaster = Raycaster.new()

		local result = raycaster:FindPartOnRay(DOWN_RAY)
		assert(result, "Expected a hit")

		expect(result.Part).toBe(parts[1])
		expect(result.Position.Y).toBeCloseTo(parts[1].Position.Y + 0.5, 3)
		expect(result.Normal:FuzzyEq(Vector3.yAxis)).toBe(true)
		controller:Destroy()
	end)

	it("skips ignored parts", function()
		local controller = setup()
		local parts = controller.newStack(2)
		local raycaster = Raycaster.new()
		raycaster:Ignore(parts[1])

		local result = raycaster:FindPartOnRay(DOWN_RAY)
		assert(result, "Expected a hit")

		expect(result.Part).toBe(parts[2])
		controller:Destroy()
	end)

	it("hits a part again once its ignore is cleaned up", function()
		local controller = setup()
		local parts = controller.newStack(2)
		local raycaster = Raycaster.new()
		local cleanup = raycaster:Ignore(parts[1])
		cleanup()

		local result = raycaster:FindPartOnRay(DOWN_RAY)
		assert(result, "Expected a hit")

		expect(result.Part).toBe(parts[1])
		controller:Destroy()
	end)

	it("casts past parts the filter rejects", function()
		local controller = setup()
		local parts = controller.newStack(3)
		local raycaster = Raycaster.new(function(data: Raycaster.RaycastData)
			return data.Part ~= parts[3]
		end)

		local result = raycaster:FindPartOnRay(DOWN_RAY)
		assert(result, "Expected a hit")

		expect(result.Part).toBe(parts[3])
		controller:Destroy()
	end)

	it("does not add filtered parts to the ignore list", function()
		local controller = setup()
		local parts = controller.newStack(2)
		local raycaster = Raycaster.new(function(data: Raycaster.RaycastData)
			return data.Part == parts[1]
		end)

		raycaster:FindPartOnRay(DOWN_RAY)

		expect(raycaster.IgnoreList).toEqual({})
		controller:Destroy()
	end)

	it("returns nil once MaxCasts runs out", function()
		local controller = setup()
		controller.newStack(3)
		local raycaster = Raycaster.new(function()
			return true
		end)
		raycaster.MaxCasts = 2

		expect(raycaster:FindPartOnRay(DOWN_RAY)).toBe(nil)
		controller:Destroy()
	end)

	it("errors when not given a Ray", function()
		local raycaster: any = Raycaster.new()

		expect(function()
			raycaster:FindPartOnRay(Vector3.zero)
		end).toThrow()
	end)
end)
