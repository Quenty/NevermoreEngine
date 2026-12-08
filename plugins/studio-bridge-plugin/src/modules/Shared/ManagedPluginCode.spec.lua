--!strict
--[[
	@class ManagedPluginCode.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local ManagedPluginCode = require("ManagedPluginCode")
local PluginHostTestUtils = require("PluginHostTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup(runsBody: boolean)
	local controller: any = PluginHostTestUtils.setup()

	controller.code = controller.maid:Add(ManagedPluginCode.fromSource(controller.plugin :: any, "Code", "", runsBody, {
		pluginId = "plugin-a",
		registerHandler = function()
			return function() end
		end,
	}))

	return controller
end

describe("ManagedPluginCode.wrapSource", function()
	it("should keep the code on the lines it was written on", function()
		local wrapped = ManagedPluginCode.wrapSource("local a = 1\nerror('line two')")

		local lines = string.split(wrapped, "\n")

		expect((string.find(lines[1], "local a = 1", 1, true))).never.toBeNil()
		expect(lines[2]).toEqual("error('line two')")
	end)
end)

describe("ManagedPluginCode.RunBody", function()
	it("should keep the body when the code doesn't run it", function()
		local controller = setup(false)
		local ran = false
		local function body()
			ran = true
		end

		controller.code:RunBody(body)

		expect(ran).toEqual(false)
		expect((controller.code:WaitForBodyAsync(1))).toBe(body)

		controller:Destroy()
	end)

	it("should run the body when the code runs it, and report its error", function()
		local controller = setup(true)

		controller.code:RunBody(function()
			error("boom")
		end)

		local _body, err = controller.code:WaitForBodyAsync(1)

		expect(err).toContain("boom")

		controller:Destroy()
	end)

	it("should only take one body", function()
		local controller = setup(false)
		controller.code:RunBody(function() end)

		expect(function()
			controller.code:RunBody(function() end)
		end).toThrow("already handed over")

		controller:Destroy()
	end)
end)

describe("ManagedPluginCode.WaitForBodyAsync", function()
	it("should give up when the Script never hands over its body", function()
		local controller = setup(false)

		local _body, err = controller.code:WaitForBodyAsync(0)

		expect(err).toContain("didn't start")

		controller:Destroy()
	end)
end)

describe("ManagedPluginCode.Destroy", function()
	it("should fire Unloading, then destroy its Script", function()
		local controller = setup(false)
		local codeScript = controller.code:GetScript()
		codeScript.Parent = controller.created
		local parentWhenUnloading = nil
		controller.code:GetProxy().Unloading:Connect(function()
			parentWhenUnloading = codeScript.Parent
		end)

		controller.code:Destroy()

		expect(parentWhenUnloading).toBe(controller.created)
		expect(codeScript.Parent).toBeNil()

		controller:Destroy()
	end)
end)
