--!strict
--[=[
	Key based CoreGuiEnabler, singleton.
	Use this class to load/unload CoreGuis / other GUIs by disabling based upon keys.
	Keys are additive, so if you have more than 1 disabled, it's ok.

	```lua
	local CoreGuiEnabler = require("CoreGuiEnabler")

	-- Disable the backpack for 5 seconds
	local cleanup = CoreGuiEnabler:Disable(newproxy(), Enum.CoreGuiType.Backpack)
	task.delay(5, cleanup)
	```

	@class CoreGuiEnabler
]=]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local StarterPlayer = game:GetService("StarterPlayer")
local UserInputService = game:GetService("UserInputService")

local CharacterUtils = require("CharacterUtils")
local Maid = require("Maid")
local Observable = require("Observable")
local ObservableSubscriptionTable = require("ObservableSubscriptionTable")
local PlayerMock = require("PlayerMock")
local Rx = require("Rx")
local Symbol = require("Symbol")

local ALL_TOKEN = Symbol.named("allToken")

local CoreGuiEnabler = {}
CoreGuiEnabler.ClassName = "CoreGuiEnabler"
CoreGuiEnabler.__index = CoreGuiEnabler

type CoreGuiStateData = {
	lastState: boolean,
	onChangeCallback: (boolean) -> (),
	disabledBy: { [any]: any },
}

export type CoreGuiEnabler = typeof(setmetatable(
	{} :: {
		_maid: Maid.Maid,
		_states: { [any]: CoreGuiStateData },
		_stateSubs: ObservableSubscriptionTable.ObservableSubscriptionTable<boolean>,
	},
	{} :: typeof({ __index = CoreGuiEnabler })
))

function CoreGuiEnabler.new(): CoreGuiEnabler
	local self: CoreGuiEnabler = setmetatable({} :: any, CoreGuiEnabler)

	self._maid = Maid.new()
	self._states = {}

	self._stateSubs = self._maid:Add(ObservableSubscriptionTable.new() :: any)

	self:AddState(Enum.CoreGuiType.Backpack, function(isEnabled)
		self:_setCoreGuiEnabled(Enum.CoreGuiType.Backpack, isEnabled)

		local localPlayer = Players.LocalPlayer or PlayerMock.getMockedLocalPlayer()
		if localPlayer then
			CharacterUtils.unequipTools(localPlayer)
		end
	end)

	self:AddState(Enum.CoreGuiType.SelfView, function(_isEnabled) end)

	self:AddState(Enum.CoreGuiType.All, function(isEnabled)
		for _, coreGuiType in Enum.CoreGuiType:GetEnumItems() do
			if coreGuiType ~= Enum.CoreGuiType.All then
				if isEnabled then
					self:Enable(ALL_TOKEN, coreGuiType)
				else
					self:Disable(ALL_TOKEN, coreGuiType)
				end
			end
		end
	end)

	for _, coreGuiType in Enum.CoreGuiType:GetEnumItems() do
		if not self._states[coreGuiType] then
			self:AddState(coreGuiType, function(isEnabled)
				self:_setCoreGuiEnabled(coreGuiType, isEnabled)
			end)
		end
	end

	self:_addStarterGuiState("TopbarEnabled")
	self:_addStarterGuiState("BadgesNotificationsActive")
	self:_addStarterGuiState("PointsNotificationsActive")

	self:AddState("ModalEnabled", function(isEnabled)
		UserInputService.ModalEnabled = not isEnabled
	end)

	local wasEnabled = StarterPlayer.EnableMouseLockOption
	self:AddState("EnableMouseLockOption", function(isEnabled)
		StarterPlayer.EnableMouseLockOption = wasEnabled and isEnabled
	end)

	self:AddState("MouseIconEnabled", function(isEnabled)
		UserInputService.MouseIconEnabled = isEnabled
	end)

	return self
end

function CoreGuiEnabler._addStarterGuiState(self: CoreGuiEnabler, stateName: string)
	self:AddState(stateName, function(isEnabled)
		local success, err = pcall(function()
			StarterGui:SetCore(stateName, isEnabled)
		end)
		if not success then
			warn("[CoreGuiEnabler] - Failed to set core", err)
		end
	end)
end

--[=[
	Gets the current state

	@param coreGuiState string | CoreGuiType
	@return boolean
]=]
function CoreGuiEnabler.IsEnabled(self: CoreGuiEnabler, coreGuiState: string | Enum.CoreGuiType): boolean
	local data = self:_getStateData(coreGuiState)

	return next(data.disabledBy) == nil
