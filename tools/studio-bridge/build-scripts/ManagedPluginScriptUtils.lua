--!strict
--[=[
	How a managed plugin's scripts are changed to run the way Studio runs an
	installed plugin's. `transform-managed-plugin.lua` applies it with Lune, so
	it requires nothing and touches no Instances.

	@class ManagedPluginScriptUtils
]=]

-- The studio-bridge plugin parents this module to its Plugin
local PROXY_PROVIDER_NAME = "ManagedPluginProxyProvider"

local ManagedPluginScriptUtils = {}

ManagedPluginScriptUtils.PROXY_LINE = `local plugin = require(plugin.{PROXY_PROVIDER_NAME})(script)`

--[=[
	Whether Studio would run a script of this kind in an installed plugin. Those
	are the scripts that become `RunContext` `Plugin` Scripts.

	@param className string
	@param runContext string -- The script's `RunContext` item name
	@param enabled boolean
	@return boolean
]=]
function ManagedPluginScriptUtils.runsInPlugin(className: string, runContext: string, enabled: boolean): boolean
	if not enabled then
		return false
	end

	if className == "LocalScript" then
		return true
	elseif className == "Script" then
		return runContext == "Legacy" or runContext == "Plugin"
	else
		return false
	end
end

--[=[
	Puts [ManagedPluginScriptUtils.PROXY_LINE] in front of the first code in
	`source`, after any comments and `--!` directives and on the same line as
	that code, so every line keeps its number. A source with no code is
	returned as it is.

	@param source string
	@return string
]=]
function ManagedPluginScriptUtils.injectProxyLine(source: string): string
	local codeStart = ManagedPluginScriptUtils._findCodeStart(source)
	if not codeStart then
		return source
	end

	return string.sub(source, 1, codeStart - 1)
		.. ManagedPluginScriptUtils.PROXY_LINE
		.. " "
		.. string.sub(source, codeStart)
end

function ManagedPluginScriptUtils._findCodeStart(source: string): number?
	local position = 1

	while true do
		local _, whitespaceEnd = string.find(source, "^%s*", position)
		position = (whitespaceEnd :: number) + 1

		if string.sub(source, position, position + 1) ~= "--" then
			break
		end

		local equals = string.match(source, "^%-%-%[(=*)%[", position)
		local commentEnd = if equals
			then select(2, string.find(source, `]{equals}]`, position, true))
			else string.find(source, "\n", position, true)
		if not commentEnd then
			return nil
		end

		position = commentEnd + 1
	end

	return if position <= #source then position else nil
end

return ManagedPluginScriptUtils
