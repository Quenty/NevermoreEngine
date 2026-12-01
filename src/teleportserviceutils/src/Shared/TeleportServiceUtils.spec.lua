--!strict
--[[
	@class TeleportServiceUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Workspace = game:GetService("Workspace")

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PlayerMock = require("PlayerMock")
local PromiseTestUtils = require("PromiseTestUtils")
local StepUtils = require("StepUtils")
local TeleportDataEnvelopeUtils = require("TeleportDataEnvelopeUtils")
local TeleportServiceUtils = require("TeleportServiceUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

-- Every result the engine can report, so a test over all of them cannot silently miss one.
local ALL_RESULTS: { Enum.TeleportResult } = Enum.TeleportResult:GetEnumItems()

local IN_FLIGHT: { Enum.TeleportResult } = {
	Enum.TeleportResult.Success,
	Enum.TeleportResult.IsTeleporting,
}

local TERMINAL: { Enum.TeleportResult } = {
	Enum.TeleportResult.GameNotFound,
	Enum.TeleportResult.Unauthorized,
	Enum.TeleportResult.Flooded,
}

local realIsServer = TeleportServiceUtils._isServer
local isServerSpy = jest.spyOn(TeleportServiceUtils, "_isServer")

local function setup()
	local maid = Maid.new()

	maid:GiveTask(function()
		isServerSpy.mockImplementation(realIsServer)
	end)

	local function newMock(userId: number): Player
		local player = PlayerMock.new({ UserId = userId })
		maid:GiveTask(player)
		return player
	end

	-- A player the mock layer will not claim, so the call reaches the engine, which refuses it.
	local function newUnmockedPlayer(): Player
		local player = Instance.new("Folder")
		player.Name = "NotAPlayerMock"
		maid:GiveTask(player)
		return (player :: any) :: Player
	end

	local function pretendClient(): ()
		isServerSpy.mockReturnValue(false)
	end

	local function useFakeTimers(): ()
		maid:GiveTask(JestUtils.useFakeTimers())
	end

	local controller
	controller = {
		newMock = newMock,
		newUnmockedPlayer = newUnmockedPlayer,
		pretendClient = pretendClient,
		useFakeTimers = useFakeTimers,
		readHop = function(player: Player, placeId: number): any
			return PlayerMock.readLookup(player, "TeleportService.Teleport", placeId)
		end,
		expectHop = function(player: Player, placeId: number): any
			local hop = controller.readHop(player, placeId)
			expect(hop).never.toBeNil()
			return hop
		end,
		clearHop = function(player: Player, placeId: number): ()
			PlayerMock.writeLookup(player, "TeleportService.Teleport", nil, placeId)
		end,
		report = function(player: Player, placeId: number, result: Enum.TeleportResult, message: string): ()
			PlayerMock.fireServiceSignal(player, "TeleportService.TeleportInitFailed", player, result, message, placeId)
		end,
		-- The everyday transient refusal, for tests about retrying rather than about classification.
		refuse = function(player: Player, placeId: number, message: string): ()
			controller.report(player, placeId, Enum.TeleportResult.GameFull, message)
		end,
		-- TeleportServiceUtils.teleport yields until the teleport is settled, and a teleport that works
		-- never settles -- the player leaves instead -- so the request is made off-thread and read back
		-- through the mock's record.
		requestTeleport = function(
			placeId: number,
			player: Player,
			teleportData: { [string]: any }?
		): () -> (boolean?, string?)
			local ok, err = nil :: boolean?, nil :: string?

			task.spawn(function()
				ok, err = TeleportServiceUtils.teleport(placeId, player, teleportData)
			end)

			return function(): (boolean?, string?)
				return ok, err
			end
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("TeleportServiceUtils.teleport", function()
	it("records the teleport with via=Teleport and its data on a mock", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880001)
		controller.requestTeleport(4567, player, { SlotId = "abc", Flag = true })

		local hop = controller.expectHop(player, 4567)
		expect(hop.via).toEqual("Teleport")
		expect(hop.teleportData.SlotId).toEqual("abc")
		expect(hop.teleportData.Flag).toEqual(true)

		controller:Destroy()
	end)

	it("records an empty data table when none is passed, so a read still reports the hop", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880002)
		controller.requestTeleport(9999, player, nil)

		local hop = controller.expectHop(player, 9999)
		expect(hop).never.toEqual(nil)
		expect(hop.via).toEqual("Teleport")

		controller:Destroy()
	end)

	it("does not record a hop to a place that was never teleported to", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880003)
		controller.requestTeleport(1111, player, {})

		controller.expectHop(player, 1111)
		expect(PlayerMock.readLookup(player, "TeleportService.Teleport", 2222)).toEqual(nil)

		controller:Destroy()
	end)

	it("overwrites a prior hop to the same place with the latest data", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880004)
		controller.requestTeleport(333, player, { SlotId = "first" })
		controller.expectHop(player, 333)
		controller.clearHop(player, 333)
		controller.requestTeleport(333, player, { SlotId = "second" })

		expect(controller.expectHop(player, 333).teleportData.SlotId).toEqual("second")

		controller:Destroy()
	end)

	it("does not come back while the hop is still in flight", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880006)

		local read = controller.requestTeleport(444, player, {})
		controller.expectHop(player, 444)

		expect(read()).toEqual(nil)

		controller:Destroy()
	end)

	it("comes back false with the reason once the teleport has failed", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880007)

		local read = controller.requestTeleport(555, player, {})
		controller.expectHop(player, 555)
		controller.report(player, 555, Enum.TeleportResult.Unauthorized, "not allowed")

		local ok, err = read()
		expect(ok).toEqual(false)
		expect(err).toContain("Unauthorized")

		controller:Destroy()
	end)

	it("errors on a non-number placeId", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(880005)
		expect(function()
			TeleportServiceUtils.teleport("nope" :: any, player, {})
		end).toThrow()

		controller:Destroy()
	end)

	it("errors when given no player", function()
		local controller = setup()
		controller.pretendClient()

		expect(function()
			TeleportServiceUtils.teleport(123, nil :: any, {})
		end).toThrow()

		controller:Destroy()
	end)
