--!strict
--[=[
	Shared helpers for the metricutils specs.

	@class MetricUnitTestUtils
]=]

local require = require(script.Parent.loader).load(script)

local MetricUnit = require("MetricUnit")

local MetricUnitTestUtils = {}

--[=[
	`text` with the no-break space formatting puts between a number and its unit written as a plain space, so
	expectations can be written with ordinary spaces.

	@param text string
	@return string
]=]
function MetricUnitTestUtils.plain(text: string): string
	return (string.gsub(text, "\u{00A0}", " "))
end

--[=[
	[MetricUnit.format], with no-break spaces written as plain spaces.

	@param value MetricUnit | MetricUnitData
	@param options FormatOptions? -- untyped, so a unit only a game's own system declares can be named
	@return string
]=]
function MetricUnitTestUtils.format(value: any, options: any?): string
	return MetricUnitTestUtils.plain(MetricUnit.format(value, options))
end

--[=[
	[MetricUnit.parse], erroring with the parse message when the text does not read.

	@param text string
	@param kind (KindName | Dimensions)?
	@param options ParseOptions?
	@return MetricUnit
]=]
function MetricUnitTestUtils.parse(text: string, kind: any?, options: any?): MetricUnit.MetricUnit
	local value, err = MetricUnit.parse(text, kind, options)
	if not value then
		error(string.format("could not parse %q: %s", text, tostring(err)))
	end
	return value
end

return MetricUnitTestUtils
