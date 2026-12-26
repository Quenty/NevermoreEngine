--!strict
--[=[
	NumberLocalizationUtils script from Roblox's player scripts in handling the leaderboard.

	Example locale-sensitive number formatting:
	https://docs.oracle.com/cd/E19455-01/806-0169/overview-9/index.html

	Locale specification:
	[DECIMAL_SEPARATOR] = string for decimal point, if needed
	[GROUP_DELIMITER] = string for groupings of numbers left of the decimal
	List section = abbreviations for language, in increasing order

	Missing features in this code:
	- No support for differences in number of digits per GROUP_DELIMITER.
	Some Chinese dialects group by 10000 instead of 1000.
	- No support for variable differences in number of digits per GROUP_DELIMITER.
	Indian natural language groups the first 3 to left of decimal, then every 2 after that.

	See https://en.wikipedia.org/wiki/Decimal_separator#Digit_grouping


	@class NumberLocalizationUtils
]=]

local require = require(script.Parent.loader).load(script)

local ResolveLocaleUtils = require("ResolveLocaleUtils")
local RoundingBehaviourTypes = require("RoundingBehaviourTypes")

local DEFAULT_LOCALE = "en-us"

-- Each abbreviation entry is {baseValue, suffix}
type AbbreviationEntry = { any }

-- Named string fields + numeric indexer: Luau can represent this as a single coherent type.
type LocaleInfo = {
	decimalSeparator: string,
	groupDelimiter: string?,
	[number]: AbbreviationEntry,
}

local LOCALE_INFO_BY_LOCALE: { [string]: LocaleInfo } = {}

LOCALE_INFO_BY_LOCALE["en-us"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "K" },
	{ 1e6, "M" },
	{ 1e9, "B" },
}

LOCALE_INFO_BY_LOCALE["es-es"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " mil" },
	{ 1e6, " M" },
}

LOCALE_INFO_BY_LOCALE["fr-fr"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " k" },
	{ 1e6, " M" },
	{ 1e9, " Md" },
}

LOCALE_INFO_BY_LOCALE["de-de"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " Tsd." },
	{ 1e6, " Mio." },
	{ 1e9, " Mrd." },
}

LOCALE_INFO_BY_LOCALE["pt-br"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " mil" },
	{ 1e6, " mi" },
	{ 1e9, " bi" },
}

LOCALE_INFO_BY_LOCALE["zh-cn"] = {
	decimalSeparator = ".",
	groupDelimiter = ",", -- Chinese commonly uses 3 digit groupings, despite 10000s rule
	{ 1, "" },
	{ 1e3, "千" },
	{ 1e4, "万" },
	{ 1e8, "亿" },
}

LOCALE_INFO_BY_LOCALE["zh-cjv"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "千" },
	{ 1e4, "万" },
	{ 1e8, "亿" },
}

LOCALE_INFO_BY_LOCALE["zh-tw"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "千" },
	{ 1e4, "萬" },
	{ 1e8, "億" },
}

LOCALE_INFO_BY_LOCALE["ko-kr"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "천" },
	{ 1e4, "만" },
	{ 1e8, "억" },
}

LOCALE_INFO_BY_LOCALE["ja-jp"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "千" },
	{ 1e4, "万" },
	{ 1e8, "億" },
}

LOCALE_INFO_BY_LOCALE["it-it"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " mila" },
	{ 1e6, " Mln" },
	{ 1e9, " Mld" },
}

LOCALE_INFO_BY_LOCALE["ru-ru"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " тыс" },
	{ 1e6, " млн" },
	{ 1e9, " млрд" },
}

LOCALE_INFO_BY_LOCALE["id-id"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " rb" },
	{ 1e6, " jt" },
	{ 1e9, " M" },
}

LOCALE_INFO_BY_LOCALE["vi-vn"] = {
	decimalSeparator = ".",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " N" },
	{ 1e6, " Tr" },
	{ 1e9, " T" },
}

LOCALE_INFO_BY_LOCALE["th-th"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, " พ" },
	{ 1e4, " ม" },
	{ 1e5, " ส" },
	{ 1e6, " ล" },
}

LOCALE_INFO_BY_LOCALE["tr-tr"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " B" },
	{ 1e6, " Mn" },
	{ 1e9, " Mr" },
}

