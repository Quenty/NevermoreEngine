--!strict
--[=[
	Starts studio-bridge's actions for a `plugin`, until it unloads. The entry
	Script calls it in Edit, and the studio-bridge plugin calls it with a proxy
	in a playtest it planted itself into, where this plugin's Scripts can't run.

	@class PluginEntry
]=]

local PluginEntry = {}

--[=[
	@param plugin table -- The proxy `plugin` the studio-bridge plugin gives this plugin
]=]
function PluginEntry.start(plugin: any)
	local modules = script.Parent:WaitForChild("modules")
	local loader = (modules:FindFirstChild("LoaderUtils", true) :: Instance).Parent
	local require = require(loader :: any).bootstrapPlugin(modules)

	local Maid = require("Maid")
	local StudioBridgeActions = require("StudioBridgeActions")
	local StudioBridgeRegistry = require("StudioBridgeRegistry")

	local maid = Maid.new()
	local registry = maid:Add(StudioBridgeRegistry.new(plugin))
	StudioBridgeActions.register(registry, maid)

	plugin.Unloading:Connect(function()
		maid:DoCleaning()
	end)
end

return PluginEntry
