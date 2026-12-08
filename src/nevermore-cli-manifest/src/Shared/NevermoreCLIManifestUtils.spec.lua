--!strict
--[[
	@class NevermoreCLIManifestUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local NevermoreCLIManifestUtils = require("NevermoreCLIManifestUtils")
local ObservableSpy = require("ObservableSpy")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	return {
		newInjectedInstance = function(): Instance
			local instance = Instance.new("Folder")
			instance:SetAttribute("Deployed", true)
			instance:SetAttribute("Commit", "a1b2c3d")
			instance:SetAttribute("Version", "a1b2c3d4e5f67890a1b2c3d4e5f67890a1b2c3d4")
			instance:SetAttribute("Branch", "main")
			instance:SetAttribute("PackageVersion", "1.0.0")
			instance:SetAttribute("Target", "test")
			instance:SetAttribute("Timestamp", "2026-07-15T00:00:00.000Z")
			instance:SetAttribute("Published", false)
			instance:SetAttribute("PlaceId", "136978232832565")
			instance:SetAttribute("UniverseId", "9716264427")
			instance:SetAttribute("BasePlaceId", "71403466083947")
			instance:SetAttribute("BasePlaceVersion", "158")
			instance:SetAttribute(
				"Places",
				'[{"name":"chapter0","placeId":97235312452456,"universeId":9716264427},'
					.. '{"name":"chapter1","placeId":87639818897831,"universeId":9716264427}]'
			)
			return instance
		end,
	}
end

describe("NevermoreCLIManifestUtils injection", function()
	it("reports an injected place as deployed", function()
		local controller = setup()
		expect(NevermoreCLIManifestUtils.isDeployed(controller.newInjectedInstance())).toEqual(true)
	end)

	it("reads reasonable metadata back from the injected attributes", function()
		local controller = setup()
		local metadata = NevermoreCLIManifestUtils.getGameMetadata(controller.newInjectedInstance())

		expect(metadata.deployed).toEqual(true)

		expect(type(metadata.commit)).toEqual("string")
		expect(#(metadata.commit :: string) >= 7).toEqual(true)
		expect(string.match(metadata.commit :: string, "^%x+$")).never.toBeNil()

		expect(type(metadata.version)).toEqual("string")
		expect(#(metadata.version :: string) >= #(metadata.commit :: string)).toEqual(true)
		expect(string.match(metadata.version :: string, "^%x+$")).never.toBeNil()

		expect(metadata.packageVersion).toEqual("1.0.0")

		expect(metadata.target).toEqual("test")
		expect(metadata.published).toEqual(false)

		expect(type(metadata.timestamp)).toEqual("string")
		expect(#(metadata.timestamp :: string) > 0).toEqual(true)

		expect(type(metadata.placeId)).toEqual("number")
		expect(metadata.placeId > 0).toEqual(true)
		expect(type(metadata.universeId)).toEqual("number")
		expect(metadata.universeId > 0).toEqual(true)

		expect(metadata.basePlaceId).toEqual(71403466083947)
		expect(metadata.basePlaceVersion).toEqual(158)
	end)

	it("leaves the base place fields nil on a build that merged none", function()
		local controller = setup()
		local instance = controller.newInjectedInstance()
		instance:SetAttribute("BasePlaceId", nil)
		instance:SetAttribute("BasePlaceVersion", nil)

		local metadata = NevermoreCLIManifestUtils.getGameMetadata(instance)

		expect(metadata.basePlaceId).toBeNil()
		expect(metadata.basePlaceVersion).toBeNil()
		expect(metadata.deployed).toEqual(true)
	end)

	it("observes the injected metadata", function()
		local controller = setup()
		local instance = controller.newInjectedInstance()

		local receivedValues = ObservableSpy.new(NevermoreCLIManifestUtils.observeGameMetadata(instance))

		local receivedValue = receivedValues:GetLastValue()
		expect(receivedValue).never.toBeNil()
		expect(receivedValue.deployed).toEqual(true)
		expect(receivedValue.commit).toEqual(NevermoreCLIManifestUtils.getGameMetadata(instance).commit)

		receivedValues:Destroy()
	end)
end)

describe("NevermoreCLIManifestUtils without injection", function()
	it("reports an unstamped place as not deployed", function()
		local instance = Instance.new("Folder")
		expect(NevermoreCLIManifestUtils.isDeployed(instance)).toEqual(false)

		local metadata = NevermoreCLIManifestUtils.getGameMetadata(instance)
		expect(metadata.deployed).toEqual(false)
		expect(metadata.commit).toBeNil()
		expect(metadata.placeId).toBeNil()
		expect(metadata.universeId).toBeNil()
	end)
end)

describe("NevermoreCLIManifestUtils place table", function()
	it("reads the whole target's places from the injected table", function()
		local controller = setup()
		local places = NevermoreCLIManifestUtils.getPlaces(controller.newInjectedInstance())
		expect(#places).toEqual(2)
		expect(places[1].name).toEqual("chapter0")
		expect(places[2].name).toEqual("chapter1")
	end)

	it("preserves large place IDs exactly", function()
		local controller = setup()
		local places = NevermoreCLIManifestUtils.getPlaces(controller.newInjectedInstance())
		-- Above 2^24: proves the JSON-string path avoids the float32 corruption a
		-- numeric attribute would suffer.
		expect(places[1].placeId).toEqual(97235312452456)
		expect(places[2].placeId).toEqual(87639818897831)
		expect(places[1].universeId).toEqual(9716264427)
	end)

	it("returns an empty list without injection", function()
		expect(#NevermoreCLIManifestUtils.getPlaces(Instance.new("Folder"))).toEqual(0)
	end)

	it("degrades malformed place data to an empty list", function()
		local instance = Instance.new("Folder")
		instance:SetAttribute("Places", "not json{")
		expect(#NevermoreCLIManifestUtils.getPlaces(instance)).toEqual(0)
	end)

	it("observes the injected place table", function()
		local controller = setup()
		local receivedValues =
			ObservableSpy.new(NevermoreCLIManifestUtils.observePlaces(controller.newInjectedInstance()))

		expect(receivedValues:GetLastValue()).never.toBeNil()
		expect(#receivedValues:GetLastValue()).toEqual(2)

		receivedValues:Destroy()
	end)
end)

describe("NevermoreCLIManifestUtils running place", function()
	it("agrees with isDeployed", function()
		local metadata = NevermoreCLIManifestUtils.getGameMetadata()
		expect(type(metadata)).toEqual("table")
		expect(metadata.deployed).toEqual(NevermoreCLIManifestUtils.isDeployed())
	end)

	it("carries a real deploy stamp when deployed by the CLI", function()
		local metadata = NevermoreCLIManifestUtils.getGameMetadata()
		if not metadata.deployed then
			expect(metadata.commit).toBeNil()
			return
		end

		expect(type(metadata.commit)).toEqual("string")
		expect(#(metadata.commit :: string) >= 7).toEqual(true)
		expect(string.match(metadata.commit :: string, "^%x+$")).never.toBeNil()

		expect(metadata.target).toEqual("test")
		expect(metadata.published).toEqual(false)

		expect(type(metadata.timestamp)).toEqual("string")
		expect(#(metadata.timestamp :: string) > 0).toEqual(true)

		expect(type(metadata.placeId)).toEqual("number")
		expect(metadata.placeId > 0).toEqual(true)
		expect(type(metadata.universeId)).toEqual("number")
		expect(metadata.universeId > 0).toEqual(true)
	end)
end)