end)

describe("TeleportServiceUtils.teleportToPlaceInstance", function()
	it("records via, instanceId, spawnName and data on a mock", function()
		local controller = setup()

		local player = controller.newMock(881001)
		TeleportServiceUtils.teleportToPlaceInstance(500, "job-9", player, "SpawnA", { SlotId = "x" })

		local hop = PlayerMock.readLookup(player, "TeleportService.Teleport", 500)
		expect(hop.via).toEqual("TeleportToPlaceInstance")
		expect(hop.instanceId).toEqual("job-9")
		expect(hop.spawnName).toEqual("SpawnA")
		expect(hop.teleportData.SlotId).toEqual("x")

		controller:Destroy()
	end)

	it("errors on a non-string instanceId", function()
		local controller = setup()

		local player = controller.newMock(881002)
		expect(function()
			TeleportServiceUtils.teleportToPlaceInstance(500, 123 :: any, player)
		end).toThrow()

		controller:Destroy()
	end)
end)

describe("TeleportServiceUtils.teleportAsync", function()
	it("records each mock in the batch with the options' teleport data, skipping the engine", function()
		local controller = setup()

		local a = controller.newMock(882001)
		local b = controller.newMock(882002)
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({ SlotId = "shared" })

		local result = TeleportServiceUtils.teleportAsync(600, { a, b }, options)

		expect(result).toEqual(nil)
		expect(PlayerMock.readLookup(a, "TeleportService.Teleport", 600).via).toEqual("TeleportAsync")
		expect(PlayerMock.readLookup(a, "TeleportService.Teleport", 600).teleportData.SlotId).toEqual("shared")
		expect(PlayerMock.readLookup(b, "TeleportService.Teleport", 600).teleportData.SlotId).toEqual("shared")

		controller:Destroy()
	end)

	it("records a mock even when no options are passed", function()
		local controller = setup()

		local player = controller.newMock(882003)
		TeleportServiceUtils.teleportAsync(601, { player }, nil)

		expect(PlayerMock.readLookup(player, "TeleportService.Teleport", 601).via).toEqual("TeleportAsync")

		controller:Destroy()
	end)

	it("errors on non-table players", function()
		expect(function()
			TeleportServiceUtils.teleportAsync(600, "nope" :: any, nil)
		end).toThrow()
	end)

	it("errors on options that are not a TeleportOptions", function()
		local controller = setup()

		local player = controller.newMock(882004)
		expect(function()
			TeleportServiceUtils.teleportAsync(600, { player }, Instance.new("Folder") :: any)
		end).toThrow()

		controller:Destroy()
	end)
end)

