--!strict
--[=[
	3D convex hull computation using an incremental hull.

	https://en.wikipedia.org/wiki/Convex_hull_algorithms#Incremental_convex_hull

	@class ConvexHull3DUtils
]=]

local require = require(script.Parent.loader).load(script)

local Draw = require("Draw")

local RELATIVE_EPSILON = 1e-6
local SAME_PLANE_NORMAL_DOT = 1 - 1e-6

local ConvexHull3DUtils = {}

type Face = {
	a: number,
	b: number,
	c: number,
	normalX: number,
	normalY: number,
	normalZ: number,
	offset: number,
}

type PointBuffer = {
	xList: { number },
	yList: { number },
	zList: { number },
}

--[=[
	Computes the vertices of the convex hull for a given set of points, in input order.
	Points inside the hull, or on its faces or edges, are excluded. Duplicate points
	are returned once.

	When every point is coplanar, returns the corners of the polygon they form. When
	every point is collinear, returns both ends. When every point is the same, returns
	that point.

	@param points { Vector3 }
	@return { Vector3 }
]=]
function ConvexHull3DUtils.convexHull(points: { Vector3 }): { Vector3 }
	assert(type(points) == "table", "Bad points")

	if #points <= 3 then
		error("Not enough points to make a hull")
	end

	local buffer: PointBuffer = { xList = {}, yList = {}, zList = {} }
	local scale = 0
	for index, point in points do
		buffer.xList[index] = point.X
		buffer.yList[index] = point.Y
		buffer.zList[index] = point.Z
		scale = math.max(scale, math.abs(point.X), math.abs(point.Y), math.abs(point.Z))
	end
	local epsilon = scale * RELATIVE_EPSILON

	local first = ConvexHull3DUtils._pickFarthestFromPoint(buffer, 1)
	local second = ConvexHull3DUtils._pickFarthestFromPoint(buffer, first)
	if ConvexHull3DUtils._distance(buffer, first, second) <= epsilon then
		return { points[first] }
	end

	local third, thirdDistance = ConvexHull3DUtils._pickFarthestFromLine(buffer, first, second)
	if thirdDistance <= epsilon then
		return ConvexHull3DUtils._toPointList(points, { [first] = true, [second] = true })
	end

	local fourth, fourthDistance = ConvexHull3DUtils._pickFarthestFromPlane(buffer, first, second, third)
	local virtualIndex: number? = nil
	if fourthDistance <= epsilon then
		virtualIndex = ConvexHull3DUtils._addApex(buffer, first, second, third)
		fourth = virtualIndex :: number
	end

	local seedList = { first, second, third, fourth }
	local insideX, insideY, insideZ = 0, 0, 0
	for _, index in seedList do
		insideX += buffer.xList[index] / 4
		insideY += buffer.yList[index] / 4
		insideZ += buffer.zList[index] / 4
	end

	local function makeFace(a: number, b: number, c: number): Face
		return ConvexHull3DUtils._makeFace(buffer, a, b, c, insideX, insideY, insideZ)
	end

	local faceList: { Face } = {
		makeFace(first, second, third),
		makeFace(first, second, fourth),
		makeFace(first, third, fourth),
		makeFace(second, third, fourth),
	}

	local seedSet = { [first] = true, [second] = true, [third] = true, [fourth] = true }
	local edgeKeyStride = #buffer.xList + 1

	for index = 1, #points do
		if seedSet[index] then
			continue
		end

		local x, y, z = buffer.xList[index], buffer.yList[index], buffer.zList[index]
		local keptFaceList: { Face } = {}
		local visibleEdgeSet: { [number]: { number } } = {}
		local anyVisible = false

		for _, face in faceList do
			if face.normalX * x + face.normalY * y + face.normalZ * z - face.offset > epsilon then
				anyVisible = true
				visibleEdgeSet[face.a * edgeKeyStride + face.b] = { face.a, face.b }
				visibleEdgeSet[face.b * edgeKeyStride + face.c] = { face.b, face.c }
				visibleEdgeSet[face.c * edgeKeyStride + face.a] = { face.c, face.a }
			else
				table.insert(keptFaceList, face)
			end
		end

		if anyVisible then
			for _, edge in visibleEdgeSet do
				if not visibleEdgeSet[edge[2] * edgeKeyStride + edge[1]] then
					table.insert(keptFaceList, makeFace(edge[1], edge[2], index))
				end
			end
			faceList = keptFaceList
		end
	end

	local vertexIndexSet: { [number]: boolean } = {}
	for index, incidentFaceList in ConvexHull3DUtils._groupFacesByVertex(faceList) do
		if index ~= virtualIndex and ConvexHull3DUtils._countDistinctPlanes(incidentFaceList) >= 3 then
			vertexIndexSet[index] = true
		end
	end

	return ConvexHull3DUtils._toPointList(points, vertexIndexSet)
end

function ConvexHull3DUtils.drawVertices(points: { Vector3 }, color: Color3?): Folder
	local folder = Instance.new("Folder")
	folder.Name = "ConvexHullPoints"
	folder.Archivable = false

	for _, point in points do
		Draw.point(point, color, folder)
	end

	folder.Parent = Draw.getDefaultParent()

	return folder
end

function ConvexHull3DUtils._groupFacesByVertex(faceList: { Face }): { [number]: { Face } }
	local vertexToFaceList: { [number]: { Face } } = {}
	for _, face in faceList do
		for _, index in { face.a, face.b, face.c } do
			local incidentFaceList = vertexToFaceList[index]
			if not incidentFaceList then
				incidentFaceList = {}
				vertexToFaceList[index] = incidentFaceList
			end
			table.insert(incidentFaceList, face)
		end
	end
	return vertexToFaceList
end

