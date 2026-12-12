--!strict
--[[
	@class QueryLogsAction.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local QueryLogsAction = require("QueryLogsAction")
local StudioBridgeRegistryTestUtils = require("StudioBridgeRegistryTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup(entries: { { level: string, body: string } }): any
	local logEntries = {}
	for index, entry in entries do
		table.insert(logEntries, { level = entry.level, body = entry.body, timestamp = index })
	end

	local host = StudioBridgeRegistryTestUtils.setup({
		getLogs = function()
			return { entries = table.clone(logEntries), total = #logEntries, bufferCapacity = 100 }
		end,
	})
	QueryLogsAction.register(host.registry)

	return {
		query = function(payload: { [string]: any }): any
			local response = host.invoke("queryLogs", payload)
			assert(response, "No response")
			return response
		end,
	}
end

local function getBodies(response: any): { string }
	local bodies = {}
	for _, entry in response.payload.entries do
		table.insert(bodies, entry.body)
	end
	return bodies
end

local MIXED_ENTRIES = {
	{ level = "Print", body = "one" },
	{ level = "Warning", body = "two" },
	{ level = "Error", body = "three" },
	{ level = "Print", body = "[StudioBridge] internal" },
	{ level = "Print", body = "four" },
}

describe("queryLogs", function()
	it("should leave out entries logged before since, then apply count", function()
		local controller = setup(MIXED_ENTRIES)

		local response = controller.query({ since = 2, count = 2, direction = "head" })

		expect(getBodies(response)).toEqual({ "two", "three" })
	end)

	it("should group repeats before applying count", function()
		local controller = setup({
			{ level = "Print", body = "start" },
			{ level = "Print", body = "tick" },
			{ level = "Print", body = "tick" },
			{ level = "Print", body = "tick" },
			{ level = "Warning", body = "tick" },
		})

		local response = controller.query({ groupRepeats = true, count = 2 })

		expect(response.payload.entries).toEqual({
			{ level = "Print", body = "tick", timestamp = 2, repeats = 3, lastTimestamp = 4 },
			{ level = "Warning", body = "tick", timestamp = 5 },
		})
	end)

	it("should answer logsResult with the buffer's total and capacity", function()
		local controller = setup(MIXED_ENTRIES)

		local response = controller.query({})

		expect(response.type).toEqual("logsResult")
		expect(response.payload.total).toEqual(5)
		expect(response.payload.bufferCapacity).toEqual(100)
	end)

	it("should return the newest entries by default, oldest first", function()
		local controller = setup(MIXED_ENTRIES)

		expect(getBodies(controller.query({ count = 2 }))).toEqual({ "three", "four" })
	end)

	it("should return the oldest entries for head", function()
		local controller = setup(MIXED_ENTRIES)

		expect(getBodies(controller.query({ direction = "head", count = 2 }))).toEqual({ "one", "two" })
	end)

	it("should keep only the requested levels", function()
		local controller = setup(MIXED_ENTRIES)

		expect(getBodies(controller.query({ levels = { "Warning", "Error" } }))).toEqual({ "two", "three" })
	end)

	it("should leave out [StudioBridge] messages unless asked", function()
		local controller = setup(MIXED_ENTRIES)

		expect(getBodies(controller.query({}))).toEqual({ "one", "two", "three", "four" })
		expect(getBodies(controller.query({ includeInternal = true }))).toEqual({
			"one",
			"two",
			"three",
			"[StudioBridge] internal",
			"four",
		})
	end)

	it("should count after filtering", function()
		local controller = setup(MIXED_ENTRIES)

		expect(getBodies(controller.query({ levels = { "Print" }, count = 1 }))).toEqual({ "four" })
	end)

	it("should return no entries for an empty buffer", function()
		local controller = setup({})

		local response = controller.query({})

		expect(response.payload.entries).toEqual({})
		expect(response.payload.total).toEqual(0)
	end)
end)
