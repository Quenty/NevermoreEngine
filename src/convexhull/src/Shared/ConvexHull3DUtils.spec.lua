--!strict
--[[
	@class ConvexHull3DUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ConvexHull3DUtils = require("ConvexHull3DUtils")
local Draw = require("Draw")
local Jest = require("Jest")
local Maid = require("Maid")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local CUBE_CORNERS = {
	Vector3.new(0, 0, 0),
	Vector3.new(0, 0, 1),
	Vector3.new(0, 1, 0),
	Vector3.new(0, 1, 1),
	Vector3.new(1, 0, 0),
	Vector3.new(1, 0, 1),
	Vector3.new(1, 1, 0),
	Vector3.new(1, 1, 1),
}

local TETRAHEDRON = {
	Vector3.new(0, 0, 0),
	Vector3.new(4, 0, 0),
	Vector3.new(0, 4, 0),
	Vector3.new(0, 0, 4),
}

type Controller = {
	drawVertices: (points: { Vector3 }, color: Color3?) -> Folder,
	Destroy: (self: Controller) -> (),
}

local function setup(): Controller
	local maid = Maid.new()

	local controller: Controller = {
		drawVertices = function(points, color)
			return maid:Add(ConvexHull3DUtils.drawVertices(points, color))
		end,

		Destroy = function()
			maid:DoCleaning()
		end,
	}

	return controller
end

describe("ConvexHull3DUtils.convexHull", function()
	it("errors with three or fewer points", function()
		expect(function()
			ConvexHull3DUtils.convexHull({ Vector3.new(0, 0, 0), Vector3.new(1, 0, 0), Vector3.new(0, 1, 0) })
		end).toThrow("Not enough points to make a hull")
	end)

	it("errors when not given a table", function()
		expect(function()
			ConvexHull3DUtils.convexHull(nil :: any)
		end).toThrow("Bad points")
	end)

	it("returns every vertex of a tetrahedron", function()
		local hull = ConvexHull3DUtils.convexHull(TETRAHEDRON)

		expect(hull).toHaveLength(4)
		expect(hull).toEqual(expect.arrayContaining(TETRAHEDRON))
	end)

	it("excludes a point inside a tetrahedron", function()
		local pointList = table.clone(TETRAHEDRON)
		table.insert(pointList, Vector3.new(0.5, 0.5, 0.5))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(4)
		expect(hull).toEqual(expect.arrayContaining(TETRAHEDRON))
	end)

	it("returns every corner of a cube and excludes its center", function()
		local pointList = table.clone(CUBE_CORNERS)
		table.insert(pointList, Vector3.new(0.5, 0.5, 0.5))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(8)
		expect(hull).toEqual(expect.arrayContaining(CUBE_CORNERS))
	end)

	it("returns every vertex of a square pyramid", function()
		local pointList = {
			Vector3.new(0, 0, 0),
			Vector3.new(2, 0, 0),
			Vector3.new(0, 0, 2),
			Vector3.new(2, 0, 2),
			Vector3.new(1, 2, 1),
		}

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(5)
		expect(hull).toEqual(expect.arrayContaining(pointList))
	end)

	it("returns each vertex once when points are duplicated", function()
		local hull = ConvexHull3DUtils.convexHull({
			Vector3.new(0, 0, 0),
			Vector3.new(0, 0, 0),
			Vector3.new(1, 0, 0),
			Vector3.new(0, 1, 0),
			Vector3.new(0, 0, 1),
		})

		expect(hull).toHaveLength(4)
	end)

	it("returns the outer points of a sphere and excludes points inside it", function()
		local random = Random.new(7)
		local pointList = {}
		for _ = 1, 40 do
			table.insert(pointList, random:NextUnitVector() * 5)
		end
		for _ = 1, 10 do
			table.insert(pointList, random:NextUnitVector())
		end

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(40)
		for _, point in hull do
			expect(point.Magnitude).toBeCloseTo(5, 3)
		end
	end)

	it("returns every vertex of an octahedron with interior points", function()
		local octahedron = {
			Vector3.new(1, 0, 0),
			Vector3.new(-1, 0, 0),
			Vector3.new(0, 1, 0),
			Vector3.new(0, -1, 0),
			Vector3.new(0, 0, 1),
			Vector3.new(0, 0, -1),
		}
		local pointList = table.clone(octahedron)
		table.insert(pointList, Vector3.new(0, 0, 0))
		table.insert(pointList, Vector3.new(0.2, 0.1, -0.1))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(6)
		expect(hull).toEqual(expect.arrayContaining(octahedron))
	end)
end)

describe("ConvexHull3DUtils.convexHull edge cases", function()
	it("returns the corners of a polygon when every point is coplanar", function()
		local square = {
			Vector3.new(0, 0, 0),
			Vector3.new(2, 0, 0),
			Vector3.new(2, 0, 2),
			Vector3.new(0, 0, 2),
		}
		local pointList = table.clone(square)
		table.insert(pointList, Vector3.new(1, 0, 1))
		table.insert(pointList, Vector3.new(1, 0, 0))
		table.insert(pointList, Vector3.new(2, 0, 1))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(4)
		expect(hull).toEqual(expect.arrayContaining(square))
	end)

	it("returns the corners of a tilted coplanar polygon", function()
		local cframe = CFrame.new(3, -2, 5) * CFrame.Angles(0.4, 1.1, -0.7)
		local corners = {
			cframe:PointToWorldSpace(Vector3.new(0, 0, 0)),
			cframe:PointToWorldSpace(Vector3.new(3, 0, 0)),
			cframe:PointToWorldSpace(Vector3.new(3, 2, 0)),
			cframe:PointToWorldSpace(Vector3.new(0, 2, 0)),
		}
		local pointList = table.clone(corners)
		table.insert(pointList, cframe:PointToWorldSpace(Vector3.new(1, 1, 0)))
		table.insert(pointList, cframe:PointToWorldSpace(Vector3.new(2, 0.5, 0)))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(4)
		expect(hull).toEqual(expect.arrayContaining(corners))
	end)

	it("returns both ends when every point is collinear", function()
		local hull = ConvexHull3DUtils.convexHull({
			Vector3.new(0, 1, 0),
			Vector3.new(0, 3, 0),
			Vector3.new(0, 0, 0),
			Vector3.new(0, 2, 0),
		})

		expect(hull).toHaveLength(2)
		expect(hull).toEqual(expect.arrayContaining({ Vector3.new(0, 0, 0), Vector3.new(0, 3, 0) }))
	end)

	it("returns one point when every point is the same", function()
		local point = Vector3.new(1, 2, 3)

		local hull = ConvexHull3DUtils.convexHull({ point, point, point, point })

		expect(hull).toEqual({ point })
	end)

	it("excludes points on the faces and edges of a cube", function()
		local pointList = table.clone(CUBE_CORNERS)
		table.insert(pointList, Vector3.new(0.5, 0.5, 0))
		table.insert(pointList, Vector3.new(0.5, 0.5, 1))
		table.insert(pointList, Vector3.new(0, 0.5, 0.5))
		table.insert(pointList, Vector3.new(1, 0.25, 0.75))
		table.insert(pointList, Vector3.new(0.5, 0, 0))
		table.insert(pointList, Vector3.new(1, 1, 0.5))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(8)
		expect(hull).toEqual(expect.arrayContaining(CUBE_CORNERS))
	end)

	it("returns only the corners of a box filled with random points", function()
		local random = Random.new(11)
		local pointList = {}
		for _ = 1, 60 do
			table.insert(pointList, Vector3.new(random:NextNumber(), random:NextNumber(), random:NextNumber()))
		end
		for _ = 1, 30 do
			table.insert(pointList, Vector3.new(random:NextInteger(0, 1), random:NextNumber(), random:NextNumber()))
		end
		for _, corner in CUBE_CORNERS do
			table.insert(pointList, corner)
		end

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(8)
		expect(hull).toEqual(expect.arrayContaining(CUBE_CORNERS))
	end)

	it("returns every corner of a cube far from the origin", function()
		local offset = Vector3.new(10000, -5000, 2500)
		local corners = {}
		local pointList = {}
		for _, corner in CUBE_CORNERS do
			table.insert(corners, corner * 4 + offset)
			table.insert(pointList, corner * 4 + offset)
		end
		table.insert(pointList, Vector3.new(2, 2, 2) + offset)

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(8)
		expect(hull).toEqual(expect.arrayContaining(corners))
	end)

	it("returns every corner of a very small cube", function()
		local corners = {}
		local pointList = {}
		for _, corner in CUBE_CORNERS do
			table.insert(corners, corner * 0.001)
			table.insert(pointList, corner * 0.001)
		end
		table.insert(pointList, Vector3.new(0.0005, 0.0005, 0.0005))

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(8)
		expect(hull).toEqual(expect.arrayContaining(corners))
	end)

	it("returns every vertex of an icosahedron surrounding random interior points", function()
		local phi = (1 + math.sqrt(5)) / 2
		local icosahedron = {}
		for _, a in { -1, 1 } do
			for _, b in { -phi, phi } do
				table.insert(icosahedron, Vector3.new(0, a, b))
				table.insert(icosahedron, Vector3.new(a, b, 0))
				table.insert(icosahedron, Vector3.new(b, 0, a))
			end
		end
		local random = Random.new(3)
		local pointList = {}
		for _ = 1, 40 do
			table.insert(pointList, random:NextUnitVector() * random:NextNumber() * 0.9)
		end
		for _, vertex in icosahedron do
			table.insert(pointList, vertex)
		end

		local hull = ConvexHull3DUtils.convexHull(pointList)

		expect(hull).toHaveLength(12)
		expect(hull).toEqual(expect.arrayContaining(icosahedron))
	end)
end)

describe("ConvexHull3DUtils.drawVertices", function()
	it("draws a point for each vertex into a folder", function()
		local controller = setup()

		local folder = controller.drawVertices({ Vector3.new(0, 0, 0), Vector3.new(1, 1, 1) }, Color3.new(1, 0, 0))

		expect(folder.Name).toBe("ConvexHullPoints")
		expect(folder.Archivable).toBe(false)
		expect(folder:GetChildren()).toHaveLength(2)

		controller:Destroy()
	end)

	it("parents the folder to the default draw parent", function()
		local controller = setup()

		local folder = controller.drawVertices({ Vector3.new(0, 0, 0) })

		expect(folder.Parent).toBe(Draw.getDefaultParent())

		controller:Destroy()
	end)

	it("returns an empty folder for no vertices", function()
		local controller = setup()

		local folder = controller.drawVertices({})

		expect(folder:GetChildren()).toHaveLength(0)

		controller:Destroy()
	end)
end)
