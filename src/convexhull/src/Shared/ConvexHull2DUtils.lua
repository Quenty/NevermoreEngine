--!strict
--[=[
	@class ConvexHull2DUtils
]=]

local ConvexHull2DUtils = {}

--[=[
	Computes a convex hull using Andrew's monotone chain algorithm in O(n log n).

	Returns the hull counter-clockwise, starting from the point with the smallest X
	(then smallest Y). Points inside the hull or along its edges are excluded, and the
	input is not modified. The returned points are the same Vector2 values passed in.

	https://en.wikibooks.org/wiki/Algorithm_Implementation/Geometry/Convex_hull/Monotone_chain

	@param points { Vector2 }
	@return { Vector2 }
]=]
function ConvexHull2DUtils.convexHull(points: { Vector2 }): { Vector2 }
	local pointCount = #points
	if pointCount <= 1 then
		return table.clone(points)
	end

	local sortedPointList = table.clone(points)
	table.sort(sortedPointList, function(a, b)
		if a.X == b.X then
			return a.Y < b.Y
		end
		return a.X < b.X
	end)

	local hull: { Vector2 } = {}
	local hullCount = 0

	for i = 1, pointCount do
		local point = sortedPointList[i]
		while hullCount >= 2 do
			local a, b = hull[hullCount - 1], hull[hullCount]
			if (b.X - a.X) * (point.Y - a.Y) - (b.Y - a.Y) * (point.X - a.X) > 0 then
				break
			end
			hull[hullCount] = nil
			hullCount -= 1
		end
		hullCount += 1
		hull[hullCount] = point
	end

	local lowerHullCount = hullCount + 1
	for i = pointCount - 1, 1, -1 do
		local point = sortedPointList[i]
		while hullCount >= lowerHullCount do
			local a, b = hull[hullCount - 1], hull[hullCount]
			if (b.X - a.X) * (point.Y - a.Y) - (b.Y - a.Y) * (point.X - a.X) > 0 then
				break
			end
			hull[hullCount] = nil
			hullCount -= 1
		end
		hullCount += 1
		hull[hullCount] = point
	end

	hull[hullCount] = nil

	return hull
end

--[=[
	Returns whether these 3 points are in a clockwise turn
]=]
function ConvexHull2DUtils.isClockWiseTurn(p1: Vector2, p2: Vector2, p3: Vector2): boolean
	return (p3.Y - p1.Y) * (p2.X - p1.X) < (p2.Y - p1.Y) * (p3.X - p1.X)
end

--[=[
	Computes line intersection between vectors
]=]
function ConvexHull2DUtils.lineIntersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2): Vector2?
	local r = b - a
	local s = d - c
	local dot = r.X * s.Y - r.Y * s.X
	local u = ((c.X - a.X) * r.Y - (c.Y - a.Y) * r.X) / dot
	local t = ((c.X - a.X) * s.Y - (c.Y - a.Y) * s.X) / dot
	return (0 <= u and u <= 1 and 0 <= t and t <= 1) and a + t * r or nil
end

--[=[
	Raycasts from `from` to `to` against the convex hull.
]=]
function ConvexHull2DUtils.raycast(from: Vector2, to: Vector2, hull: { Vector2 }): (Vector2?, Vector2?, Vector2?)
	local candidates = {}
	local n = #hull

	for i = 1, n do
		local current = hull[i]
		local after = hull[i % n + 1]
		local point = ConvexHull2DUtils.lineIntersect(current, after, from, to)
		if point then
			table.insert(candidates, {
				point = point,
				startPoint = current,
				finishPoint = after,
			})
		end
	end

	local closest
	local closestDist = math.huge
	for _, data in candidates do
		local dist = (data.point - from).Magnitude
		if dist < closestDist then
			closest = data
			closestDist = dist
		end
	end

	if not closest then
		return nil, nil, nil
	end

	return closest.point, closest.startPoint, closest.finishPoint
end

return ConvexHull2DUtils
