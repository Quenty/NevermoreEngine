--!strict
--[[
	@class InfluxDBService.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local InfluxDBPoint = require("InfluxDBPoint")
local InfluxDBRequestHandlerMock = require("InfluxDBRequestHandlerMock")
local InfluxDBService = require("InfluxDBService")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PromiseTestUtils = require("PromiseTestUtils")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local FIXED_TIMESTAMP = DateTime.fromUnixTimestampMillis(1600000000000)

local CONFIG = {
	url = "https://example.com",
	token = "my-token",
}

local function setup()
	local maid = Maid.new()

	local serviceBag = maid:Add(ServiceBag.new())
	local influxDBService: InfluxDBService.InfluxDBService = serviceBag:GetService(InfluxDBService) :: any
	serviceBag:Init()

	local requestMock = InfluxDBRequestHandlerMock.new()
	influxDBService:SetRequestHandler(requestMock.Handler)

	serviceBag:Start()

	local controller = {
		maid = maid,
		influxDBService = influxDBService,
		requestMock = requestMock,
		newPoint = function(): InfluxDBPoint.InfluxDBPoint
			local point = InfluxDBPoint.new("temperature")
			point:SetTimestamp(FIXED_TIMESTAMP)
			point:AddFloatField("value", 23.5)
			return point
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("InfluxDBService.SetRequestHandler", function()
	it("should route write traffic through the injected mock", function()
		local controller = setup()
		controller.influxDBService:SetClientConfig(CONFIG)

		local writeAPI = controller.influxDBService:GetWriteAPI("my-org", "my-bucket")
		writeAPI:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(writeAPI:PromiseFlush())).toEqual(true)

		expect(#controller.requestMock:GetRequests()).toEqual(1)
		expect((controller.requestMock:GetLastRequest() :: any).Headers.Authorization).toEqual("Token my-token")

		controller:Destroy()
	end)

	it("should throw on a non-function handler", function()
		local controller = setup()

		expect(function()
			controller.influxDBService:SetRequestHandler(5 :: any)
		end).toThrow("Bad requestHandler")

		controller:Destroy()
	end)

	it("should throw once the client has been built", function()
		local controller = setup()

		controller.influxDBService:GetClient()

		expect(function()
			controller.influxDBService:SetRequestHandler(InfluxDBRequestHandlerMock.new().Handler)
		end).toThrow("Already built client")

		controller:Destroy()
	end)
end)

describe("InfluxDBService.SetClientConfig", function()
	it("should throw on an invalid config", function()
		local controller = setup()

		expect(function()
			controller.influxDBService:SetClientConfig({ url = "https://example.com" } :: any)
		end).toThrow("Bad clientConfig")

		controller:Destroy()
	end)

	it("should apply a config set after the client is built", function()
		local controller = setup()

		local writeAPI = controller.influxDBService:GetWriteAPI("my-org", "my-bucket")

		controller.influxDBService:SetClientConfig(CONFIG)

		writeAPI:QueuePoint(controller.newPoint())
		expect(PromiseTestUtils.awaitSettled(writeAPI:PromiseFlush())).toEqual(true)

		expect(#controller.requestMock:GetRequests()).toEqual(1)

		controller:Destroy()
	end)
end)

describe("InfluxDBService.GetClient", function()
	it("should return the same client across calls", function()
		local controller = setup()

		expect(controller.influxDBService:GetClient()).toBe(controller.influxDBService:GetClient())

		controller:Destroy()
	end)
end)

describe("InfluxDBService.PromiseFlushAll", function()
	it("should resolve when the client was never built", function()
		local controller = setup()

		expect(PromiseTestUtils.awaitSettled(controller.influxDBService:PromiseFlushAll())).toEqual(true)

		controller:Destroy()
	end)

	it("should flush buffered points once the client is built", function()
		local controller = setup()
		controller.influxDBService:SetClientConfig(CONFIG)

		local writeAPI = controller.influxDBService:GetWriteAPI("my-org", "my-bucket")
		writeAPI:QueuePoint(controller.newPoint())

		expect(PromiseTestUtils.awaitSettled(controller.influxDBService:PromiseFlushAll())).toEqual(true)
		expect(#controller.requestMock:GetRequests()).toEqual(1)

		controller:Destroy()
	end)
end)
