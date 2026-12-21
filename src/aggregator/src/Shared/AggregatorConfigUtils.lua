--!strict
--[=[
	Creates the config an [Aggregator] is constructed with.

	@class AggregatorConfigUtils
]=]

local AggregatorConfigUtils = {}

--[=[
	@interface AggregatorConfig
	.debugName string -- Name used in error messages
	.maxBatchSize number -- Most ids sent in one query
	.batchDelaySeconds number -- How long requests are collected before a batch is sent
	.minSendIntervalSeconds number -- For endpoints that throttle: how long to wait after a full batch's query settles before the next send, scaled down for smaller batches. While above 0, one query is in flight at a time
	@within AggregatorConfigUtils
]=]
export type AggregatorConfig = {
	debugName: string,
	maxBatchSize: number,
	batchDelaySeconds: number,
	minSendIntervalSeconds: number,
}

export type PartialAggregatorConfig = {
	debugName: string,
	maxBatchSize: number?,
	batchDelaySeconds: number?,
	minSendIntervalSeconds: number?,
}

--[=[
	Creates a config, filling in defaults: batches of up to 200 ids, sent 0.1 seconds after the first
	request, with no minimum time between sends.

	@param config PartialAggregatorConfig
	@return AggregatorConfig
]=]
function AggregatorConfigUtils.createAggregatorConfig(config: PartialAggregatorConfig): AggregatorConfig
	assert(type(config) == "table", "Bad config")
	assert(type(config.debugName) == "string", "Bad debugName")
	assert(
		config.maxBatchSize == nil or (type(config.maxBatchSize) == "number" and config.maxBatchSize >= 1),
		"Bad maxBatchSize"
	)
	assert(
		config.batchDelaySeconds == nil
			or (type(config.batchDelaySeconds) == "number" and config.batchDelaySeconds >= 0),
		"Bad batchDelaySeconds"
	)
	assert(
		config.minSendIntervalSeconds == nil
			or (type(config.minSendIntervalSeconds) == "number" and config.minSendIntervalSeconds >= 0),
		"Bad minSendIntervalSeconds"
	)

	return {
		debugName = config.debugName,
		maxBatchSize = config.maxBatchSize or 200,
		batchDelaySeconds = config.batchDelaySeconds or 0.1,
		minSendIntervalSeconds = config.minSendIntervalSeconds or 0,
	}
end

return AggregatorConfigUtils