LOCALE_INFO_BY_LOCALE["pl-pl"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " tys." },
	{ 1e6, " mln" },
	{ 1e9, " mld" },
}

-- Arabic. tostring(number) emits Western (Latin) digits, so Western separators are paired with the
-- Arabic compact-scale words. (CLDR `ar` defaults to Arabic-Indic digits + "٬"/"٫" grouping; that
-- digit shaping isn't modeled here, so we keep the Latin-digit convention the rest of this file uses.)
LOCALE_INFO_BY_LOCALE["ar"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, " ألف" },
	{ 1e6, " مليون" },
	{ 1e9, " مليار" },
}

LOCALE_INFO_BY_LOCALE["bg-bg"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " хил." },
	{ 1e6, " млн." },
	{ 1e9, " млрд." },
}

LOCALE_INFO_BY_LOCALE["bn-bd"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, " হা" },
	{ 1e5, " লা" },
	{ 1e7, " কো" },
}

LOCALE_INFO_BY_LOCALE["cs-cz"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " tis." },
	{ 1e6, " mil." },
	{ 1e9, " mld." },
}

LOCALE_INFO_BY_LOCALE["el-gr"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " χιλ." },
	{ 1e6, " εκ." },
	{ 1e9, " δισ." },
}

LOCALE_INFO_BY_LOCALE["fi-fi"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " t." },
	{ 1e6, " milj." },
	{ 1e9, " mrd." },
}

LOCALE_INFO_BY_LOCALE["fil-ph"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "K" },
	{ 1e6, "M" },
	{ 1e9, "B" },
}

LOCALE_INFO_BY_LOCALE["hi-in"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, " हज़ार" },
	{ 1e5, " लाख" },
	{ 1e7, " क॰" },
	{ 1e9, " अ॰" },
	{ 1e11, " ख॰" },
}

LOCALE_INFO_BY_LOCALE["hu-hu"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " E" },
	{ 1e6, " M" },
	{ 1e9, " Mrd" },
}

LOCALE_INFO_BY_LOCALE["kk-kz"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " мың" },
	{ 1e6, " млн" },
	{ 1e9, " млрд" },
}

LOCALE_INFO_BY_LOCALE["km-kh"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "ពាន់" },
	{ 1e6, " លាន" },
	{ 1e9, " ប៊ីលាន" },
}

LOCALE_INFO_BY_LOCALE["lv-lv"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " tūkst." },
	{ 1e6, " milj." },
	{ 1e9, " mljrd." },
}

LOCALE_INFO_BY_LOCALE["ms-my"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, "K" },
	{ 1e6, "J" },
	{ 1e9, "B" },
}

LOCALE_INFO_BY_LOCALE["my-mm"] = {
	decimalSeparator = ".",
	groupDelimiter = ",",
	{ 1, "" },
	{ 1e3, " ထောင်" },
	{ 1e4, " သောင်း" },
	{ 1e5, " သိန်း" },
	{ 1e6, " သန်း" },
	{ 1e7, " ကုဋေ" },
}

LOCALE_INFO_BY_LOCALE["nb-no"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, "k" },
	{ 1e6, " mill." },
	{ 1e9, " mrd." },
}

LOCALE_INFO_BY_LOCALE["nl-nl"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, "K" },
	{ 1e6, " mln." },
	{ 1e9, " mld." },
}

LOCALE_INFO_BY_LOCALE["ro-ro"] = {
	decimalSeparator = ",",
	groupDelimiter = ".",
	{ 1, "" },
	{ 1e3, " K" },
	{ 1e6, " mil." },
	{ 1e9, " mld." },
}

LOCALE_INFO_BY_LOCALE["sk-sk"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " tis." },
	{ 1e6, " mil." },
	{ 1e9, " mld." },
}

LOCALE_INFO_BY_LOCALE["sq-al"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " mijë" },
	{ 1e6, " mln" },
	{ 1e9, " mld" },
}

LOCALE_INFO_BY_LOCALE["sv-se"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " tn" },
	{ 1e6, " mn" },
	{ 1e9, " md" },
}

LOCALE_INFO_BY_LOCALE["uk-ua"] = {
	decimalSeparator = ",",
	groupDelimiter = " ",
	{ 1, "" },
	{ 1e3, " тис." },
	{ 1e6, " млн" },
	{ 1e9, " млрд" },
}

local NumberLocalizationUtils = {}

