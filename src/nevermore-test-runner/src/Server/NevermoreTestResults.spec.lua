--!strict
--[[
	@class NevermoreTestResults.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local NevermoreTestResults = require("NevermoreTestResults")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local controller
	controller = {
		newAggregatedResult = function(overrides: { [string]: any }?): { [string]: any }
			local result: { [string]: any } = {
				numTotalTests = 311,
				numPassedTests = 311,
				numFailedTests = 0,
				numPendingTests = 0,
				numTodoTests = 0,
				numTotalTestSuites = 19,
				numPassedTestSuites = 19,
				numFailedTestSuites = 0,
				numRuntimeErrorTestSuites = 0,
				wasInterrupted = false,
				snapshot = { failure = false },
				testResults = {},
				-- jest-lua sets this to the *failure* condition, not to success
				-- (TestScheduler.lua:434). A passing run therefore carries `false`.
				success = false,
			}

			if overrides then
				for key, value in overrides do
					result[key] = value
				end
			end

			return result
		end,
		newRunCLIResolution = function(result: { [string]: any }): { [string]: any }
			return { globalConfig = {}, results = result }
		end,
		newUnreadableCaseList = function(): { { description: string, value: any } }
			local missingFailedTests = controller.newAggregatedResult()
			missingFailedTests.numFailedTests = nil

			local renamedFailedTests = controller.newAggregatedResult()
			renamedFailedTests.numFailedTests = nil
			renamedFailedTests.numFailingTests = 0

			-- A list of pairs, not a map: `["nil"] = nil` stores no entry at all, so a
			-- map would drop the nil case silently.
			return {
				{ description = "the wrapper alone", value = { globalConfig = {} } },
				{ description = "nil", value = nil },
				{ description = "a string", value = "done" },
				{ description = "a table with no counts", value = { success = true } },
				{ description = "a result missing numFailedTests", value = missingFailedTests },
				{ description = "a result whose numFailedTests was renamed", value = renamedFailedTests },
			}
		end,
	}

	return controller
end

describe("NevermoreTestResults.fromJest", function()
	it("passes a run where nothing failed", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(controller.newAggregatedResult()))

		expect(results.success).toBe(true)
		expect(results.error).toBeNil()
	end)

	it("reads the counts off the inner result", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(controller.newAggregatedResult()))

		expect(results.passed).toBe(311)
		expect(results.total).toBe(311)
		expect(results.suitesTotal).toBe(19)
		expect(results.ranJest).toBe(true)
		expect(results.format).toBe(NevermoreTestResults.FORMAT)
	end)

	it("accepts a bare AggregatedResult too", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(controller.newAggregatedResult())

		expect(results.success).toBe(true)
		expect(results.passed).toBe(311)
	end)

	it("fails a run with failed tests and names both causes", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(controller.newAggregatedResult({
			numTotalTests = 311,
			numPassedTests = 309,
			numFailedTests = 2,
			numFailedTestSuites = 1,
			numPassedTestSuites = 18,
		})))

		expect(results.success).toBe(false)
		expect(results.failed).toBe(2)
		expect(results.error).toBe("[NevermoreTestRunner] 2 test(s) failed, 1 test suite(s) failed")
	end)

	it("does not double-count a suite that failed to run", function()
		local controller = setup()

		-- jest-lua increments numRuntimeErrorTestSuites AND numFailedTestSuites
		-- for one broken suite, so adding them reports it as two.
		local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(controller.newAggregatedResult({
			numTotalTests = 0,
			numPassedTests = 0,
			numTotalTestSuites = 1,
			numPassedTestSuites = 0,
			numFailedTestSuites = 1,
			numRuntimeErrorTestSuites = 1,
		})))

		expect(results.success).toBe(false)
		expect(results.suitesFailed).toBe(1)
		expect(results.suitesFailed <= results.suitesTotal).toBe(true)
	end)

	it("fails a run on the runtime-error count alone", function()
		local controller = setup()

		-- A suite both skipped and broken lands in numPendingTestSuites, so
		-- numFailedTestSuites stays 0 and only the runtime-error count sees it.
		local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(controller.newAggregatedResult({
			numTotalTests = 0,
			numPassedTests = 0,
			numTotalTestSuites = 1,
			numPassedTestSuites = 0,
			numRuntimeErrorTestSuites = 1,
		})))

		expect(results.success).toBe(false)
		expect(results.error).toBe("[NevermoreTestRunner] 1 test suite(s) failed to run")
	end)

	it("fails an interrupted run", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(
			controller.newRunCLIResolution(controller.newAggregatedResult({ wasInterrupted = true }))
		)

		expect(results.success).toBe(false)
		expect(results.error).toBe("[NevermoreTestRunner] the run was interrupted")
	end)

	it("fails a run whose snapshot check failed", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(
			controller.newRunCLIResolution(controller.newAggregatedResult({ snapshot = { failure = true } }))
		)

		expect(results.success).toBe(false)
		expect(results.error).toBe("[NevermoreTestRunner] a snapshot check failed")
	end)

	it("never builds a failure reason out of zeros", function()
		local controller = setup()

		local cases = {
			controller.newAggregatedResult({ wasInterrupted = true }),
			controller.newAggregatedResult({ snapshot = { failure = true } }),
			controller.newAggregatedResult({ numRuntimeErrorTestSuites = 1 }),
		}

		for _, case in cases do
			local results = NevermoreTestResults.fromJest(controller.newRunCLIResolution(case))

			local errorMessage = assert(results.error, "Expected a failure reason")
			-- Captured first: string.find returns two values, and expect() takes one.
			local zeroCount = string.find(errorMessage, "0 test", 1, true)

			expect(zeroCount).toBeNil()
		end
	end)
end)

describe("NevermoreTestResults.fromJest failing closed", function()
	it("covers every unreadable shape", function()
		local controller = setup()

		-- #cases would stop at the nil-valued entry, so the count is asserted here
		-- rather than trusted below.
		expect(#controller.newUnreadableCaseList()).toBe(6)
	end)

	it("fails closed on a shape it cannot read, and says why", function()
		local controller = setup()

		local cases = controller.newUnreadableCaseList()

		for index = 1, 6 do
			local results = NevermoreTestResults.fromJest(cases[index].value)

			expect(results.success).toBe(false)
			expect(results.error).never.toBeNil()
		end
	end)

	it("fails closed when the counts do not add up", function()
		local controller = setup()

		local results = NevermoreTestResults.fromJest(
			controller.newRunCLIResolution(controller.newAggregatedResult({ numTotalTests = 311, numPassedTests = 0 }))
		)

		local errorMessage = assert(results.error, "Expected a failure reason")
		local explained = string.find(errorMessage, "do not add up", 1, true)

		expect(results.success).toBe(false)
		expect(explained).never.toBeNil()
	end)
end)

describe("NevermoreTestResults.new / .failed", function()
	it("passes a smoke test that did not run jest", function()
		local smoke = NevermoreTestResults.new(false)

		expect(smoke.success).toBe(true)
		expect(smoke.ranJest).toBe(false)
		expect(smoke.error).toBeNil()
	end)

	it("carries the reason a failed result was given", function()
		local failed = NevermoreTestResults.failed(true, "something broke")

		expect(failed.success).toBe(false)
		expect(failed.error).toBe("[NevermoreTestRunner] something broke")
	end)
end)