describe("TeleportServiceUtils.promiseTeleportServerOnce", function()
	it("is mock-aware: records mocks and resolves nil for an all-mock batch", function()
		local controller = setup()

		local player = controller.newMock(883001)
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({ SlotId = "z" })

		local result =
			PromiseTestUtils.awaitFulfilled(TeleportServiceUtils.promiseTeleportServerOnce(700, { player }, options))

		expect(result).toEqual(nil)
		local hop = PlayerMock.readLookup(player, "TeleportService.Teleport", 700)
		expect(hop.via).toEqual("TeleportAsync")
		expect(hop.teleportData.SlotId).toEqual("z")

		controller:Destroy()
	end)
end)

describe("TeleportServiceUtils.promiseTeleportClientOnce", function()
	it("teleports on the spot, carrying the teleport data", function()
		local controller = setup()

		local player = controller.newMock(886001)

		TeleportServiceUtils.promiseTeleportClientOnce(820, player, { SlotId = "abc" })

		local hop = controller.readHop(player, 820)
		expect(hop.via).toEqual("Teleport")
		expect(hop.teleportData.SlotId).toEqual("abc")

		controller:Destroy()
	end)

	it("stays pending, because a teleport that works ends with the player gone", function()
		local controller = setup()

		local player = controller.newMock(886002)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(821, player)

		StepUtils.deferWait()
		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("rejects with the whole report, so a caller decides on the result", function()
		local controller = setup()

		local player = controller.newMock(886003)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(822, player)
		controller.report(player, 822, Enum.TeleportResult.Unauthorized, "not allowed")

		local outcome, rejected = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(rejected.result).toEqual(Enum.TeleportResult.Unauthorized)
		expect(rejected.message).toEqual("not allowed")
		expect(rejected.placeId).toEqual(822)

		controller:Destroy()
	end)

	it("renders its report as text, for a consumer that only wants a message", function()
		local controller = setup()

		local player = controller.newMock(886004)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(823, player)
		controller.report(player, 823, Enum.TeleportResult.GameFull, "server full")

		local _, rejected = PromiseTestUtils.awaitOutcome(promise)
		expect(tostring(rejected)).toContain("823")
		expect(tostring(rejected)).toContain("GameFull")
		expect(tostring(rejected)).toContain("server full")

		controller:Destroy()
	end)

	it("asks exactly once, whatever the engine reports back", function()
		local controller = setup()

		for _, result in ALL_RESULTS do
			local player = controller.newMock(886100 + result.Value)

			local promise = TeleportServiceUtils.promiseTeleportClientOnce(824, player)
			expect(controller.readHop(player, 824)).never.toEqual(nil)

			controller.clearHop(player, 824)
			controller.report(player, 824, result, "whatever the engine says")

			-- The request is out and Roblox cannot take it back, so nothing this reports may produce a
			-- second one. Retrying is the caller's decision, made only after this has rejected.
			expect({ result = result.Name, secondHop = controller.readHop(player, 824) }).toEqual({
				result = result.Name,
				secondHop = nil,
			})

			promise:Destroy()
		end

		controller:Destroy()
	end)

	it("stays pending while the engine says the hop is underway", function()
		local controller = setup()

		for _, result in IN_FLIGHT do
			local player = controller.newMock(886200 + result.Value)

			local promise = TeleportServiceUtils.promiseTeleportClientOnce(825, player)
			controller.report(player, 825, result, "still going")
			StepUtils.deferWait()

			expect({ result = result.Name, pending = promise:IsPending() }).toEqual({
				result = result.Name,
				pending = true,
			})

			promise:Destroy()
		end

		controller:Destroy()
	end)

	it("reports a raised call as a Failure, so every rejection is a report", function()
		local controller = setup()

		local player = controller.newUnmockedPlayer()

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(826, player)

		local outcome, rejected = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(rejected.result).toEqual(Enum.TeleportResult.Failure)
		expect(rejected.placeId).toEqual(826)

		controller:Destroy()
	end)

	it("ignores a report aimed at another player's teleport", function()
		local controller = setup()

		local player = controller.newMock(886005)
		local other = controller.newMock(886006)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(827, player)
		controller.report(other, 827, Enum.TeleportResult.GameFull, "someone else's problem")
		StepUtils.deferWait()

		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("ignores a report about a hop to a different place", function()
		local controller = setup()

		local player = controller.newMock(886007)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(828, player)
		controller.report(player, 999, Enum.TeleportResult.GameFull, "a different destination")
		StepUtils.deferWait()

		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("rejects with nothing when cancelled, so a caller can tell teardown from a refusal", function()
		local controller = setup()

		local player = controller.newMock(886008)

		local outcome, err = "pending", nil :: any
		local promise = TeleportServiceUtils.promiseTeleportClientOnce(829, player)
		promise:Then(function()
			outcome = "resolved"
		end, function(...)
			outcome, err = "rejected", ...
		end)

		promise:Destroy()

		expect(outcome).toEqual("rejected")
		expect(err).toEqual(nil)

		controller:Destroy()
	end)

	it("stops listening once cancelled, so a later report cannot settle it", function()
		local controller = setup()

		local player = controller.newMock(886009)

		local promise = TeleportServiceUtils.promiseTeleportClientOnce(830, player)
		promise:Destroy()

		expect(function()
			controller.report(player, 830, Enum.TeleportResult.GameFull, "too late")
		end).never.toThrow()

		controller:Destroy()
	end)

	it("errors on a bad placeId, player, or teleport data", function()
		local controller = setup()

		local player = controller.newMock(886010)

		expect(function()
			TeleportServiceUtils.promiseTeleportClientOnce("nope" :: any, player)
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClientOnce(831, nil :: any)
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClientOnce(831, player, "nope" :: any)
		end).toThrow()

		controller:Destroy()
	end)

	it("refuses to teleport anyone but the local player", function()
		local controller = setup()

		local localPlayer = controller.newMock(886011)
		local someoneElse = controller.newMock(886012);
		(localPlayer :: any).Parent = Workspace
		local restoreLocalPlayer = PlayerMock.setMockedLocalPlayer(localPlayer)

		expect(function()
			TeleportServiceUtils.promiseTeleportClientOnce(832, someoneElse)
		end).toThrow()

		-- ...and still sends the one player it may.
		local promise = TeleportServiceUtils.promiseTeleportClientOnce(832, localPlayer)
		expect(controller.readHop(localPlayer, 832).via).toEqual("Teleport")

		promise:Destroy()
		restoreLocalPlayer()

		controller:Destroy()
	end)
end)

describe("TeleportServiceUtils.promiseTeleport (server)", function()
	it("sends the batch through TeleportAsync, resolving with the engine's result", function()
		local controller = setup()

		local player = controller.newMock(887001)
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData({ SlotId = "batched" })

		local result = PromiseTestUtils.awaitFulfilled(TeleportServiceUtils.promiseTeleport(840, { player }, options))

		expect(result).toEqual(nil)
		expect(controller.readHop(player, 840).via).toEqual("TeleportAsync")
		expect(controller.readHop(player, 840).teleportData.SlotId).toEqual("batched")

		controller:Destroy()
	end)

	it("takes a config instead of options, building the options the batch needs", function()
		local controller = setup()

		local player = controller.newMock(887002)

		PromiseTestUtils.awaitFulfilled(
			TeleportServiceUtils.promiseTeleport(841, { player }, { teleportData = { SlotId = "from-config" } })
		)

		expect(controller.readHop(player, 841).via).toEqual("TeleportAsync")
		expect(controller.readHop(player, 841).teleportData.SlotId).toEqual("from-config")

		controller:Destroy()
	end)

	it("retries a throwing request, then rejects once the attempts are spent", function()
		local controller = setup()

		local player = controller.newUnmockedPlayer()

		local promise = TeleportServiceUtils.promiseTeleport(842, { player }, {
			maxAttempts = 3,
			retryWait = 0,
			printWarning = false,
		})

		local outcome, err = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(err).toContain("3 times")

		controller:Destroy()
	end)

	-- The engine accepts the request and refuses it a moment later, which is what a paid-access
	-- destination does. Without a grace window that refusal reaches nobody: the promise has already
	-- resolved, so whatever was waiting on the hop waits forever.
	describe("initFailedGraceSeconds", function()
		it("rejects with a refusal raised after the request was accepted", function()
			local controller = setup()

			local player = controller.newMock(887010)

			local promise = TeleportServiceUtils.promiseTeleport(844, { player }, {
				maxAttempts = 1,
				retryWait = 0,
				printWarning = false,
				initFailedGraceSeconds = 5,
			})

			controller.expectHop(player, 844)
			controller.report(player, 844, Enum.TeleportResult.Unauthorized, "buy the game")

			local outcome, err = PromiseTestUtils.awaitOutcome(promise)
			expect(outcome).toEqual("rejected")
			expect(err.result).toEqual(Enum.TeleportResult.Unauthorized)
			expect(tostring(err)).toContain("buy the game")

			controller:Destroy()
		end)

		it("resolves once the window passes quietly, the hop being underway", function()
			local controller = setup()

			local player = controller.newMock(887011)

			local promise = TeleportServiceUtils.promiseTeleport(845, { player }, {
				maxAttempts = 1,
				retryWait = 0,
				initFailedGraceSeconds = 0.2,
			})

			local result = PromiseTestUtils.awaitFulfilled(promise, 5)
			-- Nil is what an all-mock batch resolves with: no engine call was made to return a result.
			expect(result).toEqual(nil)

			controller:Destroy()
		end)

		it("ignores a report that means the hop is still running", function()
			local controller = setup()

			local player = controller.newMock(887012)

			local promise = TeleportServiceUtils.promiseTeleport(846, { player }, {
				maxAttempts = 1,
				retryWait = 0,
				initFailedGraceSeconds = 0.4,
			})

			controller.expectHop(player, 846)
			controller.report(player, 846, Enum.TeleportResult.Success, "on your way")

			PromiseTestUtils.awaitFulfilled(promise)

			controller:Destroy()
		end)

		it("spends an attempt on a refusal worth retrying", function()
			local controller = setup()

			controller.useFakeTimers()

			local player = controller.newMock(887013)
			local attempts = 0

			local promise = TeleportServiceUtils.promiseTeleport(847, { player }, {
				maxAttempts = 2,
				retryWait = 0,
				printWarning = false,
				initFailedGraceSeconds = 5,
			})

			-- Each attempt writes its own hop record; clearing it is how the next one becomes visible.
			for _ = 1, 2 do
				jest.advanceTimersByTime(1)
				controller.expectHop(player, 847)
				attempts += 1
				controller.clearHop(player, 847)
				controller.report(player, 847, Enum.TeleportResult.GameFull, `full {attempts}`)
			end

			local outcome = PromiseTestUtils.awaitOutcome(promise)
			expect(outcome).toEqual("rejected")
			expect(attempts).toEqual(2)

			controller:Destroy()
		end)

		it("resolves on acceptance without a window, as every server call did before", function()
			local controller = setup()

			local player = controller.newMock(887014)

			local promise = TeleportServiceUtils.promiseTeleport(848, { player }, { maxAttempts = 1, retryWait = 0 })

			PromiseTestUtils.awaitFulfilled(promise)

			-- Reported afterwards and unheard, which is the behaviour a caller opts out of by leaving the
			-- window unset rather than something this test wants.
			controller.report(player, 848, Enum.TeleportResult.Unauthorized, "too late to matter")
			StepUtils.deferWait()

			expect(promise:IsFulfilled()).toEqual(true)

			controller:Destroy()
		end)
	end)
end)

describe("TeleportServiceUtils.promiseTeleportClient", function()
	it("is a transparent shell: promiseTeleport reaches the same client request", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(887101)

		local promise = TeleportServiceUtils.promiseTeleport(843, player, { teleportData = { SlotId = "direct" } })

		local hop = controller.readHop(player, 843)
		expect(hop.via).toEqual("Teleport")
		expect(hop.teleportData.SlotId).toEqual("direct")

		promise:Destroy()

		controller:Destroy()
	end)

	it("teleports on the spot, carrying the config's teleport data", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885001)

		TeleportServiceUtils.promiseTeleportClient(800, player, { teleportData = { SlotId = "abc" } })

		local hop = controller.readHop(player, 800)
		expect(hop.via).toEqual("Teleport")
		expect(hop.teleportData.SlotId).toEqual("abc")

		controller:Destroy()
	end)

	it("teleports with no data at all when no config is given", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885002)

		TeleportServiceUtils.promiseTeleportClient(801, player)

		expect(controller.readHop(player, 801).via).toEqual("Teleport")

		controller:Destroy()
	end)

	it("stays pending, because a teleport that works ends with the player gone", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885003)

		local promise = TeleportServiceUtils.promiseTeleportClient(802, player)

		StepUtils.deferWait()
		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("teleports again after the engine refuses, carrying the same data", function()
		local controller = setup()
		controller.pretendClient()

		controller.useFakeTimers()

		local player = controller.newMock(885004)

		local promise = TeleportServiceUtils.promiseTeleportClient(803, player, {
			teleportData = { SlotId = "retry-me" },
			retryWait = 0,
		})

		controller.clearHop(player, 803)
		controller.refuse(player, 803, "server full")

		jest.advanceTimersByTime(1)
		expect(controller.expectHop(player, 803).teleportData.SlotId).toEqual("retry-me")
		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("keeps retrying until the attempts are spent, then rejects naming the last refusal", function()
		local controller = setup()
		controller.pretendClient()

		controller.useFakeTimers()

		local player = controller.newMock(885005)

		local promise = TeleportServiceUtils.promiseTeleportClient(804, player, { maxAttempts = 3, retryWait = 0 })

		controller.refuse(player, 804, "refusal 1")
		controller.clearHop(player, 804)
		jest.advanceTimersByTime(1)
		controller.expectHop(player, 804)
		controller.refuse(player, 804, "refusal 2")
		controller.clearHop(player, 804)
		jest.advanceTimersByTime(1)
		controller.expectHop(player, 804)
		controller.refuse(player, 804, "refusal 3")

		local outcome, err = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(err).toContain("refusal 3")
		expect(err).toContain("3 times")
		expect(err).toContain("804")

		controller:Destroy()
	end)

	it("gives up on the first refusal when the config allows a single attempt", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885006)

		local promise = TeleportServiceUtils.promiseTeleportClient(805, player, { maxAttempts = 1, retryWait = 0 })

		controller.clearHop(player, 805)
		controller.refuse(player, 805, "nope")

		local outcome = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(controller.readHop(player, 805)).toEqual(nil)

		controller:Destroy()
	end)

	it("waits the configured backoff before trying again", function()
		local controller = setup()
		controller.pretendClient()

		controller.useFakeTimers()

		local player = controller.newMock(885007)

		local promise = TeleportServiceUtils.promiseTeleportClient(806, player, { retryWait = 0.5 })

		controller.clearHop(player, 806)
		controller.refuse(player, 806, "not yet")

		jest.advanceTimersByTime(100)
		expect(controller.readHop(player, 806)).toEqual(nil)

		jest.runOnlyPendingTimers()
		expect(controller.readHop(player, 806).via).toEqual("Teleport")

		promise:Destroy()

		controller:Destroy()
	end)

	it("ignores a refusal aimed at another player's teleport", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885008)
		local other = controller.newMock(885009)

		local promise = TeleportServiceUtils.promiseTeleportClient(807, player, { maxAttempts = 1, retryWait = 0 })

		controller.clearHop(player, 807)
		controller.refuse(other, 807, "someone else's problem")
		StepUtils.deferWait()

		expect(promise:IsPending()).toEqual(true)
		expect(controller.readHop(player, 807)).toEqual(nil)

		promise:Destroy()

		controller:Destroy()
	end)

	it("ignores a refusal of a hop to a different place", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885010)

		local promise = TeleportServiceUtils.promiseTeleportClient(808, player, { maxAttempts = 1, retryWait = 0 })

		controller.refuse(player, 999, "a different destination")
		StepUtils.deferWait()

		expect(promise:IsPending()).toEqual(true)

		promise:Destroy()

		controller:Destroy()
	end)

	it("rejects with nothing when cancelled, so a caller can tell teardown from a failure", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885011)

		local outcome, err = "pending", nil :: any
		local promise = TeleportServiceUtils.promiseTeleportClient(809, player)
		promise:Then(function()
			outcome = "resolved"
		end, function(...)
			outcome, err = "rejected", ...
		end)

		promise:Destroy()

		expect(outcome).toEqual("rejected")
		expect(err).toEqual(nil)

		controller:Destroy()
	end)

	it("stops retrying once cancelled, including a backoff already counting down", function()
		local controller = setup()
		controller.pretendClient()

		controller.useFakeTimers()

		local player = controller.newMock(885012)

		local promise = TeleportServiceUtils.promiseTeleportClient(810, player, { retryWait = 0.1 })

		controller.refuse(player, 810, "will retry")
		promise:Destroy()
		controller.clearHop(player, 810)

		-- Well past the backoff.
		jest.advanceTimersByTime(300)
		expect(controller.readHop(player, 810)).toEqual(nil)

		controller:Destroy()
	end)

	it("ignores a refusal that lands after it has already given up", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885013)

		local promise = TeleportServiceUtils.promiseTeleportClient(811, player, { maxAttempts = 1, retryWait = 0 })

		controller.refuse(player, 811, "first")
		local outcome = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")

		controller.clearHop(player, 811)
		controller.refuse(player, 811, "second")

		expect(controller.readHop(player, 811)).toEqual(nil)

		controller:Destroy()
	end)

	it("rejects when the engine raises instead of refusing through the event", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newUnmockedPlayer()

		local promise
		expect(function()
			promise = TeleportServiceUtils.promiseTeleportClient(813, player, { maxAttempts = 1, retryWait = 0 })
		end).never.toThrow()

		local outcome, err = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(err).toContain("813")
		expect(err).toContain("1 times")

		controller:Destroy()
	end)

	it("retries a raised refusal like any other, then rejects once the attempts are spent", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newUnmockedPlayer()

		local promise = TeleportServiceUtils.promiseTeleportClient(814, player, { maxAttempts = 3, retryWait = 0 })

		local outcome, err = PromiseTestUtils.awaitOutcome(promise)
		expect(outcome).toEqual("rejected")
		expect(err).toContain("3 times")

		controller:Destroy()
	end)

	it("gives up the moment a refusal will only repeat, without spending the budget", function()
		local controller = setup()
		controller.pretendClient()

		for _, result in TERMINAL do
			local player = controller.newMock(886300 + result.Value)

			local promise = TeleportServiceUtils.promiseTeleportClient(815, player, {
				maxAttempts = 5,
				retryWait = 0,
				printWarning = false,
			})

			controller.clearHop(player, 815)
			controller.report(player, 815, result, "will not change")

			local outcome, rejected = PromiseTestUtils.awaitOutcome(promise)

			-- Rejected with the report itself rather than the retry wrapper's summary: nothing was
			-- retried, so there is nothing to summarize, and the caller still has the result.
			expect({
				result = result.Name,
				outcome = outcome,
				rejectedResult = rejected.result,
				secondHop = controller.readHop(player, 815),
			}).toEqual({
				result = result.Name,
				outcome = "rejected",
				rejectedResult = result,
				secondHop = nil,
			})
		end

		controller:Destroy()
	end)

	it("never asks again while the engine says the hop is underway", function()
		local controller = setup()
		controller.pretendClient()
		controller.useFakeTimers()

		for _, result in IN_FLIGHT do
			local player = controller.newMock(886400 + result.Value)

			local promise = TeleportServiceUtils.promiseTeleportClient(816, player, { retryWait = 0 })

			controller.clearHop(player, 816)
			controller.report(player, 816, result, "still going")

			jest.advanceTimersByTime(100)
			expect({
				result = result.Name,
				secondHop = controller.readHop(player, 816),
				settled = promise:IsPending() == false,
			}).toEqual({
				result = result.Name,
				secondHop = nil,
				settled = false,
			})

			promise:Destroy()
		end

		controller:Destroy()
	end)

	it("holds one request at a time: the next only goes out after the last has rejected", function()
		local controller = setup()
		controller.pretendClient()

		controller.useFakeTimers()

		local player = controller.newMock(886500)

		local promise = TeleportServiceUtils.promiseTeleportClient(817, player, {
			maxAttempts = 3,
			retryWait = 0.3,
			printWarning = false,
		})

		controller.clearHop(player, 817)
		controller.refuse(player, 817, "attempt 1 refused")

		-- The refusal is in and the backoff is running, so for that whole window no request exists.
		jest.advanceTimersByTime(100)
		expect(controller.readHop(player, 817)).toEqual(nil)

		jest.runOnlyPendingTimers()
		expect(controller.readHop(player, 817).via).toEqual("Teleport")

		promise:Destroy()

		controller:Destroy()
	end)

	it("errors on a bad placeId, player, or config", function()
		local controller = setup()
		controller.pretendClient()

		local player = controller.newMock(885014)

		expect(function()
			TeleportServiceUtils.promiseTeleportClient("nope" :: any, player)
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClient(812, nil :: any)
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClient(812, player, "nope" :: any)
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClient(812, player, { maxAttempts = 0 })
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClient(812, player, { retryWait = -1 })
		end).toThrow()
		expect(function()
			TeleportServiceUtils.promiseTeleportClient(812, player, { teleportData = "nope" :: any })
		end).toThrow()

		controller:Destroy()
	end)
