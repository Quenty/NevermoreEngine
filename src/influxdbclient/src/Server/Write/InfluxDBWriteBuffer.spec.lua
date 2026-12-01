--!strict
--[[
	@class InfluxDBWriteBuffer.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local InfluxDBWriteBuffer = require("InfluxDBWriteBuffer")
local InfluxDBWriteOptionUtils = require("InfluxDBWriteOptionUtils")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local maid = Maid.new()

	local controller = {
		maid = maid,
		newRecordingBuffer = function(
			options: InfluxDBWriteOptionUtils.InfluxDBWriteOptions
		): (InfluxDBWriteBuffer.InfluxDBWriteBuffer, { { string } })
			local flushes: { { string } } = {}
			local buffer = maid:Add(InfluxDBWriteBuffer.new(options, function(entries)
				table.insert(flushes, entries)
				return Promise.resolved()
			end))

			return buffer, flushes
		end,
		-- A large flush interval keeps the time-based flush from firing during a test.
		options = function(overrides: { [string]: number }): InfluxDBWriteOptionUtils.InfluxDBWriteOptions
			return InfluxDBWriteOptionUtils.createWriteOptions({
				batchSize = overrides.batchSize or 1000,
				maxBatchBytes = overrides.maxBatchBytes or 50_000_000,
				flushIntervalSeconds = overrides.flushIntervalSeconds or 9999,
			})
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("InfluxDBWriteBuffer.Add", function()
	it("should not flush before the batch size is reached", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ batchSize = 3 }))

		buffer:Add("a")
		buffer:Add("b")

		expect(#flushes).toEqual(0)

		controller:Destroy()
	end)

	it("should flush once the batch size is reached", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ batchSize = 2 }))

		buffer:Add("a")
		buffer:Add("b")

		expect(#flushes).toEqual(1)
		expect(flushes[1]).toEqual({ "a", "b" })

		controller:Destroy()
	end)

	it("should preserve entry order across a flush", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ batchSize = 3 }))

		buffer:Add("first")
		buffer:Add("second")
		buffer:Add("third")

		expect(flushes[1]).toEqual({ "first", "second", "third" })

		controller:Destroy()
	end)

	it("should reset after a flush so a later flush is empty", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ batchSize = 2 }))

		buffer:Add("a")
		buffer:Add("b")
		expect(#flushes).toEqual(1)

		expect(PromiseTestUtils.awaitSettled(buffer:PromiseFlush())).toEqual(true)
		expect(#flushes).toEqual(1)

		controller:Destroy()
	end)

	it("should flush when the byte ceiling is exceeded", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ maxBatchBytes = 10 }))

		buffer:Add("abcdefghijkl")

		expect(#flushes).toEqual(1)
		expect(flushes[1]).toEqual({ "abcdefghijkl" })

		controller:Destroy()
	end)

	it("should throw on a non-string entry", function()
		local controller = setup()
		local buffer = controller.newRecordingBuffer(controller.options({}))

		expect(function()
			buffer:Add(5 :: any)
		end).toThrow("Bad entry")

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteBuffer.PromiseFlush", function()
	it("should flush pending entries below the batch size", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({ batchSize = 100 }))

		buffer:Add("a")
		buffer:Add("b")
		expect(#flushes).toEqual(0)

		expect(PromiseTestUtils.awaitSettled(buffer:PromiseFlush())).toEqual(true)
		expect(flushes[1]).toEqual({ "a", "b" })

		controller:Destroy()
	end)

	it("should resolve without calling the handler when empty", function()
		local controller = setup()
		local buffer, flushes = controller.newRecordingBuffer(controller.options({}))

		expect(PromiseTestUtils.awaitSettled(buffer:PromiseFlush())).toEqual(true)
		expect(#flushes).toEqual(0)

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteBuffer.new", function()
	it("should throw without a flush handler", function()
		expect(function()
			InfluxDBWriteBuffer.new(InfluxDBWriteOptionUtils.getDefaultOptions(), nil :: any)
		end).toThrow("No promiseHandleFlush")
	end)
end)
