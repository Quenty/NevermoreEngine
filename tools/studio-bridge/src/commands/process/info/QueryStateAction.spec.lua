--!strict
--[[
	@class QueryStateAction.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local QueryStateAction = require("QueryStateAction")
local StudioBridgeRegistryTestUtils = require("StudioBridgeRegistryTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("queryState", function()
	it("should answer stateResult with the run mode and the open place", function()
		local host = StudioBridgeRegistryTestUtils.setup()
		QueryStateAction.register(host.registry)

		local response: any = host.invoke("queryState", {})
		expect(type(response.payload.studioVersion)).toEqual("string")
		response.payload.studioVersion = nil

		expect(response).toEqual({
			type = "stateResult",
			sessionId = "session-1",
			payload = {
				state = "Edit",
				placeName = game.Name,
				placeId = game.PlaceId,
				gameId = game.GameId,
				viewportSize = if workspace.CurrentCamera
					then { workspace.CurrentCamera.ViewportSize.X, workspace.CurrentCamera.ViewportSize.Y }
					else nil,
			},
		})
	end)
end)
