--!strict
--[=[
	Aggregates all requests into one big send request to deduplicate the request

	@class Aggregator
]=]

local require = require(script.Parent.loader).load(script)

local AggregatorConfigUtils = require("AggregatorConfigUtils")
local BaseObject = require("BaseObject")
local LRUCache = require("LRUCache")
local Observable = require("Observable")
local Promise = require("Promise")
local Rx = require("Rx")

local Aggregator = setmetatable({}, BaseObject)
Aggregator.ClassName = "Aggregator"
Aggregator.__index = Aggregator

export type PromiseBulkQuery<T> = ({ number }) -> Promise.Promise<T>

export type Aggregator<T> =
	typeof(setmetatable(
		{} :: {
			_debugName: string,
			_promiseBatchQuery: ({ number }) -> Promise.Promise<T>,
			_promisesLruCache: any,
			_maxBatchSize: number,
			_unsentCount: number,
			_unsentPromises: { [number]: Promise.Promise<T> },
			_batchDelaySeconds: number,
			_minSendIntervalSeconds: number,
			_nextSendAllowedTime: number,
			_isQueryInFlight: boolean,
			_isDestroyed: boolean,
		},
		{} :: typeof({ __index = Aggregator })
	))
	& BaseObject.BaseObject

--[=[
	Creates a new aggregator that aggregates promised results together

	```lua
	local aggregator = Aggregator.new({
		debugName = "UserInfos",
		maxBatchSize = 100,
		minSendIntervalSeconds = 1,
	}, promiseUserInfosByUserIds)
	```

	@param config string | PartialAggregatorConfig -- A config, or just its debug name
	@param promiseBulkQuery ({ number }) -> Promise<T>

	@return Aggregator<T>
]=]
function Aggregator.new<T>(
	config: string | AggregatorConfigUtils.PartialAggregatorConfig,
	promiseBulkQuery: PromiseBulkQuery<T>
): Aggregator<T>
	local aggregatorConfig = if type(config) == "string"
		then AggregatorConfigUtils.createAggregatorConfig({ debugName = config })
		else AggregatorConfigUtils.createAggregatorConfig(config)

	local self: Aggregator<T> = setmetatable(BaseObject.new() :: any, Aggregator)

	self._debugName = aggregatorConfig.debugName
	self._promiseBatchQuery = assert(promiseBulkQuery, "No promiseBulkQuery")

	self._promisesLruCache = LRUCache.new(2000)

	self._maxBatchSize = aggregatorConfig.maxBatchSize
	self._batchDelaySeconds = aggregatorConfig.batchDelaySeconds
	self._minSendIntervalSeconds = aggregatorConfig.minSendIntervalSeconds
	self._nextSendAllowedTime = -math.huge
	self._isQueryInFlight = false
	self._isDestroyed = false
	self._unsentCount = 0
	self._unsentPromises = {}

	return self
end

--[=[
	Sets the max batch size
	@param maxBatchSize number
]=]
function Aggregator.SetMaxBatchSize<T>(self: Aggregator<T>, maxBatchSize: number): ()
	assert(type(maxBatchSize) == "number", "Bad maxBatchSize")
	assert(self._unsentCount == 0, "Cannot set while unsent values exist")

	self._maxBatchSize = maxBatchSize
end

--[=[
	@param id number
	@return Promise<T>
]=]
function Aggregator.Promise<T>(self: Aggregator<T>, id: number): Promise.Promise<T>
	assert(type(id) == "number", "Bad id")

	local found = self._promisesLruCache:get(id)
	if found then
		return found
	end

	local promise = Promise.new()

	self._unsentPromises[id] = promise
	self._unsentCount = self._unsentCount + 1
	self._promisesLruCache:set(id, promise)

	self:_queueBatchRequests()

	return promise
end

--[=[
	Observes the aggregated data

	@param id number
	@return Observable<T>
]=]
function Aggregator.Observe<T>(self: Aggregator<T>, id: number): Observable.Observable<T>
	assert(type(id) == "number", "Bad id")

	return Rx.fromPromise(self:Promise(id)) :: any
end

