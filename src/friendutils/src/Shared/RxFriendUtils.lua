--!strict
--[=[
	Utilities for observing the local player's friends.

	@class RxFriendUtils
]=]

local require = require(script.Parent.loader).load(script)

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Brio = require("Brio")
local CoreGuiUtils = require("CoreGuiUtils")
local Maid = require("Maid")
local Observable = require("Observable")
local PlayerMock = require("PlayerMock")
local Promise = require("Promise")
local PromiseRetryUtils = require("PromiseRetryUtils")

local MAX_GET_CORE_ATTEMPTS = 5
local GET_CORE_INITIAL_WAIT_TIME = 0.5
local MAX_FRIENDSHIP_READ_ATTEMPTS = 3
local FRIENDSHIP_READ_INITIAL_WAIT_SECONDS = 5

local RxFriendUtils = {}

--[=[
	Observe friends in the current server (not including the LocalPlayer!), useful for social GUIs.
	The lifetimes exist for the whole duration another player is a friend and in your server.
	This means if a player is unfriended + friended multiple times per session, they will have emitted multiple friend lifetimes.

	Works against [PlayerMock] players on either side: mocks in the DataModel are enumerated alongside
	real players, and friendship resolves through the mock's `"Player.IsFriendsWithAsync"` domain. A
	mock local player answers `StarterGui:GetCore` with its own stand-in for the CoreGui events below,
	so a test fires a friending the way the CoreGui does:

	```lua
	PlayerMock.callMethod(player, "StarterGui.GetCore", "PlayerFriendedEvent"):Fire(otherPlayer)
	```

	@param player Player?
	@return Observable<Brio<Player>>
]=]
function RxFriendUtils.observeFriendsInServerAsBrios(player: Player?): Observable.Observable<Brio.Brio<Player>>
	player = player or Players.LocalPlayer

	assert(typeof(player) == "Instance", "Bad player")

	local observedPlayer: Player = player :: Player

	-- Note that 'PlayerFriendedEvent' and 'PlayerUnfriendedEvent' are currently unreliable.
	-- See: https://devforum.roblox.com/t/getcores-playerfriendedevent-and-playerunfriendedevent-bindableevents-firing-at-inappropriate-times/570403/4
	-- Due to players initially starting with an 'unknown' friend value, they fire for all players in the game at launch, and on the first time another player that joins the server.
	-- This is unexpected, they should really be firing when the state changes between Friended <-> Unfriended!
	-- Therefore, we must also use Player:IsFriendsWith() initially, and then use the below events just for when the state changes.
	return Observable.new(function(sub)
		local maid = Maid.new()

		-- Friendship reads and core lookups can resolve after cleanup.
		local cancelled = false
		maid:GiveTask(function()
			cancelled = true
		end)

		local function handleFriendState(otherPlayer: Player, isFriendsWith: boolean)
			if otherPlayer == Players.LocalPlayer then
				return
			end

			if isFriendsWith then
				-- Only create a new brio if we we're not already friends...
				-- As stated above, the CoreGUI event is unreliable and could fire many times!
				if not maid[otherPlayer] then
					local friendshipBrio = Brio.new(otherPlayer)
					maid[otherPlayer] = friendshipBrio
					sub:Fire(friendshipBrio)
				end
			else
				maid[otherPlayer] = nil
			end
		end

		local function handleNewPlayerAsync(otherPlayer: Player)
			if otherPlayer == observedPlayer then
				return
			end

			local promise = RxFriendUtils._promiseIsFriendsWith(observedPlayer, otherPlayer)
			maid[promise] = promise
			promise:Finally(function()
				maid[promise] = nil
			end)

			promise:Then(function(isFriendsWith: boolean)
				if otherPlayer.Parent == nil then
					return
				end

				handleFriendState(otherPlayer, isFriendsWith)
			end, function(err)
				if cancelled or otherPlayer.Parent == nil then
					return
				end

				warn(
					string.format(
						"[RxFriendUtils.observeFriendsInServerAsBrios] Couldn't get friendship status with %q: %s",
						otherPlayer.Name,
						tostring(err)
					)
				)
			end)
		end

		local function handlePlayerRemoving(otherPlayer: Player)
			maid[otherPlayer] = nil
		end

		maid:GiveTask(Players.PlayerRemoving:Connect(handlePlayerRemoving))
		maid:GiveTask(Players.PlayerAdded:Connect(handleNewPlayerAsync))

		-- Mocks never appear in Players:GetPlayers() or PlayerAdded, so enumerate them through their tag.
		maid:GiveTask(CollectionService:GetInstanceAddedSignal(PlayerMock.TAG):Connect(function(instance)
			handleNewPlayerAsync((instance :: any) :: Player)
		end))
		maid:GiveTask(CollectionService:GetInstanceRemovedSignal(PlayerMock.TAG):Connect(function(instance)
			handlePlayerRemoving((instance :: any) :: Player)
		end))

		for _, otherPlayer in Players:GetPlayers() do
			task.spawn(handleNewPlayerAsync, otherPlayer)
		end

		for _, tagged in CollectionService:GetTagged(PlayerMock.TAG) do
			task.spawn(handleNewPlayerAsync, (tagged :: any) :: Player)
		end

		-- Handle changes for players already in this server.
		-- There's a non-zero chance these get removed someday... :(
		-- https://devforum.roblox.com/t/playerfriendedevent-was-deleted-from-corescripts/696683
		-- So just incase these connections throw, retrieve them off-thread so we don't error out the whole observable.
		-- Only allow this while the game is running too
		local localPlayer = Players.LocalPlayer or PlayerMock.getMockedLocalPlayer()
		if observedPlayer == localPlayer and (RunService:IsRunning() or PlayerMock.isMock(observedPlayer)) then
			local function connectCoreEvent(coreName: string, isFriendsWith: boolean)
				local promise = maid:GivePromise(
					CoreGuiUtils.promiseRetryGetCore(MAX_GET_CORE_ATTEMPTS, GET_CORE_INITIAL_WAIT_TIME, coreName)
				)

				promise:Then(function(coreEvent)
					if cancelled then
						return
					end

					maid:GiveTask(coreEvent.Event:Connect(function(otherPlayer: Player)
						handleFriendState(otherPlayer, isFriendsWith)
					end))
				end, function(err)
					if cancelled then
						return
					end

					warn(`[RxFriendUtils] Couldn't get core {coreName}: {tostring(err)}`)
				end)
			end

			connectCoreEvent("PlayerFriendedEvent", true)
			connectCoreEvent("PlayerUnfriendedEvent", false)
		end

		return maid
	end) :: any
