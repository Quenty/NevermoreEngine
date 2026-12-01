--!strict
--[[
	@class InfluxDBWriteAPI.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local InfluxDBPoint = require("InfluxDBPoint")
local InfluxDBRequestHandlerMock = require("InfluxDBRequestHandlerMock")
local InfluxDBWriteAPI = require("InfluxDBWriteAPI")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local Promise = require("Promise")
local PromiseTestUtils = require("PromiseTestUtils")
local SignalTestUtils = require("SignalTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local FIXED_TIMESTAMP = DateTime.fromUnixTimestampMillis(1600000000000)
local POINT_LINE = "temperature value=23.5 1600000000000"

local function setup()
	local maid = Maid.new()

	local controller = {
		maid = maid,
		newPoint = function(): InfluxDBPoint.InfluxDBPoint
			local point = InfluxDBPoint.new("temperature")
			point:SetTimestamp(FIXED_TIMESTAMP)
			point:AddFloatField("value", 23.5)
			return point
		end,
		newAPI = function(
			org: string,
			bucket: string,
			precision: string?,
			requestHandler: InfluxDBWriteAPI.InfluxDBRequestHandler?
		)
			return maid:Add(InfluxDBWriteAPI.new(org, bucket, precision, requestHandler))
		end,
		newConfiguredAPI = function(configOverrides: { [string]: any }?)
			local mock = InfluxDBRequestHandlerMock.new()
			local api = maid:Add(InfluxDBWriteAPI.new("my-org", "my-bucket", nil, mock.Handler))

			local config = {
				url = "https://example.com",
				token = "my-token",
			}
			for key, value in configOverrides or ({} :: { [string]: any }) do
				config[key] = value
			end
			api:SetClientConfig(config)

			return api, mock
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("InfluxDBWriteAPI.new", function()
	it("should default the precision to ms in the write url", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		api:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect((mock:GetLastRequest() :: any).Url).toEqual(
			"https://example.com/api/v2/write?org=my-org&bucket=my-bucket&precision=ms"
		)

		controller:Destroy()
	end)

	it("should use a provided precision in the write url", function()
		local mock = InfluxDBRequestHandlerMock.new()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket", "ns", mock.Handler)
		api:SetClientConfig({ url = "https://example.com", token = "my-token" })
		api:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect((mock:GetLastRequest() :: any).Url).toEqual(
			"https://example.com/api/v2/write?org=my-org&bucket=my-bucket&precision=ns"
		)

		controller:Destroy()
	end)

	it("should throw on a non-string org", function()
		expect(function()
			InfluxDBWriteAPI.new(5 :: any, "my-bucket")
		end).toThrow("Bad org")
	end)

	it("should throw on a non-string bucket", function()
		expect(function()
			InfluxDBWriteAPI.new("my-org", 5 :: any)
		end).toThrow("Bad bucket")
	end)

	it("should throw on a non-string, non-nil precision", function()
		expect(function()
			InfluxDBWriteAPI.new("my-org", "my-bucket", 5 :: any)
		end).toThrow("Bad precision")
	end)

	it("should throw on a non-function, non-nil request handler", function()
		expect(function()
			InfluxDBWriteAPI.new("my-org", "my-bucket", nil, 5 :: any)
		end).toThrow("Bad requestHandler")
	end)
end)

describe("InfluxDBWriteAPI.SetClientConfig", function()
	it("should throw on an invalid config", function()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket")

		expect(function()
			api:SetClientConfig({ url = "https://example.com" } :: any)
		end).toThrow("Bad clientConfig")

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteAPI.SetPrintDebugWriteEnabled", function()
	it("should throw on a non-boolean value", function()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket")

		expect(function()
			api:SetPrintDebugWriteEnabled("yes" :: any)
		end).toThrow("Bad printDebugEnabled")

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteAPI.QueuePoint", function()
	it("should throw on a non-point", function()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket")

		expect(function()
			api:QueuePoint({} :: any)
		end).toThrow("Bad point")

		controller:Destroy()
	end)

	it("should not send a request until flushed", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		api:QueuePoint(controller.newPoint())

		expect(#mock:GetRequests()).toEqual(0)

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteAPI.QueuePoints", function()
	it("should throw on a non-table", function()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket")

		expect(function()
			api:QueuePoints("nope" :: any)
		end).toThrow("Bad points")

		controller:Destroy()
	end)

	it("should throw on a non-point entry in the list", function()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket")

		expect(function()
			api:QueuePoints({ {} :: any })
		end).toThrow("Bad point")

		controller:Destroy()
	end)

	it("should batch every queued point into a single newline-joined body", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		api:QueuePoints({ controller.newPoint(), controller.newPoint() })
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect(#mock:GetRequests()).toEqual(1)
		expect((mock:GetLastRequest() :: any).Body).toEqual(POINT_LINE .. "\n" .. POINT_LINE)

		controller:Destroy()
	end)
end)

describe("InfluxDBWriteAPI.PromiseFlush", function()
	it("should reject with no client configuration when none is set", function()
		local mock = InfluxDBRequestHandlerMock.new()
		local controller = setup()
		local api = controller.newAPI("my-org", "my-bucket", nil, mock.Handler)
		api:QueuePoint(controller.newPoint())

		local outcome, payload = PromiseTestUtils.awaitOutcome(api:PromiseFlush())
		expect(outcome).toEqual("rejected")
		expect(payload).toEqual("No client configuration")
		expect(#mock:GetRequests()).toEqual(0)

		controller:Destroy()
	end)

	it("should send the buffered line protocol as the request body", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		api:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect((mock:GetLastRequest() :: any).Method).toEqual("POST")
		expect((mock:GetLastRequest() :: any).Body).toEqual(POINT_LINE)

		controller:Destroy()
	end)

	it("should send a Token-prefixed authorization header for a string token", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		api:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect((mock:GetLastRequest() :: any).Headers.Authorization).toEqual("Token my-token")

		controller:Destroy()
	end)

	it("should strip a trailing slash from the configured url", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI({ url = "https://example.com/" })
		api:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)

		expect((mock:GetLastRequest() :: any).Url).toEqual(
			"https://example.com/api/v2/write?org=my-org&bucket=my-bucket&precision=ms"
		)

		controller:Destroy()
	end)

	it("should resolve and fire RequestFinished on a successful response", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()

		local response = {
			Success = true,
			StatusCode = 204,
			StatusMessage = "No Content",
			Headers = {},
			Body = "",
		}
		mock:SetResponder(function()
			return Promise.resolved(response)
		end)

		local finished = SignalTestUtils.collectFireList(controller.maid, api.RequestFinished)

		api:QueuePoint(controller.newPoint())
		local outcome = PromiseTestUtils.awaitOutcome(api:PromiseFlush())

		expect(outcome).toEqual("resolved")
		expect(finished).toEqual({ response })

		controller:Destroy()
	end)

	it("should reject with the parsed InfluxDB error when the body is a known error", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		mock:SetResponder(function()
			return Promise.rejected({
				Success = false,
				StatusCode = 401,
				StatusMessage = "Unauthorized",
				Headers = {},
				Body = '{"code":"unauthorized","message":"token required"}',
			})
		end)

		api:QueuePoint(controller.newPoint())

		local outcome, payload = PromiseTestUtils.awaitOutcome(api:PromiseFlush())
		expect(outcome).toEqual("rejected")
		expect(payload.code).toEqual("unauthorized")
		expect(payload.message).toEqual("token required")

		controller:Destroy()
	end)

	it("should reject with a formatted string when the error body is not a known error", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		mock:SetResponder(function()
			return Promise.rejected({
				Success = false,
				StatusCode = 500,
				StatusMessage = "Internal Server Error",
				Headers = {},
				Body = "not json",
			})
		end)

		api:QueuePoint(controller.newPoint())

		local outcome, payload = PromiseTestUtils.awaitOutcome(api:PromiseFlush())
		expect(outcome).toEqual("rejected")
		expect(type(payload)).toEqual("string")
		expect(string.find(payload, "500", 1, true) ~= nil).toEqual(true)

		controller:Destroy()
	end)

	it("should reject with the raw error when it is not an http response", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()
		mock:SetResponder(function()
			return Promise.rejected("connection refused")
		end)

		api:QueuePoint(controller.newPoint())

		local outcome, payload = PromiseTestUtils.awaitOutcome(api:PromiseFlush())
		expect(outcome).toEqual("rejected")
		expect(payload).toEqual("connection refused")

		controller:Destroy()
	end)

	it("should resolve without a request when nothing is buffered", function()
		local controller = setup()
		local api, mock = controller.newConfiguredAPI()

		expect(PromiseTestUtils.awaitSettled(api:PromiseFlush())).toEqual(true)
		expect(#mock:GetRequests()).toEqual(0)

		controller:Destroy()
	end)
end)