function Aggregator._sendBatchedPromises<T>(self: Aggregator<T>, promiseMap)
	assert(promiseMap, "No promiseMap")

	local idList = {}
	local unresolvedMap = {}
	for id, promise in promiseMap do
		table.insert(idList, id)
		unresolvedMap[id] = promise
	end

	if #idList == 0 then
		return
	end

	assert(#idList <= self._maxBatchSize, "Too many idList sent")

	local queryPromise = self._maid:GivePromise(self._promiseBatchQuery(idList))
	if self._minSendIntervalSeconds > 0 then
		self:_throttleUntilSettled(queryPromise, #idList)
	end

	queryPromise:Then(function(result)
		assert(type(result) == "table", "Bad result")

		for _, data in result do
			assert(type(data.Id) == "number", "Bad result[?].Id")

			if unresolvedMap[data.Id] then
				unresolvedMap[data.Id]:Resolve(data)
				unresolvedMap[data.Id] = nil
			end
		end

		for id, promise in unresolvedMap do
			self:_forgetPromise(id, promise)
			promise:Reject(string.format("[Aggregator] %s failed to get result for id %d", self._debugName, id))
		end
	end, function(err, ...)
		local text = string.format("[Aggregator] %s failed to get bulk result - %q", self._debugName, tostring(err))

		for id, promise in unresolvedMap do
			self:_forgetPromise(id, promise)
			promise:Reject(text, ...)
		end
	end)
end

-- The next send waits for this query to settle (a query that retries inside itself would
-- otherwise overlap the next one) and then for the interval, scaled by how full this batch was,
-- so a quiet stream of single ids goes out quickly while full batches stay spaced out.
function Aggregator._throttleUntilSettled<T>(self: Aggregator<T>, queryPromise: Promise.Promise<any>, idCount: number): ()
	self._isQueryInFlight = true
	queryPromise:Finally(function()
		if self._isDestroyed then
			return
		end

		self._isQueryInFlight = false
		self._nextSendAllowedTime = os.clock() + self._minSendIntervalSeconds * idCount / self._maxBatchSize

		if self._unsentCount > 0 then
			self._maid._queue = nil
			self:_queueBatchRequests()
		end
	end)
end

function Aggregator._forgetPromise<T>(self: Aggregator<T>, id: number, promise: Promise.Promise<T>): ()
	if self._promisesLruCache:get(id) == promise then
		self._promisesLruCache:delete(id)
	end
end

function Aggregator._resetQueue<T>(self: Aggregator<T>)
	local promiseMap = {}
	local takenCount = 0
	for id, promise in self._unsentPromises do
		if takenCount >= self._maxBatchSize then
			break
		end
		promiseMap[id] = promise
		takenCount += 1
	end

	for id in promiseMap do
		self._unsentPromises[id] = nil
	end
	self._unsentCount -= takenCount
	self._maid._queue = nil

	return promiseMap
end

function Aggregator._sendNextBatch<T>(self: Aggregator<T>): ()
	self:_sendBatchedPromises(self:_resetQueue())

	if self._unsentCount > 0 then
		self:_queueBatchRequests()
	end
end

function Aggregator._queueBatchRequests<T>(self: Aggregator<T>): ()
	if self._isQueryInFlight then
		return
	end

	local waitSeconds = self._nextSendAllowedTime - os.clock()
	if self._unsentCount >= self._maxBatchSize and waitSeconds <= 0 then
		self:_sendNextBatch()
		return
	end

	if self._maid._queue then
		return
	end

	local delaySeconds = math.max(self._batchDelaySeconds, waitSeconds)
	self._maid._queue = task.delay(delaySeconds, function()
		task.spawn(function()
			self:_sendNextBatch()
		end)
	end)
end

--[=[
	Cleans up the aggregator. Requests that were waiting to be sent are rejected.
]=]
function Aggregator.Destroy<T>(self: Aggregator<T>): ()
	self._isDestroyed = true

	local unsentPromises = self._unsentPromises
	self._unsentPromises = {}
	self._unsentCount = 0
	for _, promise in unsentPromises do
		promise:Reject()
	end

	BaseObject.Destroy(self :: any)
end

return Aggregator
