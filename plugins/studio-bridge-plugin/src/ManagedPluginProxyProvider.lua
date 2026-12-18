--!strict
--[=[
	Hands each script of a managed plugin the proxy `plugin` its [PluginHost]
	made for it. studio-bridge injects a call to it into the first line of every
	script it runs as a managed plugin:

	```lua
	local plugin = require(plugin.ManagedPluginProxyProvider)(script)
	```

	A script the host writes itself, a file added with `action run -f` or code
	run with `console exec --plugin`, also hands its body to the host through
	`run`, all on that same first line:

	```lua
	local __studioBridge = require(plugin.ManagedPluginProxyProvider) local plugin = __studioBridge(script) __studioBridge.run(script, function(...) <code>
	end)
	```

	The [PluginHost] parents it to the studio-bridge plugin's `Plugin`, where a
	managed script's real `plugin` reaches it. It requires nothing, since the
	loader doesn't reach it there.

	Every managed plugin can require it, so it keeps its host out of reach: a
	host is set once, and only the one that set it can clear it.

	@class ManagedPluginProxyProvider
]=]

export type Host = {
	GetProxy: (script: Instance) -> any,
	RunBody: (script: Instance, body: (...any) -> ...any) -> (),
}

local currentHost: Host? = nil

local ManagedPluginProxyProvider = {}

--[=[
	Sets the host every script's proxy and body go to. Errors when a host is
	already set.

	@param host Host
	@return () -> () -- Clears the host
]=]
function ManagedPluginProxyProvider.SetHost(host: Host): () -> ()
	assert(type(host) == "table", "Bad host")
	assert(currentHost == nil, "ManagedPluginProxyProvider already has a host")

	currentHost = host

	return function()
		if currentHost == host then
			currentHost = nil
		end
	end
end

--[=[
	Hands the body of a script the host wrote to the host, which runs it or
	keeps it to run later.

	@param script Instance
	@param body (...any) -> ...any
]=]
function ManagedPluginProxyProvider.run(script: Instance, body: (...any) -> ...any)
	assert(typeof(script) == "Instance", "Bad script")
	assert(type(body) == "function", "Bad body")

	ManagedPluginProxyProvider._getHost().RunBody(script, body)
end

function ManagedPluginProxyProvider._getHost(): Host
	local host = currentHost
	if not host then
		error("studio-bridge isn't hosting managed plugins in this Studio", 3)
	end
	return host
end

function ManagedPluginProxyProvider._call(_self: any, script: Instance): any
	assert(typeof(script) == "Instance", "Bad script")

	return ManagedPluginProxyProvider._getHost().GetProxy(script)
end

return setmetatable(ManagedPluginProxyProvider, {
	__call = ManagedPluginProxyProvider._call,
})
