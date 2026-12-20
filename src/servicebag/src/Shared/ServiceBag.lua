--!strict
--[=[
	Service bags handle recursive initialization of services, and the
	retrieval of services from a given source. This allows the composition
	of services without the initialization of those services becoming a pain,
	which makes refactoring downstream services very easy.

	This also allows multiple copies of a service to exist at once, although
	many services right now are not designed for this.

	```lua
	local serviceBag = ServiceBag.new()

	serviceBag:GetService({
		Init = function(self)
			print("Service initialized")
		end;
	})
	serviceBag:Init()
	serviceBag:Start()
	```

	:::tip
	ServiceBag does not allow services to yield on :Init() or :Start(), nor
	does it allow you to add services after :Init() or :Start()
	:::

	@class ServiceBag
]=]

local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local ServiceInitLogger = require("ServiceInitLogger")
local Signal = require("Signal")

local INIT_FRAME_BUDGET_PAUSE = table.freeze({})

--[=[
	@interface Service
	.Init: (serviceBag: ServiceBag) -> ()?
	.Start: () -> ()?
	.Destroy: () -> ()?
	@within ServiceBag
]=]

--[=[
	@type ServiceType Service | ModuleScript
	@within ServiceBag
]=]

local ServiceBag = setmetatable({}, BaseObject)
ServiceBag.ClassName = "ServiceBag"
ServiceBag.__index = ServiceBag

export type ServiceBag =
	typeof(setmetatable(
		{} :: {
			_services: { [any]: any },
			_parentProvider: ServiceBag?,
			_serviceTypesToInitializeSet: { [any]: true }?,
			_initializedServiceTypeSet: { [any]: true },
			_initializedServiceTypeList: { any },
			_serviceTypesToStartSet: { [any]: true }?,

			_initRunAllowed: boolean,
			_destructing: boolean,
			_serviceInitLogger: ServiceInitLogger.ServiceInitLogger,
			_serviceStartLogger: ServiceInitLogger.ServiceInitLogger,

			_destroyingSignal: Signal.Signal<()>,

			_initFrameBudgetSeconds: number?,
			_frameStartClockSeconds: number,
			_budgetedInitThreadSet: { [thread]: true },
			_budgetDriverThread: thread?,
		},
		{} :: typeof({ __index = ServiceBag })
	))
	& BaseObject.BaseObject

--[=[
	Constructs a new ServiceBag

	@param parentProvider ServiceBag? -- Optional parent provider to find services in
	@return ServiceBag
]=]
function ServiceBag.new(parentProvider: ServiceBag?): ServiceBag
	local self: ServiceBag = setmetatable(BaseObject.new() :: any, ServiceBag)

	self._services = {}
	self._parentProvider = parentProvider

	self._serviceTypesToInitializeSet = {}
	self._initializedServiceTypeSet = {}
	self._initializedServiceTypeList = {}
	self._serviceTypesToStartSet = {}

	self._initRunAllowed = false
	self._destructing = false

	self._initFrameBudgetSeconds = nil
	self._frameStartClockSeconds = 0
	self._budgetedInitThreadSet = setmetatable({}, { __mode = "k" }) :: any

	self._serviceInitLogger = ServiceInitLogger.new("initialized")
	self._serviceStartLogger = ServiceInitLogger.new("started")

	self._destroyingSignal = Signal.new()

	return self
end

--[=[
	Returns whether the value is a serviceBag

	@param value ServiceBag?
	@return boolean
]=]
function ServiceBag.isServiceBag(value: any): boolean
	return type(value) == "table" and value.ClassName == "ServiceBag"
end

--[=[
	Prints out initialization stack trace - helpful for debugging
	and diagnostics.
]=]
function ServiceBag.PrintInitialization(self: ServiceBag)
	self._serviceInitLogger:Print()
	self._serviceStartLogger:Print()
end

