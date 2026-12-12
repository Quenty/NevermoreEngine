--!strict
--[=[
	Types shared by [StudioBridgeRegistry] and the studio-bridge plugin that hosts
	it. `Host` is the interface the host implements, at
	`StudioBridgeHostConstants.HOST_INTERFACE_VERSION`.

	@class StudioBridgeTypes
]=]

--[=[
	One argument of an action, in Cmdr's `CommandArgument` shape.

	@interface ActionArgument
	.Type string
	.Name string
	.Description string
	.Optional boolean?
	.Default any?
	@within StudioBridgeTypes
]=]
export type ActionArgument = {
	Type: string,
	Name: string,
	Description: string,
	Optional: boolean?,
	Default: any?,
}

--[=[
	An action, in Cmdr's `CommandDefinition` shape.

	@interface ActionDefinition
	.Name string
	.Description string
	.Args { ActionArgument }
	@within StudioBridgeTypes
]=]
export type ActionDefinition = {
	Name: string,
	Description: string,
	Args: { ActionArgument },
}

--[=[
	An [ActionDefinition] for a handler. `ResponseType` is the message type its
	return value is sent as, `<Name>Result` when it isn't given.

	@interface HandlerDefinition
	.Name string
	.Description string
	.Args { ActionArgument }
	.ResponseType string?
	@within StudioBridgeTypes
]=]
export type HandlerDefinition = {
	Name: string,
	Description: string,
	Args: { ActionArgument },
	ResponseType: string?,
}

export type LogDirection = "head" | "tail"

export type LogEntry = {
	level: string,
	body: string,
	timestamp: number,
}

export type LogSnapshot = {
	entries: { LogEntry },
	total: number,
	bufferCapacity: number,
}

--[=[
	What a call can reach besides its payload. The host builds one per call.

	@interface ActionContext
	.SessionId string -- The session the request came from
	.RequestId string? -- The request's id, to echo on every reply to it
	.SendMessage (message: { [string]: any }) -> () -- Sends a message to the bridge, for replies that come later or in parts
	.Compile (source: string, chunkName: string?) -> (any, string?) -- Compiles Luau, also where `loadstring` isn't available
	.GetLogs (direction: LogDirection?, count: number?) -> LogSnapshot -- Reads the host's log buffer
	.LoadScript ((pluginId: string, source: string, parentPath: { string }?) -> ((...any) -> ...any, () -> ()))? -- Internal: only studio-bridge's own actions get it. Adds code to another managed plugin for one run, under the instance `parentPath` names from its root, and returns its body and a remover. Yields
	@within StudioBridgeTypes
]=]
export type ActionContext = {
	SessionId: string,
	RequestId: string?,
	SendMessage: (message: { [string]: any }) -> (),
	Compile: (source: string, chunkName: string?) -> (any, string?),
	GetLogs: (direction: LogDirection?, count: number?) -> LogSnapshot,
	LoadScript: ((pluginId: string, source: string, parentPath: { string }?) -> ((...any) -> ...any, () -> ()))?,
}

--[=[
	Answers one request. Returning `nil` means the handler replies itself,
	through `context.SendMessage`.

	@type Handler (payload: { [string]: any }, context: ActionContext) -> { [string]: any }?
	@within StudioBridgeTypes
]=]
export type Handler = (payload: { [string]: any }, context: ActionContext) -> { [string]: any }?

--[=[
	Runs an action. Receives the call's inputs as buffers, then its args as
	strings, and its return values are the result.

	@type Execute (context: ActionContext, ...any) -> ...any
	@within StudioBridgeTypes
]=]
export type Execute = (context: ActionContext, ...any) -> ...any

--[=[
	What a [StudioBridgeRegistry] gets from the host of a managed plugin. The host
	gives each plugin its own, so names are scoped to that plugin.

	:::caution Internal
	Only [StudioBridgeRegistry] and the studio-bridge plugin use this. A change to
	it bumps `StudioBridgeHostConstants.HOST_INTERFACE_VERSION`.
	:::

	@interface Host
	.Version number
	.RegisterHandler (self: Host, definition: HandlerDefinition, handler: Handler) -> () -> ()
	@within StudioBridgeTypes
]=]
export type Host = {
	Version: number,
	RegisterHandler: (self: Host, definition: HandlerDefinition, handler: Handler) -> () -> (),
}

return {}
