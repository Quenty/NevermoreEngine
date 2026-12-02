--!strict
--[=[
	@class PerformanceUtils
]=]

local require = require(script.Parent.loader).load(script)

local String = require("String")

local DEFAULT_SITE_RANKING_LIMIT = 8
local MAX_DUMPED_STACK_TRACES = 5
local SKIP_SITE_PATTERNS = {
	"PerformanceUtils",
	"Maid%.lua",
	"Maid:",
	"BaseObject%.lua",
	"BaseObject:",
}

local PerformanceUtils = {}

type Formatter = (number) -> string
export type CounterData = {
	total: number,
	formatter: Formatter,
}
export type ProfilerStamp = {
	label: string,
	startTime: number,
}

--[=[
	One construction site in [PerformanceUtils.getLifetimeSiteRanking].

	@interface LifetimeSiteRank
	.site string
	.count number -- Objects from this site still alive
	.delta number -- Change in `count` since the previous ranking or dump
	@within PerformanceUtils
]=]
export type LifetimeSiteRank = {
	site: string,
	count: number,
	delta: number,
}

local profilerStampList: { ProfilerStamp } = {}
local counterByLabel: { [string]: CounterData } = {}
local stackTraceCountsByObject = {}
local lifetimeDumpByLabelByObject = setmetatable({}, { __mode = "k" })
local siteCountMapByLabel: { [string]: { [string]: number } } = {}
local lastSiteCountMapByLabel: { [string]: { [string]: number } } = {}

--[=[
	Starts timing `label`. Time until the matching [PerformanceUtils.profileTimeEnd] is added to the
	label's counter.

	@param label string
	@return () -> () -- Ends the timing
]=]
function PerformanceUtils.profileTimeBegin(label: string): () -> ()
	table.insert(profilerStampList, {
		label = label,
		startTime = os.clock(),
	})

	return function()
		PerformanceUtils.profileTimeEnd()
	end
end

--[=[
	Ends the most recent [PerformanceUtils.profileTimeBegin].
]=]
function PerformanceUtils.profileTimeEnd(): ()
	local value = table.remove(profilerStampList)
	if value then
		PerformanceUtils.incrementCounter(value.label, os.clock() - value.startTime)
	end
end

--[=[
	Adds `amount` (default 1) to a counter.

	@param label string
	@param amount number?
	@return () -> () -- Undoes the increment
]=]
function PerformanceUtils.incrementCounter(label: string, amount: number?): () -> ()
	local change = amount or 1
	PerformanceUtils.getOrCreateCounter(label).total += change

	return function()
		PerformanceUtils.getOrCreateCounter(label).total -= change
	end
end

--[=[
	Returns a counter's current total.

	@param label string
	@return number
]=]
function PerformanceUtils.readCounter(label: string): number
	return PerformanceUtils.getOrCreateCounter(label).total
end

--[=[
	Returns the counter for `label`, creating it at zero if needed.

	@param label string
	@return CounterData
]=]
function PerformanceUtils.getOrCreateCounter(label: string): CounterData
	assert(type(label) == "string", "Bad label")

	local data = counterByLabel[label]
	if data then
		return data
	else
		local created: CounterData = {
			total = 0,
			formatter = tostring :: any,
		}
		counterByLabel[label] = created
		return created
	end
end

--[=[
	Sets how [PerformanceUtils.printAll] formats a counter's total.

	@param label string
	@param formatter (number) -> string
]=]
function PerformanceUtils.setLabelFormat(label: string, formatter: Formatter)
	PerformanceUtils.getOrCreateCounter(label).formatter = formatter
end

--[=[
	Formats a time in seconds as milliseconds.

	@param value number
	@return string
]=]
function PerformanceUtils.formatAsMilliseconds(value: number): string
	return value * 1000 .. " ms"
end

--[=[
	Formats a count as a number of calls.

	@param value number
	@return string
]=]
function PerformanceUtils.formatAsCalls(value: number): string
	return String.addCommas(value) .. " calls"
end

