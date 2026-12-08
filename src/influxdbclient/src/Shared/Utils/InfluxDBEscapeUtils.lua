--!strict
--[=[
	@class InfluxDBEscapeUtils
]=]

local InfluxDBEscapeUtils = {}

export type EscapeTable = { [string]: string }

--[=[
	Creates a new escaper function for the given table.

	@param subTable EscapeTable
	@return (string) -> string
]=]
function InfluxDBEscapeUtils.createEscaper(subTable: EscapeTable): (string) -> string
	assert(type(subTable) == "table", "Bad subTable")

	local function replace(char)
		return subTable[char]
	end

	local gsubStr = "(["
	for char, _ in subTable do
		assert(#char == 1, "Bad char")

		gsubStr = gsubStr .. InfluxDBEscapeUtils._escapePattern(char)
	end
	gsubStr = gsubStr .. "])"

	return function(str: string): string
		return (string.gsub(str, gsubStr, replace))
	end
end

--[=[
	Creates a new escaper function for the given table, with quotes.

	@param subTable EscapeTable
	@return (string) -> string
]=]
function InfluxDBEscapeUtils.createQuotedEscaper(subTable: EscapeTable): (string) -> string
	assert(type(subTable) == "table", "Bad subTable")

	local escaper = InfluxDBEscapeUtils.createEscaper(subTable)

	return function(str: string)
		return string.format('"%s"', escaper(str))
	end
end

function InfluxDBEscapeUtils._escapePattern(str: string): string
	return (
		str:gsub("%%", "%%%%")
			:gsub("^%^", "%%^")
			:gsub("%$$", "%%$")
			:gsub("%(", "%%(")
			:gsub("%)", "%%)")
			:gsub("%.", "%%.")
			:gsub("%[", "%%[")
			:gsub("%]", "%%]")
			:gsub("%*", "%%*")
			:gsub("%+", "%%+")
			:gsub("%-", "%%-")
			:gsub("%?", "%%?")
	)
end

InfluxDBEscapeUtils.measurement = InfluxDBEscapeUtils.createEscaper({
	[","] = "\\,",
	[" "] = "\\ ",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
	["\\"] = "\\\\", -- not sure about this, is this part of spec?
})

InfluxDBEscapeUtils.quoted = InfluxDBEscapeUtils.createQuotedEscaper({
	['"'] = '\\"',
	["\\"] = "\\\\",
})

InfluxDBEscapeUtils.tag = InfluxDBEscapeUtils.createEscaper({
	[","] = "\\,",
	[" "] = "\\ ",
	["="] = "\\=",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
	["\\"] = "\\\\", -- not sure about this, is this part of spec?
})

return InfluxDBEscapeUtils
