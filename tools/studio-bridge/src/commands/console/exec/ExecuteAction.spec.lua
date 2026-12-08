--!strict
--[[
	@class ExecuteAction.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local ExecuteAction = require("ExecuteAction")
local Jest = require("Jest")
local Maid = require("Maid")
local StudioBridgeRegistryTestUtils = require("StudioBridgeRegistryTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function runScript(code: string): any
	return ExecuteAction.handleExecute({ script = code })
end

local function setup()
	local maid = Maid.new()
	local host = StudioBridgeRegistryTestUtils.setup()
	maid:GiveTask(host)
	ExecuteAction.register(host.registry, maid)

	local controller = {
		maid = maid,
		sent = host.sent,
		execute = function(payload: { [string]: any }, requestId: string?)
			return host.invoke("execute", payload, requestId)
		end,
		Destroy = function(_self)
			maid:DoCleaning()
			ExecuteAction._resetQueue()
		end,
	}

	return controller
end

describe("ExecuteAction.handleExecute()", function()
	it("should report success with no return values", function()
		local result = runScript("local _ = 1")

		expect(result).toEqual({ success = true, output = {}, returnValues = {}, ranAs = "plugin" })
	end)

	it("should capture print and warn output in order", function()
		local result = runScript("print('hello', 1) warn('careful')")

		expect(#result.output).toEqual(2)
		expect(result.output[1].level).toEqual("Print")
		expect(result.output[1].body).toEqual("hello 1")
		expect(result.output[2].level).toEqual("Warning")
		expect(result.output[2].body).toEqual("careful")
	end)

	it("should report the compiler's message for code that does not compile", function()
		local result = runScript("local = ")

		expect(result.success).toEqual(false)
		expect(result.code).toEqual("SCRIPT_LOAD_ERROR")
		expect(result.error).never.toEqual("Failed to compile script")
	end)

	it("should report a runtime error along with the output before it", function()
		local result = runScript("print('before') error('boom')")

		expect(result.success).toEqual(false)
		expect(result.code).toEqual("SCRIPT_RUNTIME_ERROR")
		expect(result.error).toContain("boom")
		expect(result.output[1].body).toEqual("before")
		expect(result.returnValues).toBeNil()
	end)

	it("should reject a request without code", function()
		local result = ExecuteAction.handleExecute({})

		expect(result).toEqual({
			success = false,
			error = "Missing code in execute request",
			code = "SCRIPT_LOAD_ERROR",
		})
	end)

	it("should reject code that is not a string", function()
		local result = ExecuteAction.handleExecute({ script = 5 })

		expect(result and result.code).toEqual("SCRIPT_LOAD_ERROR")
	end)

	it("should accept code under payload.code and prefer payload.script", function()
		local fromCode = ExecuteAction.handleExecute({ code = "return 'code'" })
		local fromBoth = ExecuteAction.handleExecute({ script = "return 'script'", code = "return 'code'" })

		expect(fromCode and fromCode.returnValues).toEqual({ "code" })
		expect(fromBoth and fromBoth.returnValues).toEqual({ "script" })
	end)

	it("should capture output from threads the script starts", function()
		local result = runScript("task.defer(print, 'deferred')")

		expect(result.output[1].body).toEqual("deferred")
	end)

	it("should capture warnings from threads the script starts", function()
		local result = runScript("task.defer(warn, 'thread warning')")

		expect(result.output[1].level).toEqual("Warning")
		expect(result.output[1].body).toEqual("thread warning")
	end)

	it("should report where a runtime error was thrown", function()
		local result = runScript("local bomb = {}\nfunction bomb.explode()\n\terror('boom')\nend\nbomb.explode()")

		expect(result.code).toEqual("SCRIPT_RUNTIME_ERROR")
		expect(result.error).toContain("exec:3: boom")
		expect(result.traceback).toContain("exec:3")
		expect(result.traceback).toContain("exec:5")
		expect(result.traceback).never.toContain("execute:")
	end)

	it("should pass args to the script as ...", function()
		local result = ExecuteAction.handleExecute({
			script = "local name, count = ... return name, tonumber(count), select('#', ...)",
			args = { "Player1", "3" },
		})

		expect(result.returnValues).toEqual({ "Player1", 3, 2 } :: { any })
	end)

	it("should pass inputs to the script as buffers before its args", function()
		local result = ExecuteAction.handleExecute({
			script = "local data, name = ... return typeof(data), buffer.tostring(data), name",
			inputs = { "aGVsbG8=" },
			args = { "Player1" },
		})

		expect(result.returnValues).toEqual({ "buffer", "hello", "Player1" } :: { any })
	end)

	it("should reject an input that is not a string", function()
		local result = ExecuteAction.handleExecute({
			script = "return 1",
			inputs = { 5 },
		})

		expect(result.success).toEqual(false)
		expect(result.error).toContain("Script input 1")
	end)

	it("should cancel a script that outlives its timeout", function()
		local result = ExecuteAction.handleExecute({ script = "task.wait(5) print('too late')", timeoutMs = 50 })

		expect(result.success).toEqual(false)
		expect(result.code).toEqual("SCRIPT_TIMEOUT")
		expect(runScript("return 'next'").returnValues).toEqual({ "next" })
	end)
end)

describe("returnValues", function()
	it("should carry every returned value in order, nils included", function()
		expect(runScript("return 1, nil, 'three'").returnValues).toEqual({ 1, { type = "Nil" }, "three" } :: { any })
	end)
end)

describe("ExecuteAction.register()", function()
	it("should time out a queued script that waited past its timeout without running it", function()
		local controller = setup()

		task.spawn(controller.execute, { script = "task.wait(0.3) return 1" }, "req-1")
		controller.execute({ script = "print('ran') return 2", timeoutMs = 100 }, "req-2")
		while #controller.sent < 2 do
			task.wait()
		end

		expect(controller.sent[2].requestId).toEqual("req-2")
		expect(controller.sent[2].payload).toEqual({
			success = false,
			error = "The script waited 0.1s behind other scripts and never ran. Run it again once they finish, or pass a longer --script-timeout.",
			code = "SCRIPT_TIMEOUT",
		})

		controller:Destroy()
	end)

	it("should reply through SendMessage and answer nothing itself", function()
		local controller = setup()

		local response = controller.execute({ script = "return 1" }, "req-1")

		expect(response).toBeNil()
		expect(controller.sent).toEqual({
			{
				type = "scriptComplete",
				sessionId = "session-1",
				requestId = "req-1",
				payload = { success = true, output = {}, returnValues = { 1 }, ranAs = "plugin" },
			},
		})

		controller:Destroy()
	end)

	it("should leave requestId out when the request had none", function()
		local controller = setup()

		controller.execute({ script = "return 1" }, nil)

		expect(controller.sent[1].requestId).toBeNil()

		controller:Destroy()
	end)

	it("should keep answering in order after a failing request", function()
		local controller = setup()

		controller.execute({ script = "return 1" }, "req-1")
		controller.execute({ script = "error('boom')" }, "req-2")
		controller.execute({ script = "return 3" }, "req-3")

		expect(#controller.sent).toEqual(3)
		expect(controller.sent[1].requestId).toEqual("req-1")
		expect(controller.sent[2].payload.code).toEqual("SCRIPT_RUNTIME_ERROR")
		expect(controller.sent[3].payload.returnValues).toEqual({ 3 })

		controller:Destroy()
	end)

	it("should cancel the requests still queued when its maid cleans up", function()
		local controller = setup()

		task.spawn(controller.execute, { script = "task.wait(0.2) return 1" }, "req-1")
		controller.execute({ script = "return 2" }, "req-2")
		controller.maid:DoCleaning()

		expect(controller.sent[1].requestId).toEqual("req-2")
		expect(controller.sent[1].payload.code).toEqual("ACTION_REPLACED")

		controller:Destroy()
	end)
end)

describe("ExecuteAction.handleExecute() with a pluginId", function()
	it("should run the body the plugin loaded with the args, then remove it", function()
		local calls = {}
		local result = ExecuteAction.handleExecute(
			{ script = "return ...", pluginId = "plugin-a", args = { "a", "b" } },
			nil,
			function(pluginId, source)
				table.insert(calls, `load {pluginId} {source}`)
				return function(...)
					return `ran in {pluginId}`, ...
				end, function()
					table.insert(calls, "remove")
				end
			end
		)

		expect(result.success).toEqual(true)
		expect(result.returnValues).toEqual({ "ran in plugin-a", "a", "b" })
		expect(calls).toEqual({ "load plugin-a return ...", "remove" })
	end)

	it("should load the code under the parentPath it was sent", function()
		local loadedUnder
		local result = ExecuteAction.handleExecute(
			{ script = "return 1", pluginId = "plugin-a", parentPath = { "modules", "Server" } },
			nil,
			function(_pluginId, _source, parentPath)
				loadedUnder = parentPath
				return function()
					return 1
				end, function() end
			end
		)

		expect(result.success).toEqual(true)
		expect(loadedUnder).toEqual({ "modules", "Server" })
	end)

	it("should refuse a parentPath that isn't a list of names", function()
		local result = ExecuteAction.handleExecute(
			{ script = "return 1", pluginId = "plugin-a", parentPath = { modules = true } },
			nil,
			function()
				error("should not load", 0)
			end
		)

		expect(result.success).toEqual(false)
		expect(result.error).toContain("parentPath")
	end)

	it("should report a plugin the code can't be loaded into", function()
		local result = ExecuteAction.handleExecute({ script = "return 1", pluginId = "plugin-a" }, nil, function()
			error("plugin-a isn't installed in this session.", 0)
		end)

		expect(result).toEqual({
			success = false,
			error = "plugin-a isn't installed in this session.",
			code = "SCRIPT_LOAD_ERROR",
			ranAs = "plugin",
		})
	end)

	it("should refuse when the session can't load code into a plugin", function()
		local result = ExecuteAction.handleExecute({ script = "return 1", pluginId = "plugin-a" })

		expect(result.success).toEqual(false)
		expect(result.error).toContain("Edit only")
	end)

	it("should refuse --run-as game with a plugin", function()
		local result = ExecuteAction.handleExecute(
			{ script = "return 1", pluginId = "plugin-a", runAs = "game" },
			nil,
			function()
				error("should not load", 0)
			end
		)

		expect(result.success).toEqual(false)
		expect(result.error).toContain("not both")
	end)
end)