--[=[
	Retrieves the service, ensuring initialization if we are in
	the initialization phase.

	@param serviceType ServiceType
	@return any
]=]
function ServiceBag.GetService<T>(self: ServiceBag, serviceType: T): T
	if typeof(serviceType) == "Instance" then
		serviceType = (require :: any)(serviceType)
	end

	if type(serviceType) ~= "table" then
		error(
			string.format(
				"Bad serviceType definition of type %s of type %s",
				tostring(serviceType),
				typeof(serviceType)
			)
		)
	end

	local service = self._services[serviceType]
	if service then
		self:_ensureInitialization(serviceType)
		return self._services[serviceType]
	else
		if self._parentProvider then
			return self._parentProvider:GetService(serviceType)
		end

		-- Try to add the service if we're still initializing services
		self:_addServiceType(serviceType)
		self:_ensureInitialization(serviceType)
		return self._services[serviceType]
	end
end

--[=[
	Returns whether the service bag has the service.
	@param serviceType ServiceType
	@return boolean
]=]
function ServiceBag.HasService<T>(self: ServiceBag, serviceType: T): boolean
	if typeof(serviceType) == "Instance" then
		serviceType = (require :: any)(serviceType)
	end

	if self._services[serviceType] then
		return true
	else
		return false
	end
end

--[=[
	Spreads [ServiceBag.Init] and [ServiceBag.Start] over several frames. Before each service
	initializes or starts, if the current frame has already spent `seconds`, the bag waits a frame
	first. Services still initialize and start in the same order, so a large bag, such as a client
	joining with a hundred or more services, no longer does all of its work in one long frame.

	With a budget set, [ServiceBag.Init] and [ServiceBag.Start] yield, so call them from a thread that
	can yield. A service that yields in its own `Init` still errors, and an error in a service's `Init`
	stops [ServiceBag.Init]. Code scheduled by one service's `Init` (`task.defer`, a deferred signal)
	can now run before later services have initialized, so get services in `Init` rather than relying
	on a later one being ready. Destroying the bag during a paused [ServiceBag.Init] or
	[ServiceBag.Start] stops it quietly.

	```lua
	local serviceBag = ServiceBag.new()
	serviceBag:SetInitFrameBudget(0.012)
	serviceBag:GetService(require("MyServiceClient"))
	serviceBag:Init()
	serviceBag:Start()
	```

	@param seconds number? -- Work allowed per frame. `nil` (the default) does everything at once.
]=]
function ServiceBag.SetInitFrameBudget(self: ServiceBag, seconds: number?): ()
	assert(seconds == nil or (type(seconds) == "number" and seconds > 0), "Bad seconds")
	assert(not self._initRunAllowed and self._serviceTypesToInitializeSet, "Set the budget before Init")

	self._initFrameBudgetSeconds = seconds
end

--[=[
	Initializes the service bag and ensures recursive initialization
	can occur
]=]
function ServiceBag.Init(self: ServiceBag)
	assert(not self._initRunAllowed, "Already initializing")
	assert(self._serviceTypesToInitializeSet, "Already initialized")
	self._initRunAllowed = true
	self._frameStartClockSeconds = os.clock()
	self._budgetDriverThread = coroutine.running()

	while next(self._serviceTypesToInitializeSet) do
		local serviceType = next(self._serviceTypesToInitializeSet)
		self._serviceTypesToInitializeSet[serviceType] = nil

		self:_ensureInitialization(serviceType)
		if self._destructing then
			return
		end
	end

	self._budgetDriverThread = nil
	self._serviceTypesToInitializeSet = nil
end

--[=[
	Starts the service bag and all services
]=]
function ServiceBag.Start(self: ServiceBag)
	assert(self._serviceTypesToStartSet, "Already started")
	assert(not self._serviceTypesToInitializeSet, "Not initialized yet. Call serviceBag:Init() first.")

	self._initRunAllowed = false
	self._frameStartClockSeconds = os.clock()
	self._budgetDriverThread = coroutine.running()

	while next(self._serviceTypesToStartSet) do
		self:_pauseIfOverFrameBudget()
		if self._destructing then
			return
		end

		local serviceType = table.remove(self._serviceTypesToStartSet)
		local service = assert(self._services[serviceType], "No service")
		local serviceName = self:_getServiceName(serviceType)

		if service.Start then
			local current
			task.spawn(function()
				local stopClock = self._serviceStartLogger:StartInitClock(serviceName)

				debug.setmemorycategory(serviceName)
				current = coroutine.running()
				service:Start()

				stopClock()
			end)

			local isDead = coroutine.status(current) == "dead"
			if not isDead then
				error(debug.traceback(current, string.format("Starting service %q yielded", serviceName)))
			end
		end
	end

	self._budgetDriverThread = nil
	self._serviceTypesToStartSet = nil
