--!strict
--[=[
	Tracks how much of the current frame a [ServiceBag] has spent initializing and starting
	services, and waits a frame once the budget is spent.

	@private
	@class ServiceBagFrameBudget
]=]

local PAUSE = table.freeze({})

local ServiceBagFrameBudget = {}
ServiceBagFrameBudget.ClassName = "ServiceBagFrameBudget"
ServiceBagFrameBudget.__index = ServiceBagFrameBudget

export type ServiceBagFrameBudget = typeof(setmetatable(
	{} :: {
		_seconds: number,
		_frameStartClockSeconds: number,
		_initThreadSet: { [thread]: true },
		_driverThread: thread?,
	},
	{} :: typeof({ __index = ServiceBagFrameBudget })
))

function ServiceBagFrameBudget.new(seconds: number): ServiceBagFrameBudget
	assert(type(seconds) == "number" and seconds > 0, "Bad seconds")

	local self = setmetatable({} :: any, ServiceBagFrameBudget)

	self._seconds = seconds
	self._frameStartClockSeconds = 0
	self._initThreadSet = setmetatable({}, { __mode = "k" })
	self._driverThread = nil

	return self
end

function ServiceBagFrameBudget.StartDriving(self: ServiceBagFrameBudget): ()
	self._frameStartClockSeconds = os.clock()
	self._driverThread = coroutine.running()
end

function ServiceBagFrameBudget.StopDriving(self: ServiceBagFrameBudget): ()
	self._driverThread = nil
end

function ServiceBagFrameBudget.PauseIfSpent(self: ServiceBagFrameBudget): ()
	if os.clock() - self._frameStartClockSeconds >= self._seconds then
		self:_pause()
	end
end

--[=[
	Runs a service's `Init`, waiting a frame each time it hands up a pause. Returns false if
	`shouldStop` turned true while waiting, and errors if `Init` yielded on its own.
]=]
function ServiceBagFrameBudget.RunInit(
	self: ServiceBagFrameBudget,
	serviceName: string,
	init: () -> (),
	shouldStop: () -> boolean
): boolean
	local current
	local resume: () -> any = coroutine.wrap(function()
		current = coroutine.running()
		self._initThreadSet[current] = true
		init()
		self._initThreadSet[current] = nil

		return true
	end)

	local result = resume()
	while result == PAUSE do
		self:_pause()
		if shouldStop() then
			return false
		end

		result = resume()
	end

	if result ~= true then
		error(debug.traceback(current, string.format("Initializing service %q yielded", serviceName)))
	end

	return true
end

-- Only the Init/Start thread waits a frame
function ServiceBagFrameBudget._pause(self: ServiceBagFrameBudget): ()
	local thread = coroutine.running()
	if self._initThreadSet[thread] then
		coroutine.yield(PAUSE)
	elseif thread == self._driverThread then
		task.wait()
		self._frameStartClockSeconds = os.clock()
	end
end

return ServiceBagFrameBudget
