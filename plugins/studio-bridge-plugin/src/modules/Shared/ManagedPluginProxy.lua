--!strict
--[=[
	The `plugin` a managed plugin's scripts see. It forwards to the studio-bridge
	plugin's real `Plugin`, except that:

	- It gives anything a `Create*` method returns to the plugin's maid, along
	  with every toolbar button, so unloading the plugin removes its toolbars,
	  buttons, widgets, actions and menus.
	- It scopes widget, action and menu IDs, and setting keys, to the plugin, so
	  two plugins, or one plugin installed both ways, don't collide.
	- It scopes toolbar button IDs to this load of the plugin too, since Studio
	  keeps a button's ID taken after the button is destroyed. `CreateToolbar`
	  returns a toolbar that forwards to the real one to do this.
	- `Unloading` is the plugin's own, fired before it's torn down.
	- It holds the plugin's [StudioBridgeTypes.Host] at
	  `StudioBridgeHostConstants.PROXY_HOST_KEY`, for [StudioBridgeRegistry].

	@class ManagedPluginProxy
]=]

local require = require(script.Parent.loader).load(script)

local Maid = require("Maid")
local Signal = require("Signal")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeTypes = require("StudioBridgeTypes")

local SCOPED_FIRST_ARGUMENT_METHODS = table.freeze({
	CreateDockWidgetPluginGui = true,
	CreateDockWidgetPluginGuiAsync = true,
	CreatePluginAction = true,
	CreatePluginMenu = true,
	CreateQWidgetPluginGui = true,
	GetSetting = true,
	SetSetting = true,
})

local ManagedPluginProxy = {}

export type Options = {
	scope: string,
	loadId: string,
	maid: Maid.Maid,
	unloading: Signal.Signal<>,
	host: StudioBridgeTypes.Host,
}

type Overrides = { [string]: any }

--[=[
	Constructs a proxy for `plugin`. What the plugin creates goes to
	`options.maid`, IDs are prefixed with `options.scope`, and toolbar button
	IDs with `options.loadId` as well.

	@param plugin Plugin
	@param options Options
	@return table -- Stands in for `plugin`
]=]
function ManagedPluginProxy.new(plugin: Plugin, options: Options): any
	assert(typeof(plugin) == "Instance" or type(plugin) == "table", "Bad plugin")
	assert(type(options.scope) == "string", "Bad options.scope")
	assert(type(options.loadId) == "string", "Bad options.loadId")
	assert(Maid.isMaid(options.maid), "Bad options.maid")
	assert(Signal.isSignal(options.unloading), "Bad options.unloading")
	assert(type(options.host) == "table", "Bad options.host")

	local proxy = ManagedPluginProxy._forward(plugin, options.scope, function(methodName: string)
		return ManagedPluginProxy._forwardPluginMethod(plugin, methodName, options)
	end, {
		Unloading = options.unloading,
	})
	rawset(proxy, StudioBridgeHostConstants.PROXY_HOST_KEY, options.host)

	return proxy
end

--[=[
	The ID or setting key `plugin` gets for a managed plugin's `id`.

	@param scope string
	@param id string
	@return string
]=]
function ManagedPluginProxy.scopeId(scope: string, id: string): string
	return `{scope}/{id}`
end

function ManagedPluginProxy._forward(
	target: any,
	name: string,
	forwardMethod: (methodName: string) -> (...any) -> ...any,
	overrides: Overrides
): any
	local methods: { [string]: (...any) -> ...any } = {}

	return setmetatable({}, {
		__index = function(_, key: any): any
			local override = overrides[key]
			if override ~= nil then
				return override
			end

			local method = methods[key]
			if method then
				return method
			end

			local value = target[key]
			if type(value) ~= "function" then
				return value
			end

			method = forwardMethod(key)
			methods[key] = method
			return method
		end,
		__newindex = function(_, key: any, value: any)
			target[key] = value
		end,
		__tostring = function(): string
			return name
		end,
	})
end

function ManagedPluginProxy._forwardPluginMethod(
	plugin: Plugin,
	methodName: string,
	options: Options
): (...any) -> ...any
	local isCreate = string.sub(methodName, 1, #"Create") == "Create"
	local scopesFirstArgument = SCOPED_FIRST_ARGUMENT_METHODS[methodName] == true

	return function(_self: any, ...: any): ...any
		local args = table.pack(...)
		if scopesFirstArgument and type(args[1]) == "string" then
			args[1] = ManagedPluginProxy.scopeId(options.scope, args[1])
		end

		local results = table.pack((plugin :: any)[methodName](plugin, table.unpack(args, 1, args.n)))

		if isCreate then
			for index = 1, results.n do
				if typeof(results[index]) == "Instance" then
					options.maid:GiveTask(results[index])
				end
			end
		elseif methodName == "Activate" and not options.maid._deactivate then
			options.maid._deactivate = function()
				if plugin:IsActivated() then
					plugin:Deactivate()
				end
			end
		end

		if methodName == "CreateToolbar" and results[1] ~= nil then
			results[1] = ManagedPluginProxy._wrapToolbar(results[1], options)
		end

		return table.unpack(results, 1, results.n)
	end
end

function ManagedPluginProxy._wrapToolbar(toolbar: any, options: Options): any
	return ManagedPluginProxy._forward(toolbar, tostring(toolbar), function(methodName: string)
		return function(_self: any, ...: any): ...any
			return toolbar[methodName](toolbar, ...)
		end
	end, {
		CreateButton = function(_self: any, id: string, ...: any): any
			local button = toolbar:CreateButton(
				ManagedPluginProxy.scopeId(options.scope, ManagedPluginProxy.scopeId(options.loadId, id)),
				...
			)
			options.maid:GiveTask(button)
			return button
		end,
	})
end

return ManagedPluginProxy
