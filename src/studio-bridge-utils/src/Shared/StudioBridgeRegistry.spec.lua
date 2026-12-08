--!strict
--[[
	@class StudioBridgeRegistry.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local EncodingService = game:GetService("EncodingService")

local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local StudioBridgeHostConstants = require("StudioBridgeHostConstants")
local StudioBridgeRegistry = require("StudioBridgeRegistry")
local StudioBridgeTypes = require("StudioBridgeTypes")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local ACTION_DEFINITION: StudioBridgeTypes.ActionDefinition = {
	Name = "Greet",
	Description = "Says hello",
	Args = {
		{
			Type = "string",
			Name = "Name",
			Description = "Who to greet",
		},
	},
}

local HANDLER_DEFINITION: StudioBridgeTypes.HandlerDefinition = {
	Name = "queryThing",
	Description = "Answers with the payload",
	Args = {},
	ResponseType = "thingResult",
}

type Registration = {
	definition: StudioBridgeTypes.HandlerDefinition,
	handler: StudioBridgeTypes.Handler,
}

local function setup(options: { hostVersion: number? }?)
	local maid = Maid.new()
	local registrations: { [string]: Registration } = {}

	local host: StudioBridgeTypes.Host = {
		Version = if options and options.hostVersion
			then options.hostVersion
			else StudioBridgeHostConstants.HOST_INTERFACE_VERSION,
		RegisterHandler = function(_self, definition, handler)
			registrations[definition.Name] = {
				definition = definition,
				handler = handler,
			}
			return function()
				registrations[definition.Name] = nil
			end
		end,
	}

	local controller
	controller = {
		maid = maid,
		host = host,
		registrations = registrations,
		proxy = {
			[StudioBridgeHostConstants.PROXY_HOST_KEY] = host,
		},
		newRegistry = function(plugin: any?): StudioBridgeRegistry.StudioBridgeRegistry
			return maid:Add(StudioBridgeRegistry.new(if plugin ~= nil then plugin else controller.proxy))
		end,
		newContext = function(): StudioBridgeTypes.ActionContext
			return {
				SessionId = "session",
				RequestId = "request",
				SendMessage = function() end,
				Compile = function(source, chunkName)
					return (loadstring :: any)(source, chunkName)
				end,
				GetLogs = function()
					return { entries = {}, total = 0, bufferCapacity = 0 }
				end,
			}
		end,
		call = function(name: string, payload: { [string]: any }): { [string]: any }?
			local registration = registrations[name]
			assert(registration, `No handler registered as {name}`)
			return registration.handler(payload, controller.newContext())
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("StudioBridgeRegistry.RegisterHandler", function()
	it("should register the handler with the host", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:RegisterHandler(HANDLER_DEFINITION, function(payload, context)
			return { value = payload.value, sessionId = context.SessionId }
		end)

		local registration = controller.registrations.queryThing
		expect(registration).toBeTruthy()
		expect(registration.definition.ResponseType).toEqual("thingResult")
		expect(controller.call("queryThing", { value = 5 })).toEqual({ value = 5, sessionId = "session" })

		controller:Destroy()
	end)

	it("should remove only that handler when its remover is called", function()
		local controller = setup()
		local registry = controller.newRegistry()

		local removeFirst = registry:RegisterHandler(HANDLER_DEFINITION, function()
			return {}
		end)
		registry:RegisterHandler({
			Name = "other",
			Description = "Another handler",
			Args = {},
		}, function()
			return {}
		end)

		removeFirst()
		removeFirst()

		expect(controller.registrations.queryThing).toBeNil()
		expect(controller.registrations.other).toBeTruthy()

		controller:Destroy()
	end)

	it("should reject a definition without a name", function()
		local controller = setup()
		local registry = controller.newRegistry()

		expect(function()
			registry:RegisterHandler({ Description = "No name", Args = {} } :: any, function()
				return {}
			end)
		end).toThrow("Bad definition.Name")

		controller:Destroy()
	end)
end)

describe("StudioBridgeRegistry.RegisterAction", function()
	it("should register through RegisterHandler with the action's definition", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:RegisterAction(ACTION_DEFINITION, function()
			return nil
		end)

		local registration = controller.registrations.Greet
		expect(registration).toBeTruthy()
		expect(registration.definition).toEqual({
			Name = "Greet",
			Description = "Says hello",
			Args = ACTION_DEFINITION.Args,
			ResponseType = "actionResult",
		})

		controller:Destroy()
	end)

	it("should pass inputs as buffers, then args, after the context", function()
		local controller = setup()
		local registry = controller.newRegistry()

		local received
		registry:RegisterAction(ACTION_DEFINITION, function(context, ...)
			received = { sessionId = context.SessionId, args = table.pack(...) }
			return nil
		end)

		local encoded = buffer.tostring(EncodingService:Base64Encode(buffer.fromstring("file contents")))
		controller.call("Greet", { inputs = { encoded }, args = { "Ada", "Lovelace" } })

		expect(received.sessionId).toEqual("session")
		expect(received.args.n).toEqual(3)
		expect(typeof(received.args[1])).toEqual("buffer")
		expect(buffer.tostring(received.args[1])).toEqual("file contents")
		expect(received.args[2]).toEqual("Ada")
		expect(received.args[3]).toEqual("Lovelace")

		controller:Destroy()
	end)

	it("should return every value execute returns, serialized with nils kept", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:RegisterAction(ACTION_DEFINITION, function(_context, name)
			return `Hello, {name}`, nil, Vector3.new(1, 2, 3)
		end)

		local result = controller.call("Greet", { args = { "Ada" } })

		expect(result).toEqual({
			returnValues = {
				"Hello, Ada" :: any,
				{ type = "Nil" },
				{ type = "Vector3", value = { 1, 2, 3 } },
			},
		})

		controller:Destroy()
	end)

	it("should run with no inputs or args", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:RegisterAction(ACTION_DEFINITION, function(_context, ...)
			return select("#", ...)
		end)

		expect(controller.call("Greet", {})).toEqual({ returnValues = { 0 } })

		controller:Destroy()
	end)

	it("should fail a call with bad arguments without running it", function()
		local controller = setup()
		local registry = controller.newRegistry()

		local ran = false
		registry:RegisterAction(ACTION_DEFINITION, function()
			ran = true
			return nil
		end)

		local result = controller.call("Greet", { inputs = { 5 } })

		expect(ran).toEqual(false)
		expect(result).toEqual({
			success = false,
			code = "INVALID_PAYLOAD",
			message = "Greet was called with bad arguments: input 1 is not valid base64",
		})

		controller:Destroy()
	end)

	it("should remove the action when its remover is called", function()
		local controller = setup()
		local registry = controller.newRegistry()

		local remove = registry:RegisterAction(ACTION_DEFINITION, function()
			return nil
		end)
		remove()

		expect(controller.registrations.Greet).toBeNil()

		controller:Destroy()
	end)
end)

describe("StudioBridgeRegistry.Destroy", function()
	it("should remove everything the registry registered", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:RegisterHandler(HANDLER_DEFINITION, function()
			return {}
		end)
		registry:RegisterAction(ACTION_DEFINITION, function()
			return nil
		end)

		registry:Destroy()

		expect(next(controller.registrations)).toBeNil()

		controller:Destroy()
	end)

	it("should leave another registry's registrations", function()
		local controller = setup()
		local registry = controller.newRegistry()
		local otherRegistry = controller.newRegistry()

		registry:RegisterHandler(HANDLER_DEFINITION, function()
			return {}
		end)
		otherRegistry:RegisterAction(ACTION_DEFINITION, function()
			return nil
		end)

		registry:Destroy()

		expect(controller.registrations.queryThing).toBeNil()
		expect(controller.registrations.Greet).toBeTruthy()

		controller:Destroy()
	end)

	it("should refuse to register once destroyed", function()
		local controller = setup()
		local registry = controller.newRegistry()

		registry:Destroy()

		expect(function()
			registry:RegisterHandler(HANDLER_DEFINITION, function()
				return {}
			end)
		end).toThrow("destroyed")

		controller:Destroy()
	end)
end)

describe("StudioBridgeRegistry.new", function()
	it("should explain a host that is newer than this package", function()
		local controller = setup({ hostVersion = StudioBridgeHostConstants.HOST_INTERFACE_VERSION + 1 })

		expect(function()
			controller.newRegistry()
		end).toThrow("Update @quenty/studio-bridge-utils")

		controller:Destroy()
	end)

	it("should explain a host that is older than this package", function()
		local controller = setup({ hostVersion = StudioBridgeHostConstants.HOST_INTERFACE_VERSION - 1 })

		expect(function()
			controller.newRegistry()
		end).toThrow("Update studio-bridge")

		controller:Destroy()
	end)

	it("should reject a table that holds no host", function()
		local controller = setup()

		expect(function()
			controller.newRegistry({})
		end).toThrow("StudioBridgeRegistry needs the `plugin`")

		controller:Destroy()
	end)

	it("should do nothing for an Instance, as an installed plugin's Plugin is", function()
		local controller = setup()
		local folder = controller.maid:Add(Instance.new("Folder"))
		local registry = controller.newRegistry(folder)

		local remove = registry:RegisterAction(ACTION_DEFINITION, function()
			return nil
		end)
		remove()
		registry:Destroy()

		expect(next(controller.registrations)).toBeNil()

		controller:Destroy()
	end)
end)