--[=[
	Wraps `object[method]` so each call increments the `label` counter.

	@param label string
	@param object table
	@param method string
]=]
function PerformanceUtils.countCalls(label: string, object: any, method: string): ()
	PerformanceUtils.setLabelFormat(label, PerformanceUtils.formatAsCalls)

	local original = object[method]
	object[method] = function(...)
		PerformanceUtils.incrementCounter(label, 1)

		return original(...)
	end
end

--[=[
	Counts calls to every function in `library`, each under `<prefix>_<key>`.

	@param prefix string
	@param library table
]=]
function PerformanceUtils.countLibraryCalls(prefix: string, library: any): ()
	for key, value in library do
		if type(value) == "function" then
			PerformanceUtils.countCalls(prefix .. "_" .. key, library, key)
		end
	end
end

--[=[
	Wraps `object[method]` to count its calls and the time spent in it.

	@param label string
	@param object table
	@param method string
]=]
function PerformanceUtils.countCallTime(label: string, object: any, method: string): ()
	PerformanceUtils.setLabelFormat(label, PerformanceUtils.formatAsMilliseconds)
	PerformanceUtils.countCalls(label .. "_calls", object, method)

	local original = object[method]
	object[method] = function(...)
		PerformanceUtils.incrementCounter(label .. "_calls", 1)
		PerformanceUtils.profileTimeBegin(label)
		local values = table.pack(original(...))
		PerformanceUtils.profileTimeEnd()

		return unpack(values, 1, values.n)
	end
end

--[=[
	Counts calls to a class's `new` and `Destroy`, and reports the difference as `<label>_total`.

	@param label string
	@param object table
]=]
function PerformanceUtils.countObject(label: string, object: any): ()
	PerformanceUtils.countCalls(label .. "_new", object, "new")
	PerformanceUtils.countCalls(label .. "_destroy", object, "Destroy")
	PerformanceUtils.setLabelFormat(label .. "_total", function()
		return tostring(
			PerformanceUtils.readCounter(label .. "_new") - PerformanceUtils.readCounter(label .. "_destroy")
		)
	end)
end

--[=[
	Turns a construction traceback into a short "who created this" label.
	Skips instrumentation / Maid / BaseObject frames so owners like DamagePartClient
	or PipToolWheelServiceClient surface.

	@param traceback string
	@return string
]=]
function PerformanceUtils.summarizeConstructionSite(traceback: string): string
	assert(type(traceback) == "string", "Bad traceback")

	for frame in string.gmatch(traceback, "[^\r\n]+") do
		if not PerformanceUtils._shouldSkipSiteFrame(frame) then
			local scriptPath: string?
			local line: string?
			local funcName: string?
			scriptPath, line, funcName = string.match(frame, "^(.-):(%d+)%s+function%s+(.+)$")
			if not scriptPath then
				scriptPath, line = string.match(frame, "^(.-):(%d+)$")
			end
			if scriptPath and line then
				local shortName = string.match(scriptPath, "([^/%.]+)$") or scriptPath
				if funcName then
					return string.format("%s:%s %s", shortName, line, funcName)
				end
				return string.format("%s:%s", shortName, line)
			end
		end
	end

	return "(unknown)"
end

--[=[
	Returns live construction-site counts for a label previously passed to
	[PerformanceUtils.trackObjectLifetime].

	@param label string
	@return { [string]: number }
]=]
function PerformanceUtils.getLifetimeSiteCounts(label: string): { [string]: number }
	assert(type(label) == "string", "Bad label")
	return siteCountMapByLabel[label] or {}
end

