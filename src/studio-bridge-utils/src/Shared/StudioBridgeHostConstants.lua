--!strict
--[=[
	How a [StudioBridgeRegistry] finds its host.

	:::caution Internal
	These are part of the contract between this package and the studio-bridge
	plugin, not part of the `plugin` API a script sees.
	:::

	@class StudioBridgeHostConstants
]=]

return table.freeze({
	-- The version of StudioBridgeTypes.Host this copy of the package speaks
	HOST_INTERFACE_VERSION = 1,

	-- The raw key on a managed plugin's proxy `plugin` that holds its Host
	PROXY_HOST_KEY = "__studioBridgeHost",
})