end

function ServiceBag._getServiceName(_self: ServiceBag, serviceType): string
	local serviceName
	pcall(function()
		serviceName = serviceType.ServiceName
	end)
	if type(serviceName) == "string" then
		return serviceName
	end

	return tostring(serviceType)
end

--[=[
	Returns whether the service bag has fully started or not.
	@return boolean
]=]
function ServiceBag.IsStarted(self: ServiceBag): boolean
	return self._serviceTypesToStartSet == nil
end

--[=[
	Creates a scoped service bag, where services within the scope will not
	be accessible outside of the scope.

	@return ServiceBag
]=]
function ServiceBag.CreateScope(self: ServiceBag): ServiceBag
	local provider: ServiceBag = ServiceBag.new(self)

	self:_addServiceType(provider)

	-- Remove from parent provider
	self._maid[provider] = provider._destroyingSignal:Connect(function()
		self._maid[provider] = nil
		self._services[provider] = nil
	end)

	return provider
end

-- Adds a service to this provider only
function ServiceBag._addServiceType<T>(self: ServiceBag, serviceType: T)
	if self._destructing then
		local serviceName = self:_getServiceName(serviceType)
		error(string.format("Cannot query service %q after ServiceBag is cleaned up", serviceName))
		return
	end

	if self:IsStarted() then
		local hint =
			'HINT: Be sure to call serviceBag:GetService(require("MyService")) either before calling serviceBag:Init() or during serviceBag:Init() (within another service:Init)'
		error(string.format("Already started, cannot add %q. \n%s", self:_getServiceName(serviceType), hint))
		return
	end

	-- Already added
	if self._services[serviceType] then
		return
	end

	-- Construct a new version of this service so we're isolated
	local service = setmetatable({}, { __index = serviceType })
	self._services[serviceType] = service

	self:_ensureInitialization(serviceType)
end

function ServiceBag._ensureInitialization<T>(self: ServiceBag, serviceType: T)
	if self._initializedServiceTypeSet[serviceType] then
		return
	end

	if self._destructing then
		local serviceName = self:_getServiceName(serviceType)
		error(string.format("Cannot initialize service %q after ServiceBag is cleaned up", serviceName))
		return
	end

	if self._initRunAllowed then
		if self._serviceTypesToInitializeSet then
			self._serviceTypesToInitializeSet[serviceType] = nil
		end

		-- Pause before marking the service initialized, so nothing that runs while this frame
		-- waits gets the service back before its Init has run.
		self:_pauseIfOverFrameBudget()
		if self._destructing or self._initializedServiceTypeSet[serviceType] then
			return
		end

		self._initializedServiceTypeSet[serviceType] = true
		self:_initService(serviceType)
	elseif self._serviceTypesToInitializeSet then
		self._serviceTypesToInitializeSet[serviceType] = true
	else
		local serviceName = self:_getServiceName(serviceType)
		error(string.format("Cannot initialize service %q after start", serviceName))
	end
end

