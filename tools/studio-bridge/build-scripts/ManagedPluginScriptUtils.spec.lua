--!strict
--[[
	@class ManagedPluginScriptUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local ManagedPluginScriptUtils = require("ManagedPluginScriptUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local PROXY_LINE = ManagedPluginScriptUtils.PROXY_LINE

describe("ManagedPluginScriptUtils.runsInPlugin", function()
	it("should run Legacy and Plugin Scripts and LocalScripts", function()
		expect(ManagedPluginScriptUtils.runsInPlugin("Script", "Legacy", true)).toEqual(true)
		expect(ManagedPluginScriptUtils.runsInPlugin("Script", "Plugin", true)).toEqual(true)
		expect(ManagedPluginScriptUtils.runsInPlugin("LocalScript", "Legacy", true)).toEqual(true)
	end)

	it("should leave Server and Client Scripts, disabled scripts and ModuleScripts", function()
		expect(ManagedPluginScriptUtils.runsInPlugin("Script", "Server", true)).toEqual(false)
		expect(ManagedPluginScriptUtils.runsInPlugin("Script", "Client", true)).toEqual(false)
		expect(ManagedPluginScriptUtils.runsInPlugin("Script", "Legacy", false)).toEqual(false)
		expect(ManagedPluginScriptUtils.runsInPlugin("LocalScript", "Legacy", false)).toEqual(false)
		expect(ManagedPluginScriptUtils.runsInPlugin("ModuleScript", "Legacy", true)).toEqual(false)
	end)
end)

describe("ManagedPluginScriptUtils.injectProxyLine", function()
	it("should put the line in front of the first line of code", function()
		expect(ManagedPluginScriptUtils.injectProxyLine('print("hi")\nprint("bye")')).toEqual(
			`{PROXY_LINE} print("hi")\nprint("bye")`
		)
	end)

	it("should keep --! directives first", function()
		expect(ManagedPluginScriptUtils.injectProxyLine("--!strict\n--!native\nlocal x = 1")).toEqual(
			`--!strict\n--!native\n{PROXY_LINE} local x = 1`
		)
	end)

	it("should skip a leading comment block, keeping line numbers", function()
		local source = "--[=[\n\tPlugin entry point\n]=]\n\nlocal modules = script.modules\n"
		local injected = ManagedPluginScriptUtils.injectProxyLine(source)

		expect(injected).toEqual(`--[=[\n\tPlugin entry point\n]=]\n\n{PROXY_LINE} local modules = script.modules\n`)
		expect(select(2, string.gsub(injected, "\n", ""))).toEqual(select(2, string.gsub(source, "\n", "")))
	end)

	it("should skip line comments and code that follows a block comment on the same line", function()
		expect(ManagedPluginScriptUtils.injectProxyLine("-- header\n--[[ note ]] return 1")).toEqual(
			`-- header\n--[[ note ]] {PROXY_LINE} return 1`
		)
	end)

	it("should leave an empty source as it is", function()
		expect(ManagedPluginScriptUtils.injectProxyLine("")).toEqual("")
	end)

	it("should leave a source with only comments as it is", function()
		local source = "--!strict\n-- nothing here\n--[[ or here ]]\n"
		expect(ManagedPluginScriptUtils.injectProxyLine(source)).toEqual(source)
	end)

	it("should leave a source ending in an unclosed comment as it is", function()
		local source = "--[[ unclosed"
		expect(ManagedPluginScriptUtils.injectProxyLine(source)).toEqual(source)
	end)
end)
