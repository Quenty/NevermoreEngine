--!strict
--[[
	@class ConvexHull2DUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ConvexHull2DUtils = require("ConvexHull2DUtils")
local Jest = require("Jest")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local SQUARE = {
	Vector2.new(0, 0),
	Vector2.new(2, 0),
	Vector2.new(2, 2),
	Vector2.new(0, 2),
}

describe("ConvexHull2DUtils.convexHull", function()
	it("returns an empty hull for no points", function()
		expect(ConvexHull2DUtils.convexHull({})).toEqual({})
	end)

	it("returns a single point as its own hull", function()
		expect(ConvexHull2DUtils.convexHull({ Vector2.new(1, 2) })).toEqual({ Vector2.new(1, 2) })
	end)

	it("returns both points of a pair, leftmost first", function()
		expect(ConvexHull2DUtils.convexHull({ Vector2.new(3, 0), Vector2.new(0, 0) })).toEqual({
			Vector2.new(0, 0),
			Vector2.new(3, 0),
		})
	end)

	it("returns a triangle counter-clockwise from the leftmost point", function()
		local hull = ConvexHull2DUtils.convexHull({ Vector2.new(2, 0), Vector2.new(0, 0), Vector2.new(1, 2) })

		expect(hull).toEqual({ Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(1, 2) })
	end)

	it("excludes interior points", function()
		local hull = ConvexHull2DUtils.convexHull({
			Vector2.new(1, 1),
			Vector2.new(0, 0),
			Vector2.new(2, 0),
			Vector2.new(2, 2),
			Vector2.new(0, 2),
		})

		expect(hull).toHaveLength(4)
		expect(hull).toEqual(expect.arrayContaining(SQUARE))
	end)

	it("winds counter-clockwise", function()
		local hull = ConvexHull2DUtils.convexHull({
			Vector2.new(0, 1),
			Vector2.new(1, 0),
			Vector2.new(2, 1),
			Vector2.new(1, 2),
			Vector2.new(1, 1),
		})

		local doubleSignedArea = 0
		for i, point in hull do
			local nextPoint = hull[(i % #hull) + 1]
			doubleSignedArea += point.X * nextPoint.Y - nextPoint.X * point.Y
		end

		expect(hull).toHaveLength(4)
		expect(doubleSignedArea).toBeCloseTo(4, 5)
	end)

	it("starts at a point with the smallest X", function()
		local hull = ConvexHull2DUtils.convexHull({
			Vector2.new(5, 5),
			Vector2.new(-3, 1),
			Vector2.new(4, -2),
			Vector2.new(0, 6),
		})

		expect(hull[1]).toEqual(Vector2.new(-3, 1))
	end)

	it("returns each corner once when points are duplicated", function()
		local hull = ConvexHull2DUtils.convexHull({
			Vector2.new(0, 0),
			Vector2.new(0, 0),
			Vector2.new(2, 0),
			Vector2.new(1, 2),
		})

		expect(hull).toEqual({ Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(1, 2) })
	end)

	it("includes every corner when edges have collinear points", function()
		local hull = ConvexHull2DUtils.convexHull({
			Vector2.new(0, 0),
			Vector2.new(1, 0),
			Vector2.new(2, 0),
			Vector2.new(2, 1),
			Vector2.new(2, 2),
			Vector2.new(1, 2),
			Vector2.new(0, 2),
			Vector2.new(0, 1),
		})

		expect(hull).toEqual(expect.arrayContaining(SQUARE))
	end)

	it("returns the same Vector2 objects it was given", function()
		local pointList = { Vector2.new(2, 0), Vector2.new(0, 0), Vector2.new(1, 2), Vector2.new(1, 0.5) }

		local hull = ConvexHull2DUtils.convexHull(pointList)

		local copiedCount = 0
		for _, point in hull do
			local isOriginal = false
			for _, original in pointList do
				if rawequal(point, original) then
					isOriginal = true
				end
			end
			if not isOriginal then
				copiedCount += 1
			end
		end
		expect(hull).toHaveLength(3)
		expect(copiedCount).toBe(0)
	end)

	it("hulls points sampled densely around several circles", function()
		local pointList = {}
		for i = 0, 3 do
			local center = Vector2.new(i * 3.4, 0)
			for degrees = 0, 357, 3 do
				local angle = math.rad(degrees)
				table.insert(pointList, center + Vector2.new(math.cos(angle), math.sin(angle)) * 1.6)
			end
		end

		local hull = ConvexHull2DUtils.convexHull(pointList)

		expect(#hull).toBeGreaterThan(100)
		expect(#hull).toBeLessThan(#pointList)
		local outsideCount = 0
		for i, point in hull do
			local nextPoint = hull[(i % #hull) + 1]
			for _, other in pointList do
				if ConvexHull2DUtils.isClockWiseTurn(point, nextPoint, other) then
					outsideCount += 1
				end
			end
		end
		expect(outsideCount).toBe(0)
	end)

	it("keeps both ends when every point is collinear", function()
		local hull = ConvexHull2DUtils.convexHull({ Vector2.new(0, 0), Vector2.new(1, 1), Vector2.new(2, 2) })

		expect(hull).toEqual({ Vector2.new(0, 0), Vector2.new(2, 2) })
	end)
end)

describe("ConvexHull2DUtils.isClockWiseTurn", function()
	it("is true for a clockwise turn", function()
		expect(ConvexHull2DUtils.isClockWiseTurn(Vector2.new(0, 0), Vector2.new(0, 1), Vector2.new(1, 0))).toBe(true)
	end)

	it("is false for a counter-clockwise turn", function()
		expect(ConvexHull2DUtils.isClockWiseTurn(Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1))).toBe(false)
	end)

	it("is false for collinear points", function()
		expect(ConvexHull2DUtils.isClockWiseTurn(Vector2.new(0, 0), Vector2.new(1, 1), Vector2.new(2, 2))).toBe(false)
	end)

	it("is false when the first two points coincide", function()
		expect(ConvexHull2DUtils.isClockWiseTurn(Vector2.new(0, 0), Vector2.new(0, 0), Vector2.new(1, 0))).toBe(false)
	end)
end)

describe("ConvexHull2DUtils.lineIntersect", function()
	it("returns where two segments cross", function()
		local point =
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(2, 2), Vector2.new(0, 2), Vector2.new(2, 0))

		expect(point).toEqual(Vector2.new(1, 1))
	end)

	it("returns nil when the segments do not meet", function()
		expect(
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1))
		).toBeNil()
	end)

	it("returns nil when only the extended lines would cross", function()
		expect(
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(1, 1), Vector2.new(3, 0), Vector2.new(2, 1))
		).toBeNil()
	end)

	it("includes a shared endpoint", function()
		local point =
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(2, 0), Vector2.new(2, 2))

		expect(point).toEqual(Vector2.new(2, 0))
	end)

	it("includes an endpoint touching the other segment's middle", function()
		local point =
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(1, 0), Vector2.new(1, 2))

		expect(point).toEqual(Vector2.new(1, 0))
	end)

	it("returns nil for parallel segments", function()
		expect(
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(0, 1), Vector2.new(2, 1))
		).toBeNil()
	end)

	it("returns nil for overlapping collinear segments", function()
		expect(
			ConvexHull2DUtils.lineIntersect(Vector2.new(0, 0), Vector2.new(2, 0), Vector2.new(1, 0), Vector2.new(3, 0))
		).toBeNil()
	end)
end)

