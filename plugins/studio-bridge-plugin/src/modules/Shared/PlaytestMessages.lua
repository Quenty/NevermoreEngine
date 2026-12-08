--!strict
--[=[
	The message the bridge starts a Studio playtest with, from Edit. Starting a
	playtest is the host's, since it plants the bridge into the place first.
	It answers with `playtestEnded` once the playtest is over.

	- ExecutePlayModeAsync and ExecuteRunModeAsync yield until the playtest ends,
	  so the reply comes at the end, not the start. The bridge learns the
	  playtest started from its server session connecting.
	- A playtest already in progress fails the call only after it yields, so a
	  refusal also arrives as a `playtestEnded` reply, with `success = false`.
	- With `players`, it starts a multiplayer test instead: a server and a
	  client per player, each in its own Studio process.
	- The playtest id, bridge port and edit instance id ride along as the test
	  args. The playtest's DataModels cannot make the HTTP requests port
	  discovery needs, so the plugin in each connects straight to that port and
	  registers under the edit session's instance and the playtest id.
	- With `bridge`, it first plants a copy of the plugin's script tree as a
	  Script in ServerScriptService, for when Studio does not load user plugins
	  into playtests, and with `bridge.client` as a LocalScript in
	  StarterPlayerScripts. The copy cannot compile code, so it carries the
	  action modules installed here and the scripts in `bridge.precompiled`.
	  The plants are removed once the playtest ends.

	Request: `{ type: "startPlaytest", payload: { mode: "play" | "run", playtestId, bridgePort, instanceId, players?, bridge? } }`
	`bridge`: `{ precompiled: { source }, client: boolean? }`
	Response: `{ type: "playtestEnded", payload: { playtestId, success, error? } }`

	@class PlaytestMessages
]=]

local require = require(script.Parent.loader).load(script)

local ActionRouter = require("ActionRouter")

local PlaytestMessages = {}

export type Options = {
	sendMessage: ActionRouter.SendMessage,
	-- The plugin's script tree, cloned before it started
	template: Instance,
}

--[=[
	Registers `startPlaytest` on `router`. The reply waits for the playtest to
	end, so it goes through `options.sendMessage`.

	@param router ActionRouter
	@param options Options
]=]
function PlaytestMessages.register(router: ActionRouter.ActionRouter, options: Options)
	router:setResponseType("startPlaytest", "playtestEnded")
	router:register(
		"startPlaytest",
		function(payload: { [string]: any }, requestId: string, sessionId: string): { [string]: any }?
			return PlaytestMessages._startPlaytest(router, options, payload, requestId, sessionId)
		end
	)
end

function PlaytestMessages._startPlaytest(
	router: ActionRouter.ActionRouter,
	options: Options,
	payload: { [string]: any },
	requestId: string,
	sessionId: string
): { [string]: any }?
	local mode = payload.mode
	if mode ~= "play" and mode ~= "run" then
		error(`Unknown playtest mode: {tostring(mode)}`)
	end

	local playtestId = payload.playtestId
	local bridgePort = payload.bridgePort
	local instanceId = payload.instanceId
	if type(playtestId) ~= "string" or type(bridgePort) ~= "number" or type(instanceId) ~= "string" then
		error("Missing playtestId, bridgePort or instanceId in startPlaytest request")
	end

	local players = payload.players
	if players ~= nil and (type(players) ~= "number" or players < 1) then
		error(`Invalid player count: {tostring(players)}`)
	end

	local testArgs = {
		studioBridgePlaytestId = playtestId,
		studioBridgePort = bridgePort,
		studioBridgeInstanceId = instanceId,
		studioBridgePlayers = players,
	}
	local planted = {}
	if payload.bridge ~= nil then
		local plantOk, plantedOrError = pcall(
			PlaytestMessages._plant,
			router,
			options.template,
			router:GetModuleFolder(),
			payload.bridge,
			playtestId
		)
		if not plantOk then
			return { success = false, code = "SCRIPT_LOAD_ERROR", message = tostring(plantedOrError) }
		end
		planted = plantedOrError
	end
	task.spawn(PlaytestMessages._runAsync, options.sendMessage, mode, testArgs, requestId, sessionId, planted)

	-- Replied through sendMessage, so the router must not reply as well
	return nil