end

function RxFriendUtils._readFriendshipAsync(observedPlayer: Player, otherPlayer: Player): boolean
	if PlayerMock.isMock(observedPlayer) then
		return PlayerMock.callMethod(observedPlayer, "Player.IsFriendsWithAsync", RxFriendUtils._getUserId(otherPlayer))
	elseif PlayerMock.isMock(otherPlayer) then
		return PlayerMock.callMethod(otherPlayer, "Player.IsFriendsWithAsync", RxFriendUtils._getUserId(observedPlayer))
	end

	return observedPlayer:IsFriendsWithAsync(RxFriendUtils._getUserId(otherPlayer))
end

function RxFriendUtils._getUserId(player: Player): number
	return if PlayerMock.isMock(player) then PlayerMock.read(player, "UserId") else player.UserId
end

function RxFriendUtils._promiseIsFriendsWith(observedPlayer: Player, otherPlayer: Player): Promise.Promise<boolean>
	return PromiseRetryUtils.retry(function()
		return Promise.spawn(function(resolve, reject)
			local ok, result = pcall(RxFriendUtils._readFriendshipAsync, observedPlayer, otherPlayer)
			if ok then
				resolve(result == true)
			else
				reject(result)
			end
		end)
	end, {
		initialWaitTime = FRIENDSHIP_READ_INITIAL_WAIT_SECONDS,
		maxAttempts = MAX_FRIENDSHIP_READ_ATTEMPTS,
		printWarning = false,
	})
end

return RxFriendUtils
