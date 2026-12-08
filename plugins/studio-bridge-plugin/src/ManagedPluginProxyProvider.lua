--!strict
--[=[
	Hands each script of a managed plugin the proxy `plugin` its [PluginHost]
	made for that plugin. studio-bridge injects a call to it into the first line
	of every script it runs as a managed plugin:

	```lua
	local plugin = require(plugin.ManagedPluginProxyProvider)(script)
	```

	The [PluginHost] parents it to the studio-bridge plugin's `Plugin`, where a
	managed script's real `plugin` reaches it. It requires nothing, since the
	loader doesn't reach it there.

	@class ManagedPluginProxyProvider
]=]

export type GetProxy = (script: Instance) -> any

local ManagedPluginProxyProvider = {}
ManagedPluginProxyProvider._getProxy = nil :: GetProxy?

--[=[
	Sets how a script's proxy is found, or clears it with `nil`.

	@param getProxy GetProxy?
]=]
function ManagedPluginProxyProvider.SetGetProxy(getProxy: GetProxy?)
	ManagedPluginProxyProvider._getProxy = getProxy
end

function ManagedPluginProxyProvider._call(_self: any, script: Instance): any
	assert(typeof(script) == "Instance", "Bad script")

	local getProxy: GetProxy? = ManagedPluginProxyProvider._getProxy
	if not getProxy then
		error("studio-bridge isn't hosting managed plugins in this Studio", 2)
	end

	return getProxy(script)
end

return setmetatable(ManagedPluginProxyProvider, {
	__call = ManagedPluginProxyProvider._call,
})
