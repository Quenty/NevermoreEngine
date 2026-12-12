--!strict

local RunService = game:GetService("RunService")

local currentPlugin: Plugin? = plugin

local function clonePluginTemplate(pluginScript: Instance): Instance?
	if currentPlugin and not RunService:IsRunning() then
		return pluginScript:Clone()
	end
	return nil
end

local playtestBridgeTemplate = clonePluginTemplate(script)

local modules = script:WaitForChild("modules")
local loader = (modules:FindFirstChild("LoaderUtils", true) :: Instance).Parent

local require = require(loader).bootstrapPlugin(modules)

local PluginHost = require("PluginHost")
local PrecompiledSources = require("PrecompiledSources")
local StudioBridgeClient = require("StudioBridgeClient")
local StudioBridgePlaceIdentityUtils = require("StudioBridgePlaceIdentityUtils")
local StudioBridgeSessionUtils = require("StudioBridgeSessionUtils")

local PLANTED_PLUGINS_TIMEOUT_SEC = 30

local PORT = "{{PORT}}"
local SESSION_ID = "{{SESSION_ID}}"
local IS_EPHEMERAL = ("{{EPHEMERAL}}" :: string) == "true"

local function getPlaytestArgs(): StudioBridgeSessionUtils.PlaytestArgs?
	if not RunService:IsRunning() then
		return nil
	end

	local ok, testArgs = pcall(function()
		return (game:GetService("StudioTestService") :: any):GetTestArgs()
	end)
	return if ok then StudioBridgeSessionUtils.getPlaytestArgs(testArgs) else nil
end

-- Starts the managed plugins the edit session planted for this playtest
local function startPlantedPlugins(
	pluginHost: PluginHost.PluginHost,
	playtestArgs: StudioBridgeSessionUtils.PlaytestArgs?
)
	if not (playtestArgs and playtestArgs.hasPlugins and playtestArgs.playtestId) then
		return
	end

	local replicatedStorage = game:GetService("ReplicatedStorage")
	local deadline = os.clock() + PLANTED_PLUGINS_TIMEOUT_SEC
	local folder = PluginHost.findPlanted(replicatedStorage, playtestArgs.playtestId)
	while not folder and os.clock() < deadline do
		replicatedStorage.ChildAdded:Wait()
		folder = PluginHost.findPlanted(replicatedStorage, playtestArgs.playtestId)
	end

	if folder then
		pluginHost:StartPlanted(folder)
	end
end

local function startPlugin(pluginObject: Plugin)
	local playtestArgs = getPlaytestArgs()
	local isPlaytestWithoutBridgePort = RunService:IsRunning() and not playtestArgs
	if not RunService:IsStudio() or isPlaytestWithoutBridgePort then
		return
	end

	if playtestArgs and RunService:IsServer() then
		local planted =
			StudioBridgeSessionUtils.findPlantedBridge(game:GetService("ServerScriptService"), playtestArgs.playtestId)
		if planted then
			planted:Destroy()
		end
	end

	-- Before anything can press Play: a playtest takes its ids from this DataModel.
	if not RunService:IsRunning() then
		StudioBridgePlaceIdentityUtils.applyMarkedIdentity(game)
	end

	local pluginHost =
		PluginHost.new(pluginObject, pluginObject, script:WaitForChild("ManagedPluginProxyProvider") :: ModuleScript)
	startPlantedPlugins(pluginHost, playtestArgs)

	local stop = StudioBridgeClient.start({
		ephemeral = if IS_EPHEMERAL then { port = PORT, sessionId = SESSION_ID } else nil,
		playtestArgs = playtestArgs,
		playtestBridgeTemplate = playtestBridgeTemplate,
		pluginHost = pluginHost,
	})

	pluginObject.Unloading:Connect(function()
		stop()
		pluginHost:Destroy()
	end)
end

local function startPlanted()
	local playtestArgs = getPlaytestArgs()
	if not playtestArgs then
		return
	end

	local isPlantedForThisPlaytest = if RunService:IsServer()
		then StudioBridgeSessionUtils.findPlantedBridge(script.Parent :: Instance, playtestArgs.playtestId) == script
		else script:GetAttribute("PlaytestId") == playtestArgs.playtestId
	local precompiled = script:FindFirstChild("Precompiled")
	if not (isPlantedForThisPlaytest and precompiled) then
		return
	end

	local pluginHost = PluginHost.newPlanted()
	startPlantedPlugins(pluginHost, playtestArgs)

	local stop = StudioBridgeClient.start({
		playtestArgs = playtestArgs,
		compile = PrecompiledSources.createCompiler(precompiled),
		pluginHost = pluginHost,
	})

	script.Destroying:Connect(function()
		stop()
		pluginHost:Destroy()
	end)
end

if currentPlugin then
	startPlugin(currentPlugin)
else
	startPlanted()
end
