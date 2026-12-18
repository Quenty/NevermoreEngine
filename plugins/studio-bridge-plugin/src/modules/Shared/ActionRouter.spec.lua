--!strict
--[[
	@class ActionRouter.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ActionRouter = require("ActionRouter")
local Jest = require("Jest")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function createMessage(messageType: string, payload: { [string]: any }?, requestId: string?): ActionRouter.Message
	return {
		type = messageType,
		sessionId = "session-1",
		payload = payload or {},
		requestId = requestId,
	}
end

describe("ActionRouter:Dispatch()", function()
	it("should answer an unknown message type with UNKNOWN_REQUEST", function()
		local router = ActionRouter.new()

		local response = router:Dispatch(createMessage("nope", nil, "req-1"))

		expect(response).toEqual({
			type = "error",
			sessionId = "session-1",
			requestId = "req-1",
			payload = {
				code = "UNKNOWN_REQUEST",
				message = "Unknown message type: nope",
			},
		})
	end)

	it("should wrap a handler's return as <type>Result", function()
		local router = ActionRouter.new()
		router:register("ping", function(payload)
			return { echo = payload.value }
		end)

		local response = router:Dispatch(createMessage("ping", { value = 5 }, "req-2"))

		expect(response).toEqual({
			type = "pingResult",
			sessionId = "session-1",
			requestId = "req-2",
			payload = { echo = 5 },
		})
	end)

	it("should use the response type set for the message type", function()
		local router = ActionRouter.new()
		router:register("ping", function()
			return {}
		end)
		router:setResponseType("ping", "pong")

		local response = router:Dispatch(createMessage("ping"))

		expect(response and response.type).toEqual("pong")
	end)

	it("should pass the payload, requestId, and sessionId to the handler", function()
		local router = ActionRouter.new()
		local received = {}
		router:register("ping", function(payload, requestId, sessionId)
			received = { payload = payload, requestId = requestId, sessionId = sessionId }
			return nil
		end)

		router:Dispatch(createMessage("ping", { value = 1 }, "req-3"))

		expect(received).toEqual({ payload = { value = 1 }, requestId = "req-3", sessionId = "session-1" })
	end)

	it("should pass an empty requestId when the message has none", function()
		local router = ActionRouter.new()
		local receivedRequestId = nil
		router:register("ping", function(_payload, requestId)
			receivedRequestId = requestId
			return nil
		end)

		router:Dispatch(createMessage("ping"))

		expect(receivedRequestId).toEqual("")
	end)

	it("should send nothing when the handler returns nil", function()
		local router = ActionRouter.new()
		router:register("ping", function()
			return nil
		end)

		expect(router:Dispatch(createMessage("ping"))).toBeNil()
	end)

	it("should answer a handler's failure as an error with its code", function()
		local router = ActionRouter.new()
		router:register("ping", function()
			return { success = false, code = "INSTANCE_NOT_FOUND", message = "Instance not found" }
		end)

		local response = router:Dispatch(createMessage("ping", nil, "req-5"))

		expect(response).toEqual({
			type = "error",
			sessionId = "session-1",
			requestId = "req-5",
			payload = {
				code = "INSTANCE_NOT_FOUND",
				message = "Instance not found",
			},
		})
	end)

	it("should answer a throwing handler with INTERNAL_ERROR", function()
		local router = ActionRouter.new()
		router:register("ping", function()
			error("boom")
		end)

		local response = router:Dispatch(createMessage("ping", nil, "req-4"))

		expect(response and response.type).toEqual("error")
		expect(response and response.requestId).toEqual("req-4")
		expect(response and response.payload.code).toEqual("INTERNAL_ERROR")
		expect(response and response.payload.message).toContain("boom")
	end)
end)

describe("ActionRouter:Compile()", function()
	it("should compile source into a callable function", function()
		local router = ActionRouter.new()

		local fn = router:Compile("return 1 + 2")

		expect(fn()).toEqual(3)
	end)

	it("should return the compile error for invalid source", function()
		local router = ActionRouter.new()

		local fn, err = router:Compile("local x = = 1", "=test")

		expect(fn).toBeNil()
		expect(err).toEqual(expect.stringContaining("Expected identifier"))
	end)
end)

describe("ActionRouter._compileWithModuleScript()", function()
	it("should keep a top-level return legal by wrapping the source on its first line", function()
		local fn = ActionRouter._compileWithModuleScript("return 1 + 2", "=wrapped")

		expect(fn()).toEqual(3)
	end)

	it("should keep line numbers unchanged by wrapping the source on its first line", function()
		local fn = ActionRouter._compileWithModuleScript("\n\nerror('third line')", "=lines")

		local ok, err = pcall(fn)

		expect(ok).toEqual(false)
		expect(tostring(err)).toContain(":3: third line")
	end)
end)

describe("ActionRouter._requireModuleScript()", function()
	it("should return the load error, which reaches the output a frame after require fails", function()
		local moduleScript = Instance.new("ModuleScript")
		moduleScript.Name = "LoadErrorSpec"
		moduleScript.Source = "error('load error text')"

		local ok, err = ActionRouter._requireModuleScript(moduleScript)
		moduleScript:Destroy()

		expect(ok).toEqual(false)
		expect(err).toContain("load error text")
	end)
end)

describe("ActionRouter:Destroy()", function()
	it("should drop every handler", function()
		local router = ActionRouter.new()
		router:register("thing", function()
			return {}
		end)

		router:Destroy()

		local response = router:Dispatch(createMessage("thing"))
		expect(response and response.payload.code).toEqual("UNKNOWN_REQUEST")
	end)
end)