function ServiceBag._initService(self: ServiceBag, serviceType)
	assert(self._serviceTypesToStartSet, "ServiceBag cannot start")

	local service = assert(self._services[serviceType], "No service")
	local serviceName = self:_getServiceName(serviceType)

	if service.Init and self._initFrameBudgetSeconds then
		self:_initServiceOverFrames(service, serviceName)
		if self._destructing then
			return
		end
	elseif service.Init then
		local current
		task.spawn(function()
			debug.setmemorycategory(serviceName)

			local stopClock = self._serviceInitLogger:StartInitClock(serviceName)

			current = coroutine.running()
			service:Init(self)

			stopClock()
		end)

		local isDead = coroutine.status(current) == "dead"
		if not isDead then
			error(debug.traceback(current, string.format("Initializing service %q yielded", serviceName)))
		end
	end

	-- Init-completion order is a valid dependency order (a service's dependencies finish
	-- initializing before it does, via the GetService recursion), so record it for teardown.
	table.insert(self._initializedServiceTypeList, serviceType)
	table.insert(self._serviceTypesToStartSet, serviceType)
end

function ServiceBag._initServiceOverFrames(self: ServiceBag, service: any, serviceName: string): ()
	local current
	local resume: () -> any = coroutine.wrap(function()
		debug.setmemorycategory(serviceName)

		local stopClock = self._serviceInitLogger:StartInitClock(serviceName)

		current = coroutine.running()
		self._budgetedInitThreadSet[current] = true
		service:Init(self)
		self._budgetedInitThreadSet[current] = nil

		stopClock()

		return true
	end)

	local finished = resume()
	while finished == INIT_FRAME_BUDGET_PAUSE do
		self:_pauseForFrameBudget()
		if self._destructing then
			return
		end

		finished = resume()
	end

	if finished ~= true then
		error(debug.traceback(current, string.format("Initializing service %q yielded", serviceName)))
	end
end

function ServiceBag._pauseIfOverFrameBudget(self: ServiceBag): ()
	local budgetSeconds = self._initFrameBudgetSeconds
	if budgetSeconds and os.clock() - self._frameStartClockSeconds >= budgetSeconds then
		self:_pauseForFrameBudget()
	end
end

-- Only Init or Start's own thread waits a frame, and a service's budgeted Init hands the pause
-- up to it. Any other thread that gets here (a GetService from a spawned or deferred thread)
-- carries on, so it is never left a frame behind by someone else's budget.
function ServiceBag._pauseForFrameBudget(self: ServiceBag): ()
	local thread = coroutine.running()
	if self._budgetedInitThreadSet[thread] then
		coroutine.yield(INIT_FRAME_BUDGET_PAUSE)
	elseif thread == self._budgetDriverThread then
		task.wait()
		self._frameStartClockSeconds = os.clock()
	end
end

--[=[
	Cleans up the service bag and all services that have been
	initialized in the service bag.
]=]
function ServiceBag.Destroy(self: ServiceBag)
	if self._destructing then
		return
	end

	local super = getmetatable(ServiceBag)

	self._destructing = true

	self._destroyingSignal:Fire()
	self._destroyingSignal:Destroy()

	self:_destructServices()

	super.Destroy(self :: any)
end

function ServiceBag._destructServices(self: ServiceBag)
	local services = self._services

	-- Destroy in reverse initialization order, so dependents tear down before the dependencies
	-- they may still be writing to (see _initService: init-completion order is a dependency order).
	local initializedList = self._initializedServiceTypeList
	for index = #initializedList, 1, -1 do
		local serviceType = initializedList[index]
		local service = services[serviceType]
		if service ~= nil then
			services[serviceType] = nil
			self:_destructService(serviceType, service)
		end
	end

	-- Anything left never finished initializing; destroy it in arbitrary order, as before.
	local serviceType, service = next(services)
	while service ~= nil do
		services[serviceType] = nil

		if not (self._serviceTypesToInitializeSet and self._serviceTypesToInitializeSet[serviceType]) then
			self:_destructService(serviceType, service)
		end

		serviceType, service = next(services)
	end
end

function ServiceBag._destructService(self: ServiceBag, serviceType, service)
	local serviceName = self:_getServiceName(serviceType)

	local current
	task.spawn(function()
		debug.setmemorycategory(serviceName)
		current = coroutine.running()

		if service.Destroy then
			service:Destroy()
		end
	end)

	local isDead = coroutine.status(current) == "dead"
	if not isDead then
		warn(debug.traceback(current, string.format("Destroying service %q yielded", serviceName)))
	end
end

return ServiceBag