--[=[
	Formats the number with the locale's group delimiters.

	@param number number
	@param locale string
	@return string
]=]
function NumberLocalizationUtils.localize(number: number, locale: string): string
	if number == 0 then
		return "0"
	end

	local localeInfo = NumberLocalizationUtils._resolveLocaleInfoOrDefault(locale)

	local matchedInteger, fractionPart = string.match(tostring(number), "^(%-?%d+)%.(%d+)$")
	local integerPart: string = matchedInteger or tostring(number)

	if localeInfo.groupDelimiter then
		integerPart = NumberLocalizationUtils._addGroupDelimiters(integerPart, localeInfo.groupDelimiter)
	end

	if fractionPart then
		return integerPart .. localeInfo.decimalSeparator .. fractionPart
	end

	return integerPart
end

--[=[
	Abbreviates the number to a truncated amount in a localized way.

	```lua
	print(NumberLocalizationUtils.abbreviate(2500, "en-us", RoundingBehaviourTypes.ROUND_TO_CLOSEST, 3)) --> 2.5k
	```

	@param number number
	@param locale string
	@param roundingBehaviourType RoundingBehaviourType?
	@param numSignificantDigits number?
	@return string
]=]
function NumberLocalizationUtils.abbreviate(
	number: number,
	locale: string,
	roundingBehaviourType: RoundingBehaviourTypes.RoundingBehaviourType?,
	numSignificantDigits: number?
): string
	assert(type(number) == "number", "Bad number")
	local roundingBehavior: RoundingBehaviourTypes.RoundingBehaviourType = roundingBehaviourType
		or RoundingBehaviourTypes.ROUND_TO_CLOSEST :: RoundingBehaviourTypes.RoundingBehaviourType
	local significantDigits = numSignificantDigits or 3

	-- RoundingBehaviourTypes.NONE is "none" at runtime; the exported RoundingBehaviourType
	-- union spells it "None" (upstream casing inconsistency we cannot change here).
	if roundingBehavior == (RoundingBehaviourTypes.NONE :: any) then
		return NumberLocalizationUtils.localize(number, locale)
	end

	if number == 0 then
		return "0"
	end

	local localeInfo = NumberLocalizationUtils._resolveLocaleInfoOrDefault(locale)

	-- select which denomination we are going to use
	local denominationEntry: any = NumberLocalizationUtils._findDenominationEntry(localeInfo, number, roundingBehavior)
	local baseValue: number = denominationEntry[1]
	local symbol: string = denominationEntry[2]

	-- Round to required significant digits
	local significantQuotient =
		NumberLocalizationUtils._roundToSignificantDigits(number / baseValue, significantDigits, roundingBehavior)

	-- trim decimal points
	local trimmedQuotientString
	local symbolsAboveDecimal = math.ceil(math.log10(significantQuotient))
	local maxDecimals = math.max(1, significantDigits - symbolsAboveDecimal)
	local trimmedQuotient
	local roundingFactor = 10 ^ maxDecimals
	if roundingBehavior == (RoundingBehaviourTypes.TRUNCATE :: RoundingBehaviourTypes.RoundingBehaviourType) then
		trimmedQuotient = math.modf(significantQuotient * roundingFactor) / roundingFactor
	elseif
		roundingBehavior == RoundingBehaviourTypes.ROUND_TO_CLOSEST :: RoundingBehaviourTypes.RoundingBehaviourType
	then
		trimmedQuotient = math.floor(significantQuotient * roundingFactor + 0.5) / roundingFactor
	else
		error(
			string.format(
				"[NumberLocalizationUtils.abbreviate] - Unknown roundingBehaviourType %q",
				tostring(roundingBehavior)
			)
		)
	end

	trimmedQuotientString = tostring(trimmedQuotient)

	-- Split the string into integer and fraction parts
	local decimalPointIndex = NumberLocalizationUtils._findDecimalPointIndex(trimmedQuotientString)
	local integerPart = string.sub(trimmedQuotientString, 1, decimalPointIndex - 1)
	local fractionPart = string.sub(trimmedQuotientString, decimalPointIndex + 1, #trimmedQuotientString)

	-- Add group delimiters to integer part
	if localeInfo.groupDelimiter then
		integerPart = NumberLocalizationUtils._addGroupDelimiters(integerPart, localeInfo.groupDelimiter)
	end

	if #fractionPart > 0 then
		return integerPart .. localeInfo.decimalSeparator .. fractionPart .. symbol
	else
		return integerPart .. symbol
	end
end

-- Resolve a locale id to its formatting info. The runtime passes a full Roblox locale id (e.g.
-- "es-es", "pt-br", "zh-hant"); when there's no exact entry, fall back to the language subtag so a
-- regional variant lands on its closest same-language match ("es-mx" -> "es-es", "fr-ca" -> "fr-fr",
-- "en-gb" -> "en-us") instead of the wrong-language default. Chinese is script-sensitive (Simplified
-- and Traditional abbreviate differently), so its variant is chosen explicitly. Returns nil only when
-- no entry shares the language — callers then fall back to DEFAULT_LOCALE.
function NumberLocalizationUtils._resolveLocaleInfo(locale: string?): LocaleInfo?
	local key = ResolveLocaleUtils.resolveClosestKey(locale, LOCALE_INFO_BY_LOCALE)
	return if key then LOCALE_INFO_BY_LOCALE[key] else nil
end

-- Resolve to a usable LocaleInfo, warning and falling back to the default locale
-- when the requested one is unknown. Always returns a value, so callers do not
-- have to nil-check.
function NumberLocalizationUtils._resolveLocaleInfoOrDefault(locale: string?): LocaleInfo
	local localeInfo = NumberLocalizationUtils._resolveLocaleInfo(locale)
	if localeInfo then
		return localeInfo
	end

	warn(
		string.format(
			"[NumberLocalizationUtils] - Locale not found: '%s', reverting to '%s' instead.",
			tostring(locale),
			DEFAULT_LOCALE
		)
	)
	return LOCALE_INFO_BY_LOCALE[DEFAULT_LOCALE]
end

function NumberLocalizationUtils._findDecimalPointIndex(numberStr: string): number
	return string.find(numberStr, "%.") or #numberStr + 1
end

-- Find the base 10 offset needed to make 0.1 <= abs(number) < 1
function NumberLocalizationUtils._findDecimalOffset(number: number): number
	if number == 0 then
		return 0
	end

	local offsetToOnesRange = math.floor(math.log10(math.abs(number)))
	return -(offsetToOnesRange + 1) -- Offset one more (or less) digit
end

function NumberLocalizationUtils._roundToSignificantDigits(
	number: number,
	significantDigits: number,
	roundingBehaviourType: RoundingBehaviourTypes.RoundingBehaviourType
): number
	local offset = NumberLocalizationUtils._findDecimalOffset(number)
	local multiplier = 10 ^ (significantDigits + offset)
	local significand
	if roundingBehaviourType == (RoundingBehaviourTypes.TRUNCATE :: RoundingBehaviourTypes.RoundingBehaviourType) then
		significand = math.modf(number * multiplier)
	else
		significand = math.floor(number * multiplier + 0.5)
	end
	return significand / multiplier
end

function NumberLocalizationUtils._addGroupDelimiters(numberStr: string, delimiter: string): string
	local formatted = numberStr
	local delimiterSubStr = string.format("%%1%s%%2", delimiter)
	while true do
		local nextFormatted, replacedCount = string.gsub(formatted, "^(-?%d+)(%d%d%d)", delimiterSubStr)
		formatted = nextFormatted
		if replacedCount == 0 then
			break
		end
	end
	return formatted
end

-- localeInfo is typed `any` because the `[number]` indexer on LocaleInfo returns
-- AbbreviationEntry? (optional), requiring nil-checks the original code doesn't do.
function NumberLocalizationUtils._findDenominationEntry(
	localeInfo: any,
	number: number,
	roundingBehaviourType: RoundingBehaviourTypes.RoundingBehaviourType
): any
	local denominationEntry = localeInfo[1] -- Default to base denominations
	local absOfNumber = math.abs(number)
	for index = #localeInfo, 2, -1 do
		local entry = localeInfo[index]
		local baseValue: number
		if roundingBehaviourType == RoundingBehaviourTypes.TRUNCATE :: RoundingBehaviourTypes.RoundingBehaviourType then
			baseValue = entry[1]
		else
			baseValue = entry[1] - localeInfo[index - 1][1] / 2
		end
		if baseValue <= absOfNumber then
			denominationEntry = entry
			break
		end
	end
	return denominationEntry
end

return NumberLocalizationUtils
