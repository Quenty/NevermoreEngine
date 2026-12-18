--!strict
--[[
	@class ActionInputUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ActionInputUtils = require("ActionInputUtils")
local Jest = require("Jest")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("ActionInputUtils.decodeCallArgs", function()
	it("should give inputs as buffers, then args", function()
		local callArgs = assert(ActionInputUtils.decodeCallArgs({ inputs = { "aGVsbG8=" }, args = { "Ada" } }))

		expect(#callArgs).toEqual(2)
		expect(typeof(callArgs[1])).toEqual("buffer")
		expect(buffer.tostring(callArgs[1])).toEqual("hello")
		expect(callArgs[2]).toEqual("Ada")
	end)

	it("should give nothing for a payload without either", function()
		expect(ActionInputUtils.decodeCallArgs({})).toEqual({})
	end)

	it("should name an input that is not a string", function()
		local callArgs, err = ActionInputUtils.decodeCallArgs({ inputs = { 5 } })

		expect(callArgs).toBeNil()
		expect(err).toEqual("input 1 is not valid base64")
	end)

	it("should reject args that aren't a list", function()
		local callArgs, err = ActionInputUtils.decodeCallArgs({ args = "Ada" })

		expect(callArgs).toBeNil()
		expect(err).toEqual("args must be a list")
	end)

	it("should name an arg that is not a string", function()
		local _, err = ActionInputUtils.decodeCallArgs({ args = { "Ada", 5 :: any } })

		expect(err).toEqual("arg 2 is not a string")
	end)
end)
