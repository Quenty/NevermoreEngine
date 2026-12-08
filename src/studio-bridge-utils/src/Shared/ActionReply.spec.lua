--!strict
--[[
	@class ActionReply.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ActionReply = require("ActionReply")
local Jest = require("Jest")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ActionReply.build", function()
	it("should carry a result under the response type", function()
		local message = ActionReply.build("session-1", "request-1", "thingResult", { count = 2 })

		expect(message).toEqual({
			type = "thingResult",
			sessionId = "session-1",
			requestId = "request-1",
			payload = { count = 2 },
		})
	end)

	it("should turn a failure into an error message", function()
		local message =
			ActionReply.build("session-1", "request-1", "thingResult", ActionReply.failure("BAD", "bad thing"))

		expect(message.type).toEqual("error")
		expect(message.payload).toEqual({ code = "BAD", message = "bad thing" })
	end)

	it("should leave out an empty request id", function()
		local message = ActionReply.build("session-1", "", "thingResult", {})

		expect(message.requestId).toBeNil()
	end)
end)

describe("ActionReply.call", function()
	it("should return what the function returns", function()
		expect(ActionReply.call(function()
			return { count = 2 }
		end)).toEqual({ count = 2 })
	end)

	it("should turn an error into an INTERNAL_ERROR failure", function()
		local result = ActionReply.call(function(): { [string]: any }
			error("broke")
		end)

		expect(result.success).toEqual(false)
		expect(result.code).toEqual("INTERNAL_ERROR")
		expect(result.message).toMatch("broke")
	end)
end)

describe("ActionReply.isFailure", function()
	it("should recognize a failure", function()
		expect(ActionReply.isFailure(ActionReply.failure("BAD", "bad thing"))).toEqual(true)
	end)

	it("should not treat a result with success = false but no code as a failure", function()
		expect(ActionReply.isFailure({ success = false, error = "boom" })).toEqual(false)
	end)
end)

describe("ActionReply.answer", function()
	local definition = {
		Name = "countThings",
		Description = "Counts things",
		Args = {},
	}
	local context = {
		SessionId = "session-1",
		RequestId = "request-1",
		SendMessage = function() end,
		Compile = function()
			return nil, "no compiling here"
		end,
		GetLogs = function()
			return { entries = {}, total = 0, bufferCapacity = 0 }
		end,
	}

	it("should answer as <Name>Result without a ResponseType", function()
		local message = ActionReply.answer(definition, function()
			return { count = 2 }
		end, {}, context)

		expect(message).toEqual({
			type = "countThingsResult",
			sessionId = "session-1",
			requestId = "request-1",
			payload = { count = 2 },
		})
	end)

	it("should answer as the ResponseType", function()
		local message = ActionReply.answer(
			{ Name = "countThings", Description = "Counts things", Args = {}, ResponseType = "thingCount" },
			function()
				return { count = 2 }
			end,
			{},
			context
		)

		expect(message and message.type).toEqual("thingCount")
	end)

	it("should answer nothing when the handler replies itself", function()
		expect(ActionReply.answer(definition, function()
			return nil
		end, {}, context)).toBeNil()
	end)

	it("should turn an error into an INTERNAL_ERROR reply", function()
		local message = ActionReply.answer(definition, function(): { [string]: any }?
			error("broke")
		end, {}, context)

		expect(message and message.type).toEqual("error")
		expect(message and message.payload.code).toEqual("INTERNAL_ERROR")
		expect(message and message.payload.message).toMatch("broke")
	end)
end)