end

--[=[
	Observes the state whenever it changed
	@param coreGuiState string | CoreGuiType
	@return Observable<boolean>
]=]
function CoreGuiEnabler.ObserveIsEnabled(
	self: CoreGuiEnabler,
	coreGuiState: string | Enum.CoreGuiType
): Observable.Observable<boolean>
	self:_getStateData(coreGuiState)

	return self._stateSubs:Observe(coreGuiState):Pipe({
		Rx.startFrom(function()
			return { self:IsEnabled(coreGuiState) }
		end) :: any,
	}) :: any
end

--[=[
	Adds a state that can be disabled or enabled.
	@param coreGuiState string | CoreGuiType
	@param onChangeCallback (isEnabled: boolean)
]=]
function CoreGuiEnabler.AddState(
	self: CoreGuiEnabler,
	coreGuiState: string | Enum.CoreGuiType,
	onChangeCallback: (isEnabled: boolean) -> ()
)
	assert(type(onChangeCallback) == "function", "must have onChangeCallback as function")
	assert(self._states[coreGuiState] == nil, "state already exists")

	self._states[coreGuiState] = {
		lastState = true,
		onChangeCallback = onChangeCallback,
		disabledBy = {},
	}
end

--[=[
	Disables a CoreGuiState
	@param key any
	@param coreGuiState string | CoreGuiType
	@return function -- Callback function to re-enable the state
]=]
function CoreGuiEnabler.Disable(self: CoreGuiEnabler, key: any, coreGuiState: string | Enum.CoreGuiType): () -> ()
	assert(key ~= nil, "Bad key")

	self:_getStateData(coreGuiState)
	self:_setDisabledByKey(coreGuiState, key, true)

	return function()
		self:Enable(key, coreGuiState)
	end
end

--[=[
	Disables a CoreGuiState under a newly generated key.
	@param coreGuiState string | CoreGuiType
	@return function -- Callback function to re-enable the state
]=]
function CoreGuiEnabler.PushDisable(self: CoreGuiEnabler, coreGuiState: string | Enum.CoreGuiType): () -> ()
	local maid = Maid.new()

	local key = HttpService:GenerateGUID(false)

	maid:GiveTask(self:Disable(key, coreGuiState))

	return function()
		maid:DoCleaning()
	end
end

--[=[
	Enables a state for a given key
	@param key any
	@param coreGuiState string | CoreGuiType
]=]
function CoreGuiEnabler.Enable(self: CoreGuiEnabler, key: any, coreGuiState: string | Enum.CoreGuiType)
	assert(key ~= nil, "Bad key")

	self:_getStateData(coreGuiState)
	self:_setDisabledByKey(coreGuiState, key, nil)
end

function CoreGuiEnabler._getStateData(self: CoreGuiEnabler, coreGuiState: string | Enum.CoreGuiType): CoreGuiStateData
	local data = self._states[coreGuiState]
	if not data then
		error(string.format("[CoreGuiEnabler] - State '%s' does not exist.", tostring(coreGuiState)))
	end

	return data
end

function CoreGuiEnabler._setDisabledByKey(
	self: CoreGuiEnabler,
	coreGuiState: string | Enum.CoreGuiType,
	key: any,
	value: true?
)
	assert(key ~= nil, "Bad key")

	local data = self:_getStateData(coreGuiState)
	data.disabledBy[key] = value

	local newState = next(data.disabledBy) == nil
	if data.lastState ~= newState then
		data.lastState = newState
		data.onChangeCallback(newState)
		self._stateSubs:Fire(coreGuiState, newState)
	end
end

-- SetCoreGuiEnabled is a client-only engine call. With a mock local player designated (headless
-- test runs), the effect is recorded on the mock instead, so tests read the state production wrote.
function CoreGuiEnabler._setCoreGuiEnabled(_self: CoreGuiEnabler, coreGuiType: Enum.CoreGuiType, isEnabled: boolean)
	local localPlayer = Players.LocalPlayer or PlayerMock.getMockedLocalPlayer()
	if localPlayer ~= nil and PlayerMock.isMock(localPlayer) then
		PlayerMock.writeLookup(localPlayer, "StarterGui.SetCoreGuiEnabled", isEnabled, coreGuiType)
	else
		StarterGui:SetCoreGuiEnabled(coreGuiType, isEnabled)
	end
end

return CoreGuiEnabler.new()
