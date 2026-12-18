--!strict
--[=[
	Action that answers `queryState` with Studio's run mode, the open place and
	the Studio version.

	Request: `{ type: "queryState", payload: {} }`
	Response: `{ type: "stateResult", payload: { state, placeName, placeId, gameId, viewportSize?, studioVersion } }`

	@class QueryStateAction
]=]

local require = require(script.Parent.loader).load(script)

local RunService = game:GetService("RunService")

local StudioBridgeRegistry = require("StudioBridgeRegistry")

local QueryStateAction = {}

--[=[
	Registers the `queryState` handler.
]=]
function QueryStateAction.register(registry: StudioBridgeRegistry.StudioBridgeRegistry)
	registry:RegisterHandler({
		Name = "queryState",
		Description = "Reports the place and the state Studio is in",
		Args = {},
		ResponseType = "stateResult",
	}, function(payload)
		return QueryStateAction._queryState(payload)
	end)
end

function QueryStateAction._queryState(_payload: { [string]: any }): { [string]: any }
	return {
		state = QueryStateAction._getState(),
		placeName = game.Name or "Unknown",
		placeId = game.PlaceId,
		gameId = game.GameId,
		viewportSize = QueryStateAction._getViewportSize(),
		-- selene: allow(undefined_variable)
		studioVersion = version(),
	}
end

--[[
	The camera's viewport in pixels, or nil when the DataModel has no camera.
]]
function QueryStateAction._getViewportSize(): { number }?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	return { camera.ViewportSize.X, camera.ViewportSize.Y }
end

function QueryStateAction._getState(): string
	if not RunService:IsRunning() then
		return "Edit"
	end

	local isClient = RunService:IsClient()
	local isServer = RunService:IsServer()
	if isClient and not isServer then
		return "Client"
	elseif isServer and not isClient then
		return "Server"
	else
		return "Play"
	end
end

return QueryStateAction
