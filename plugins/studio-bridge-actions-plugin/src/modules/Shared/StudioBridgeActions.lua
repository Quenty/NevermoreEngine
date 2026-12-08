--!strict
--[=[
	Registers every action studio-bridge's commands run in Studio.

	@class StudioBridgeActions
]=]

local require = require(script.Parent.loader).load(script)

local CaptureScreenshotAction = require("CaptureScreenshotAction")
local EndPlaytestAction = require("EndPlaytestAction")
local ExecuteAction = require("ExecuteAction")
local ExportInstancesAction = require("ExportInstancesAction")
local FindInstancesAction = require("FindInstancesAction")
local GrepScriptsAction = require("GrepScriptsAction")
local ImportInstancesAction = require("ImportInstancesAction")
local InspectInstanceAction = require("InspectInstanceAction")
local Maid = require("Maid")
local PlaytestPlayersAction = require("PlaytestPlayersAction")
local QueryLogsAction = require("QueryLogsAction")
local QueryStateAction = require("QueryStateAction")
local RecordViewportAction = require("RecordViewportAction")
local SampleInstancesAction = require("SampleInstancesAction")
local StudioBridgeRegistry = require("StudioBridgeRegistry")

local StudioBridgeActions = {}

--[=[
	Registers every action with `registry`. The actions that keep requests in
	flight end them when `maid` cleans up.

	@param registry StudioBridgeRegistry
	@param maid Maid
]=]
function StudioBridgeActions.register(registry: StudioBridgeRegistry.StudioBridgeRegistry, maid: Maid.Maid)
	-- console
	ExecuteAction.register(registry, maid)
	QueryLogsAction.register(registry)

	-- explorer
	ExportInstancesAction.register(registry)
	FindInstancesAction.register(registry)
	GrepScriptsAction.register(registry)
	ImportInstancesAction.register(registry)
	InspectInstanceAction.register(registry)
	SampleInstancesAction.register(registry, maid)

	-- playtest
	EndPlaytestAction.register(registry)
	PlaytestPlayersAction.register(registry)

	-- process
	QueryStateAction.register(registry)

	-- viewport
	CaptureScreenshotAction.register(registry, maid)
	RecordViewportAction.register(registry, maid)
end

return StudioBridgeActions
