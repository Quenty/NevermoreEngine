--!strict
--[[
	@class PlaytestPlayersAction.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local PlaytestPlayersAction = require("PlaytestPlayersAction")
local StudioBridgeRegistryTestUtils = require("StudioBridgeRegistryTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function dispatch(payload: { [string]: any })
	local host = StudioBridgeRegistryTestUtils.setup()
	PlaytestPlayersAction.register(host.registry)
	return host.invoke("playtestPlayers", payload, "r1") :: any
end

describe("playtestPlayers", function()
	it("should list the players", function()
		local response = dispatch({ op = "list" })

		expect(response.type).toEqual("playtestPlayersResult")
		expect(#response.payload.players).toEqual(#game:GetService("Players"):GetPlayers())
	end)

	it("should answer remove at once with no player left to wait for", function()
		local response = dispatch({ op = "remove", kick = {}, names = { "NoSuchPlayer" }, timeoutSec = 5 })

		expect(response.payload.remaining).toEqual({})
	end)

	it("should reject an unknown op", function()
		local response = dispatch({ op = "nope" })

		expect(response.type).toEqual("error")
		expect(response.payload.message).toContain("Unknown playtestPlayers op")
	end)

	it("should reject add without a count", function()
		local response = dispatch({ op = "add", timeoutSec = 5 })

		expect(response.type).toEqual("error")
	end)
end)
