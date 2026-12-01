--!strict
--[=[
	Utility methods for writing Jest specs.

	@class JestUtils
]=]

local require = require(script.Parent.loader).load(script)

local ScriptContext = game:GetService("ScriptContext")

local Jest = require("Jest")
local MaidTaskUtils = require("MaidTaskUtils")

local EXPECTED_ERROR_MARKER = "[JestUtils] Expected error: "

local JestUtils = {}

type QueuedTask = {
	job: MaidTaskUtils.MaidTask,
}

type ExpectedError = {
	text: string,
	count: number,
}

local doTask: (MaidTaskUtils.MaidTask) -> ...any = MaidTaskUtils.doTask

local stack: { QueuedTask } = {}
local expectedErrors: { ExpectedError } = {}
local errorConnection: RBXScriptConnection? = nil

local function unwindStack()
	local errors = {}

	while #stack > 0 do
		local entry = table.remove(stack) :: QueuedTask

		local ok, message = xpcall(doTask, function(err)
			return debug.traceback(tostring(err), 2)
		end, entry.job)
		if not ok then
			table.insert(errors, message)
		end
	end

	if next(errors) then
		error(string.format("[JestUtils.afterThis] - Cleanup failed\n%s", table.concat(errors, "\n")), 0)
	end
end

-- jest-circus rejects a hook added once tests have started, so this has to happen at require
-- time. Each spec file gets its own module instance, so the hook lands in that file's root block.
Jest.Globals.afterEach(unwindStack)

--[=[
	Queues a maid task to be cleaned up once the current test finishes. Tasks unwind in reverse of the
	order they were queued, so teardown mirrors setup the way it would if each task were cleaned up
	right after the code it undoes.

	```lua
	it("reads back what it wrote", function()
		local store = DataStore.new()
		JestUtils.afterThis(store)

		local handle = store:GetHandle()
		JestUtils.afterThis(handle)

		expect(handle:Read()).toEqual(nil)
	end)
	```

	Returns a function that removes the task from the queue again, so an object that outlives its own
	registration can disown the cleanup instead of being destroyed twice.

	```lua
	local maid = Maid.new()
	maid:GiveTask(JestUtils.afterThis(maid))
	```

	Every queued task runs even if an earlier one throws, and the failures are reported together
	against the test that queued them. Tasks queued while the stack is unwinding run before the ones
	still below them.

	@param job MaidTask
	@return () -> () -- Cancels the queued cleanup. Safe to call more than once.
]=]
function JestUtils.afterThis(job: MaidTaskUtils.MaidTask): () -> ()
	assert(MaidTaskUtils.isValidTask(job), "Bad job")

	local entry: QueuedTask = {
		job = job,
	}

	table.insert(stack, entry)

	return function()
		local index = table.find(stack, entry)
		if index then
			table.remove(stack, index)
		end
	end
end

--[=[
	Uses Jest fake timers until the current test finishes, even if it fails.

	@return () -> () -- Restores real timers early
]=]
function JestUtils.useFakeTimers(): () -> ()
	local jest = Jest.Globals.jest
	jest.useFakeTimers()

	local restored = false
	local cancel: () -> ()

	local function restore()
		if restored then
			return
		end
		restored = true

		cancel()
		jest.useRealTimers()
	end

	cancel = JestUtils.afterThis(restore)

	return restore
end

--[=[
	Declares that the current test will cause a logged error containing `text`, such as one thrown
	inside a `BindableFunction` whose caller handles it. The engine logs those errors anyway, and a
	logged error fails the test run, so a test of an error path declares the error here.

	```lua
	it("retries a refused read", function()
		JestUtils.expectLoggedError("Throttled")

		-- ...
	end)
	```

	Every matching error is excused until the test finishes, and the test fails if none was logged.

	:::tip
	This is an escape hatch. Where the code under test handles a rejected promise or a failure value,
	inject that instead, which covers the same branch without logging a traceback.
	:::

	@param text string -- Plain text the error message contains
]=]
function JestUtils.expectLoggedError(text: string): ()
	assert(type(text) == "string" and text ~= "", "Bad text")

	local expectedError: ExpectedError = {
		text = text,
		count = 0,
	}

	table.insert(expectedErrors, expectedError)
	JestUtils._ensureErrorConnection()

	JestUtils.afterThis(function()
		JestUtils._removeExpectedError(expectedError)

		if expectedError.count == 0 then
			error(
				string.format(
					"[JestUtils.expectLoggedError] - Expected an error containing %q, but none was logged",
					text
				),
				0
			)
		end
	end)
end

function JestUtils._ensureErrorConnection(): ()
	if errorConnection then
		return
	end

	errorConnection = ScriptContext.Error:Connect(function(message: string)
		JestUtils._handleLoggedError(message)
	end)
end

function JestUtils._handleLoggedError(message: string): ()
	for _, expectedError in expectedErrors do
		if string.find(message, expectedError.text, 1, true) then
			expectedError.count += 1
			print(EXPECTED_ERROR_MARKER .. JestUtils._getLastLine(message))
			return
		end
	end
end

function JestUtils._getLastLine(message: string): string
	local trimmed = string.gsub(message, "%s+$", "")
	local lastLine = string.match(trimmed, "[^\n]*$") or trimmed

	return (string.gsub(lastLine, "^%s+", ""))
end

function JestUtils._removeExpectedError(expectedError: ExpectedError): ()
	local index = table.find(expectedErrors, expectedError)
	if index then
		table.remove(expectedErrors, index)
	end

	if #expectedErrors == 0 and errorConnection then
		errorConnection:Disconnect()
		errorConnection = nil
	end
end

return JestUtils