end

function PlaytestMessages._runAsync(
	sendMessage: ActionRouter.SendMessage,
	mode: string,
	testArgs: {
		studioBridgePlaytestId: string,
		studioBridgePort: number,
		studioBridgeInstanceId: string,
		studioBridgePlayers: number?,
	},
	requestId: string,
	sessionId: string,
	planted: { Instance }
)
	local ok, err = pcall(function()
		local studioTestService = game:GetService("StudioTestService") :: any
		if testArgs.studioBridgePlayers then
			studioTestService:ExecuteMultiplayerTestAsync(testArgs.studioBridgePlayers, testArgs)
		elseif mode == "play" then
			studioTestService:ExecutePlayModeAsync(testArgs)
		else
			studioTestService:ExecuteRunModeAsync(testArgs)
		end
	end)

	for _, instance in planted do
		instance:Destroy()
	end

	sendMessage({
		type = "playtestEnded",
		sessionId = sessionId,
		requestId = if requestId ~= "" then requestId else nil,
		payload = {
			playtestId = testArgs.studioBridgePlaytestId,
			success = ok,
			error = if ok then nil else tostring(err),
		},
	})
end

function PlaytestMessages._plant(
	router: ActionRouter.ActionRouter,
	template: Instance,
	moduleFolder: Instance,
	bridge: any,
	playtestId: string
): { Instance }
	if type(bridge) ~= "table" or type(bridge.precompiled) ~= "table" then
		error("Invalid bridge in startPlaytest request")
	end

	for _, source in bridge.precompiled do
		local fn, compileErr = router:Compile(source, "=exec")
		if not fn then
			error(
				`The code to run in the playtest doesn't compile: {compileErr or "no reason given"}. Fix it, then run the command again.`,
				0
			)
		end
	end

	local entry = template:Clone()
	entry.Name = "StudioBridgePlaytest"
	entry:SetAttribute("PlaytestId", playtestId)

	local plantedModules = Instance.new("Folder")
	plantedModules.Name = moduleFolder.Name
	for _, child in moduleFolder:GetChildren() do
		if child:IsA("ModuleScript") and child:GetAttribute("Hash") ~= nil then
			child:Clone().Parent = plantedModules
		end
	end
	local entryModules = entry:WaitForChild("modules")
	local templateModules = entryModules:FindFirstChild(moduleFolder.Name)
	if templateModules then
		templateModules:Destroy()
	end
	plantedModules.Parent = entryModules

	local precompiled = Instance.new("Folder")
	precompiled.Name = "Precompiled"
	for index, source in bridge.precompiled do
		local moduleScript = Instance.new("ModuleScript")
		moduleScript.Name = tostring(index)
		moduleScript.Source = source
		moduleScript.Parent = precompiled
	end
	precompiled.Parent = entry

	local planted = { entry }
	local clientEntry: LocalScript? = nil
	if bridge.client == true then
		clientEntry = Instance.new("LocalScript")
		local client = clientEntry :: LocalScript
		client.Name = "StudioBridgePlaytestClient"
		client.Source = (entry :: Script).Source
		client:SetAttribute("PlaytestId", playtestId)
		for _, child in entry:GetChildren() do
			child:Clone().Parent = client
		end
		table.insert(planted, client)
	end

	-- A bridge left from an earlier playtest would stand in for this one's
	local serverScriptService = game:GetService("ServerScriptService")
	local starterPlayerScripts = game:GetService("StarterPlayer"):WaitForChild("StarterPlayerScripts")
	for _, container in { serverScriptService, starterPlayerScripts } do
		for _, child in container:GetChildren() do
			if child.Name == entry.Name or child.Name == "StudioBridgePlaytestClient" then
				child:Destroy()
			end
		end
	end

	entry.Parent = serverScriptService
	if clientEntry then
		clientEntry.Parent = starterPlayerScripts
	end
	return planted
end

return PlaytestMessages