--[=[
	Ranked live construction sites for a tracked label, with deltas since the
	previous ranking/dump for that label.

	@param label string
	@param limit number?
	@return { LifetimeSiteRank }
]=]
function PerformanceUtils.getLifetimeSiteRanking(label: string, limit: number?): { LifetimeSiteRank }
	assert(type(label) == "string", "Bad label")

	local counts: { [string]: number } = siteCountMapByLabel[label] or {}
	local lastCounts: { [string]: number } = lastSiteCountMapByLabel[label] or {}
	local ranked: { LifetimeSiteRank } = {}

	for site, count in counts do
		table.insert(ranked, {
			site = site,
			count = count,
			delta = count - (lastCounts[site] or 0),
		})
	end

	table.sort(ranked, function(a, b)
		if a.count == b.count then
			return a.delta > b.delta
		end
		return a.count > b.count
	end)

	lastSiteCountMapByLabel[label] = table.clone(counts)

	local maxShow = if type(limit) == "number" then math.max(0, limit) else DEFAULT_SITE_RANKING_LIMIT
	local shownList = {}
	for index = 1, math.min(#ranked, maxShow) do
		shownList[index] = ranked[index]
	end
	return shownList
end

--[=[
	Tracks objects constructed after this method is called, grouped by construction stack.
	Cleanup aliases such as `DoCleaning`, `Disconnect`, or `Kill` are rebound to the
	instrumented `Destroy` method.

	Unlike [PerformanceUtils.countObject], cleanup of objects constructed before recording
	does not make the live total negative.

	Also classifies live objects by construction site via
	[PerformanceUtils.summarizeConstructionSite] for per-owner Maid/object tracking.

	@param label string
	@param object table
	@param cleanupAliases { string }?
	@return () -> ()
]=]
function PerformanceUtils.trackObjectLifetime(label: string, object: any, cleanupAliases: { string }?): () -> ()
	assert(type(label) == "string", "Bad label")
	assert(type(object) == "table", "Bad object")
	assert(type(object.new) == "function", "Object has no new constructor")
	assert(type(object.Destroy) == "function", "Object has no Destroy method")

	local dumpByLabel = lifetimeDumpByLabelByObject[object]
	if dumpByLabel then
		local existing = dumpByLabel[label]
		if existing then
			PerformanceUtils._bindCleanupAliases(object, cleanupAliases)
			return existing
		end
	else
		dumpByLabel = {}
		lifetimeDumpByLabelByObject[object] = dumpByLabel
	end

	local countByStackTrace: { [string]: number } = {}
	local liveStackTraceByObject = setmetatable({}, { __mode = "k" })
	local lastCountByStackTrace: { [string]: number } = {}
	local liveSiteByObject = setmetatable({}, { __mode = "k" })
	siteCountMapByLabel[label] = siteCountMapByLabel[label] or {}
	lastSiteCountMapByLabel[label] = lastSiteCountMapByLabel[label] or {}

	local originalNew = object.new
	object.new = function(...)
		local self = originalNew(...)
		local trace = debug.traceback()
		local site = PerformanceUtils.summarizeConstructionSite(trace)

		PerformanceUtils.incrementCounter(label .. "_new")
		countByStackTrace[trace] = (countByStackTrace[trace] or 0) + 1
		liveStackTraceByObject[self] = trace
		liveSiteByObject[self] = site
		PerformanceUtils._adjustSiteCount(label, site, 1)

		return self
	end

	local originalDestroy = object.Destroy
	object.Destroy = function(self, ...)
		local trace = liveStackTraceByObject[self]
		if trace then
			liveStackTraceByObject[self] = nil
			PerformanceUtils.incrementCounter(label .. "_destroy")

			local remaining = (countByStackTrace[trace] or 0) - 1
			if remaining > 0 then
				countByStackTrace[trace] = remaining
			else
				countByStackTrace[trace] = nil
			end
		end

		local site = liveSiteByObject[self]
		if site then
			liveSiteByObject[self] = nil
			PerformanceUtils._adjustSiteCount(label, site, -1)
		end

		return originalDestroy(self, ...)
	end

	PerformanceUtils._bindCleanupAliases(object, cleanupAliases)
	PerformanceUtils.setLabelFormat(label .. "_new", PerformanceUtils.formatAsCalls)
	PerformanceUtils.setLabelFormat(label .. "_destroy", PerformanceUtils.formatAsCalls)
	PerformanceUtils.setLabelFormat(label .. "_total", function()
		return tostring(
			PerformanceUtils.readCounter(label .. "_new") - PerformanceUtils.readCounter(label .. "_destroy")
		)
	end)

	local function dump()
		local retainedStackTraceList = {}
		for stackTrace in countByStackTrace do
			table.insert(retainedStackTraceList, stackTrace)
		end

		table.sort(retainedStackTraceList, function(a, b)
			return countByStackTrace[a] > countByStackTrace[b]
		end)

		local toShow = math.min(#retainedStackTraceList, MAX_DUMPED_STACK_TRACES)
		if toShow == 0 then
			print("No tracked objects retained")
		end

		for index = 1, toShow do
			local stackTrace = retainedStackTraceList[index]
			local count = countByStackTrace[stackTrace]
			local delta = count - (lastCountByStackTrace[stackTrace] or 0)

			print(string.format("Retained %d (%+d since previous dump)", count, delta))
			print(stackTrace)
		end

		lastCountByStackTrace = table.clone(countByStackTrace)
	end

	dumpByLabel[label] = dump
	return dump
end

--[=[
	Tracks live objects of a class by construction stack.

	@param object table
	@return () -> () -- Prints the stacks whose live count grew since the last call
]=]
function PerformanceUtils.trackObjectConstruction(object: any): () -> ()
	local originalNew = object.new
	object.new = function(...)
		local self = originalNew(...)

		-- HACK for observables
		local trace = debug.traceback()

		local countByStackTrace = stackTraceCountsByObject[object]
		if not countByStackTrace then
			countByStackTrace = {}
			stackTraceCountsByObject[object] = countByStackTrace
		end

		countByStackTrace[trace] = (countByStackTrace[trace] or 0) + 1
		rawset(self, "_performanceStackTrace", trace)

		return self
	end

	local originalDestroy = object.Destroy
	object.Destroy = function(self, ...)
		local trace = rawget(self, "_performanceStackTrace")
		if trace then
			local countByStackTrace = stackTraceCountsByObject[object]
			if not countByStackTrace then
				countByStackTrace = {}
				stackTraceCountsByObject[object] = countByStackTrace
			end

			countByStackTrace[trace] = (countByStackTrace[trace] or 0) - 1
			if countByStackTrace[trace] <= 0 then
				countByStackTrace[trace] = nil
			end
		end

		return originalDestroy(self, ...)
	end

	local lastCountByStackTrace = {}

	return function()
		local countByStackTrace = stackTraceCountsByObject[object]
		if not countByStackTrace then
			return
		end

		local leakedStackTraceList = {}
		for stackTrace, _ in countByStackTrace do
			table.insert(leakedStackTraceList, stackTrace)
		end

		table.sort(leakedStackTraceList, function(a, b)
			return countByStackTrace[a] > countByStackTrace[b]
		end)
		local toShow = math.clamp(#leakedStackTraceList, 0, MAX_DUMPED_STACK_TRACES)

		for index = 1, toShow do
			local stackTrace = leakedStackTraceList[index]
			local count = countByStackTrace[stackTrace]
			local lastCount = lastCountByStackTrace[stackTrace] or 0
			local delta = count - lastCount

			if delta > 0 then
				print(string.format("Added %d to total of %d", delta, count))
				print(stackTrace)
			end
		end

		lastCountByStackTrace = table.clone(countByStackTrace)
	end
end

--[=[
	Prints all counters to output.
]=]
function PerformanceUtils.printAll(): ()
	local labelList = {}
	for label, _ in counterByLabel do
		table.insert(labelList, label)
	end
	table.sort(labelList)

	for _, label in labelList do
		local data = counterByLabel[label]

		print(label, data.formatter(data.total))
	end
end

function PerformanceUtils._bindCleanupAliases(object: any, cleanupAliases: { string }?)
	if not cleanupAliases then
		return
	end

	for _, alias in cleanupAliases do
		assert(type(object[alias]) == "function", string.format("Bad cleanup alias %q", alias))
		object[alias] = object.Destroy
	end
end

function PerformanceUtils._shouldSkipSiteFrame(frame: string): boolean
	for _, pattern in SKIP_SITE_PATTERNS do
		if string.find(frame, pattern) then
			return true
		end
	end
	return false
end

function PerformanceUtils._adjustSiteCount(label: string, site: string, delta: number)
	local counts = siteCountMapByLabel[label]
	if not counts then
		counts = {}
		siteCountMapByLabel[label] = counts
	end

	local nextCount = (counts[site] or 0) + delta
	if nextCount > 0 then
		counts[site] = nextCount
	else
		counts[site] = nil
	end
end

return PerformanceUtils