function ConvexHull3DUtils._countDistinctPlanes(faceList: { Face }): number
	local distinctFaceList: { Face } = {}
	for _, face in faceList do
		local isDistinct = true
		for _, other in distinctFaceList do
			local dot = face.normalX * other.normalX + face.normalY * other.normalY + face.normalZ * other.normalZ
			if dot >= SAME_PLANE_NORMAL_DOT then
				isDistinct = false
				break
			end
		end
		if isDistinct then
			table.insert(distinctFaceList, face)
			if #distinctFaceList >= 3 then
				break
			end
		end
	end
	return #distinctFaceList
end

function ConvexHull3DUtils._toPointList(points: { Vector3 }, indexSet: { [number]: boolean }): { Vector3 }
	local pointList = {}
	for index, point in points do
		if indexSet[index] then
			table.insert(pointList, point)
		end
	end
	return pointList
end

function ConvexHull3DUtils._distance(buffer: PointBuffer, a: number, b: number): number
	local dx = buffer.xList[b] - buffer.xList[a]
	local dy = buffer.yList[b] - buffer.yList[a]
	local dz = buffer.zList[b] - buffer.zList[a]
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function ConvexHull3DUtils._pickFarthestFromPoint(buffer: PointBuffer, from: number): number
	local bestIndex = from
	local bestDistance = -1
	for index = 1, #buffer.xList do
		local distance = ConvexHull3DUtils._distance(buffer, from, index)
		if distance > bestDistance then
			bestIndex = index
			bestDistance = distance
		end
	end
	return bestIndex
end

function ConvexHull3DUtils._pickFarthestFromLine(buffer: PointBuffer, a: number, b: number): (number, number)
	local ax, ay, az = buffer.xList[a], buffer.yList[a], buffer.zList[a]
	local lineX, lineY, lineZ = buffer.xList[b] - ax, buffer.yList[b] - ay, buffer.zList[b] - az
	local lineLength = math.sqrt(lineX * lineX + lineY * lineY + lineZ * lineZ)

	local bestIndex = a
	local bestDistance = -1
	for index = 1, #buffer.xList do
		local px, py, pz = buffer.xList[index] - ax, buffer.yList[index] - ay, buffer.zList[index] - az
		local crossX = lineY * pz - lineZ * py
		local crossY = lineZ * px - lineX * pz
		local crossZ = lineX * py - lineY * px
		local distance = math.sqrt(crossX * crossX + crossY * crossY + crossZ * crossZ) / lineLength
		if distance > bestDistance then
			bestIndex = index
			bestDistance = distance
		end
	end
	return bestIndex, bestDistance
end

function ConvexHull3DUtils._planeNormal(buffer: PointBuffer, a: number, b: number, c: number): (number, number, number)
	local ax, ay, az = buffer.xList[a], buffer.yList[a], buffer.zList[a]
	local abX, abY, abZ = buffer.xList[b] - ax, buffer.yList[b] - ay, buffer.zList[b] - az
	local acX, acY, acZ = buffer.xList[c] - ax, buffer.yList[c] - ay, buffer.zList[c] - az
	local normalX = abY * acZ - abZ * acY
	local normalY = abZ * acX - abX * acZ
	local normalZ = abX * acY - abY * acX
	local length = math.sqrt(normalX * normalX + normalY * normalY + normalZ * normalZ)
	if length == 0 then
		return 0, 0, 0
	end
	return normalX / length, normalY / length, normalZ / length
end

function ConvexHull3DUtils._pickFarthestFromPlane(
	buffer: PointBuffer,
	a: number,
	b: number,
	c: number
): (number, number)
	local normalX, normalY, normalZ = ConvexHull3DUtils._planeNormal(buffer, a, b, c)
	local offset = normalX * buffer.xList[a] + normalY * buffer.yList[a] + normalZ * buffer.zList[a]

	local bestIndex = a
	local bestDistance = -1
	for index = 1, #buffer.xList do
		local distance = math.abs(
			normalX * buffer.xList[index] + normalY * buffer.yList[index] + normalZ * buffer.zList[index] - offset
		)
		if distance > bestDistance then
			bestIndex = index
			bestDistance = distance
		end
	end
	return bestIndex, bestDistance
end

function ConvexHull3DUtils._addApex(buffer: PointBuffer, a: number, b: number, c: number): number
	local normalX, normalY, normalZ = ConvexHull3DUtils._planeNormal(buffer, a, b, c)
	local height = ConvexHull3DUtils._distance(buffer, a, b)

	local index = #buffer.xList + 1
	buffer.xList[index] = (buffer.xList[a] + buffer.xList[b] + buffer.xList[c]) / 3 + normalX * height
	buffer.yList[index] = (buffer.yList[a] + buffer.yList[b] + buffer.yList[c]) / 3 + normalY * height
	buffer.zList[index] = (buffer.zList[a] + buffer.zList[b] + buffer.zList[c]) / 3 + normalZ * height
	return index
end

function ConvexHull3DUtils._makeFace(
	buffer: PointBuffer,
	a: number,
	b: number,
	c: number,
	insideX: number,
	insideY: number,
	insideZ: number
): Face
	local normalX, normalY, normalZ = ConvexHull3DUtils._planeNormal(buffer, a, b, c)
	local offset = normalX * buffer.xList[a] + normalY * buffer.yList[a] + normalZ * buffer.zList[a]

	if normalX * insideX + normalY * insideY + normalZ * insideZ - offset > 0 then
		return { a = a, b = c, c = b, normalX = -normalX, normalY = -normalY, normalZ = -normalZ, offset = -offset }
	end

	return { a = a, b = b, c = c, normalX = normalX, normalY = normalY, normalZ = normalZ, offset = offset }
end

return ConvexHull3DUtils
