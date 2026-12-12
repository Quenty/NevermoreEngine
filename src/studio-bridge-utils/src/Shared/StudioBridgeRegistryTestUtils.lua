--!strict
--[=[
	A stand-in for the studio-bridge host, for specs of code that registers
	through a [StudioBridgeRegistry]. It answers requests the way the host
	does, with [ActionReply.answer].

	```lua
	local controller = StudioBridgeRegistryTestUtils.setup()
	CountThingsAction.register(controller.registry)

	local reply = controller.invoke("countThings", { className = "Part" })
	```

	@class StudioBridgeRegistryTestUtils
]=]

local require = require(script.Parent.loader).load(script)

local ActionReply = require("ActionReply")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeRegistry = require("StudioBridgeRegistry")
local StudioBridgeTypes = require("StudioBridgeTypes")

local SESSION_ID = "session-1"

local StudioBridgeRegistryTestUtils = {}

export type Options = {
	getLogs: ((direction: StudioBridgeTypes.LogDirection?, count: number?) -> StudioBridgeTypes.LogSnapshot)?,
}

type Registration = {
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler,
}

export type StudioBridgeRegistryTestController = {
	registry: StudioBridgeRegistry.StudioBridgeRegistry,
	sent: { { [string]: any } },
	invoke: (name: string, payload: { [string]: any }?, requestId: string?) -> { [string]: any }?,
	newContext: (requestId: string?) -> StudioBridgeTypes.ActionContext,
	getDefinition: (name: string) -> StudioBridgeTypes.HandlerDefinition?,
	Destroy: (self: any) -> (),
}

--[=[
	Creates a registry whose host answers [StudioBridgeRegistryTestController.invoke]
	and collects what handlers send in `sent`.

	@param options Options?
	@return StudioBridgeRegistryTestController
]=]
function StudioBridgeRegistryTestUtils.setup(options: Options?): StudioBridgeRegistryTestController
	local registrations: { [string]: Registration } = {}

	local host: StudioBridgeTypes.Host = {
		Version = StudioBridgeHostConstants.HOST_INTERFACE_VERSION,
		RegisterHandler = function(_self, definition, handler)
			assert(registrations[definition.Name] == nil, `{definition.Name} is already registered`)
			local registration = { definition = definition, handler = handler }
			registrations[definition.Name] = registration
			return function()
				if registrations[definition.Name] == registration then
					registrations[definition.Name] = nil
				end
			end
		end,
	}

	local controller: StudioBridgeRegistryTestController
	controller = {
		registry = StudioBridgeRegistry.new({ [StudioBridgeHostConstants.PROXY_HOST_KEY] = host }),
		sent = {},
		newContext = function(requestId: string?): StudioBridgeTypes.ActionContext
			return {
				SessionId = SESSION_ID,
				RequestId = requestId,
				SendMessage = function(message)
					table.insert(controller.sent, message)
				end,
				Compile = function(source, chunkName)
					return (loadstring :: any)(source, chunkName)
				end,
				GetLogs = function(direction, count)
					local getLogs = options and options.getLogs
					if getLogs then
						return getLogs(direction, count)
					end
					return { entries = {}, total = 0, bufferCapacity = 0 }
				end,
			}
		end,
		invoke = function(name: string, payload: { [string]: any }?, requestId: string?): { [string]: any }?
			local registration = registrations[name]
			assert(registration, `No handler is registered as {name}`)
			return ActionReply.answer(
				registration.definition,
				registration.handler,
				payload or {},
				controller.newContext(requestId)
			)
		end,
		getDefinition = function(name: string): StudioBridgeTypes.HandlerDefinition?
			local registration = registrations[name]
			return if registration then registration.definition else nil
		end,
		Destroy = function(_self)
			controller.registry:Destroy()
		end,
	}

	return controller
end

return StudioBridgeRegistryTestUtils