describe("ConvexHull2DUtils.raycast", function()
	it("returns the nearest hit and the edge it hit", function()
		local point, startPoint, finishPoint = ConvexHull2DUtils.raycast(Vector2.new(-1, 1), Vector2.new(5, 1), SQUARE)

		expect(point).toEqual(Vector2.new(0, 1))
		expect(startPoint).toEqual(Vector2.new(0, 2))
		expect(finishPoint).toEqual(Vector2.new(0, 0))
	end)

	it("hits the far edge when cast from inside the hull", function()
		local point, startPoint, finishPoint = ConvexHull2DUtils.raycast(Vector2.new(1, 1), Vector2.new(5, 1), SQUARE)

		expect(point).toEqual(Vector2.new(2, 1))
		expect(startPoint).toEqual(Vector2.new(2, 0))
		expect(finishPoint).toEqual(Vector2.new(2, 2))
	end)

	it("returns the first edge in hull order when cast through a corner", function()
		local point, startPoint, finishPoint = ConvexHull2DUtils.raycast(Vector2.new(-1, -1), Vector2.new(3, 3), SQUARE)

		expect(point).toEqual(Vector2.new(0, 0))
		expect(startPoint).toEqual(Vector2.new(0, 0))
		expect(finishPoint).toEqual(Vector2.new(2, 0))
	end)

	it("returns nil when the ray misses", function()
		local point, startPoint, finishPoint = ConvexHull2DUtils.raycast(Vector2.new(-1, 5), Vector2.new(5, 5), SQUARE)

		expect(point).toBeNil()
		expect(startPoint).toBeNil()
		expect(finishPoint).toBeNil()
	end)

	it("returns nil when the ray stops short of the hull", function()
		local point = ConvexHull2DUtils.raycast(Vector2.new(-3, 1), Vector2.new(-1, 1), SQUARE)

		expect(point).toBeNil()
	end)
end)