end)

-- The record JSON round-trips its teleport data, exactly as a real teleport serializes it. The
-- fragile part is the per-player map's numeric-string keys.
describe("TeleportServiceUtils teleport data (consumer envelope round-trip)", function()
	it("recovers the arriving player's merged slice from a recorded envelope", function()
		local controller = setup()

		local userId = 884001
		local player = controller.newMock(userId)

		local envelope = TeleportDataEnvelopeUtils.build(
			{ WorldIndex = 3, Reason = "journey" },
			{ [tostring(userId)] = { SlotId = "abc-123", Ephemeral = true, Trace = { Origin = "hub", Depth = 2 } } }
		)
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData(envelope)

		TeleportServiceUtils.teleportAsync(4242, { player }, options)

		local recorded = PlayerMock.readLookup(player, "TeleportService.Teleport", 4242)
		expect(TeleportDataEnvelopeUtils.readSlice(recorded.teleportData, userId)).toEqual({
			WorldIndex = 3,
			Reason = "journey",
			SlotId = "abc-123",
			Ephemeral = true,
			Trace = { Origin = "hub", Depth = 2 },
		})

		controller:Destroy()
	end)

	it("keeps per-player slices distinct after the record's JSON round-trip", function()
		local controller = setup()

		local a = controller.newMock(884101)
		local b = controller.newMock(884102)

		local envelope = TeleportDataEnvelopeUtils.build(nil, {
			["884101"] = { SlotId = "for-a" },
			["884102"] = { SlotId = "for-b" },
		})
		local options = Instance.new("TeleportOptions")
		options:SetTeleportData(envelope)

		TeleportServiceUtils.teleportAsync(4243, { a, b }, options)

		local dataA = PlayerMock.readLookup(a, "TeleportService.Teleport", 4243).teleportData
		local dataB = PlayerMock.readLookup(b, "TeleportService.Teleport", 4243).teleportData
		expect(TeleportDataEnvelopeUtils.readSlice(dataA, 884101)).toEqual({ SlotId = "for-a" })
		expect(TeleportDataEnvelopeUtils.readSlice(dataB, 884102)).toEqual({ SlotId = "for-b" })

		controller:Destroy()
	end)
end)
