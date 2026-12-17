--!strict
--[=[
	Sets properties on the client and then replicates them to the server
	@class OverriddenProperty
]=]

local require = require(script.Parent.loader).load(script)

local BaseObject = require("BaseObject")
local ThrottledFunction = require("ThrottledFunction")

local OverriddenProperty = setmetatable({}, BaseObject)
OverriddenProperty.ClassName = "OverriddenProperty"
OverriddenProperty.__index = OverriddenProperty

export type OverriddenProperty<T> =
	typeof(setmetatable(
		{} :: {
			_obj: Instance,
			_disconnectCount: number,
			_enabled: boolean,
			_propertyName: string,
			_value: T,
			_throttledExecuteReplicate: ThrottledFunction.ThrottledFunction<T>?,
		},
		{} :: typeof({ __index = OverriddenProperty })
	))
	& BaseObject.BaseObject

--[=[
	Constructs a new OverriddenProperty.

	@param robloxInstance Instance
	@param propertyName string
	@param replicateRate number? -- Optional replication rate and callback
	@param replicateCallback (T)?
	@return OverriddenProperty
]=]
function OverriddenProperty.new<T>(
	robloxInstance: Instance,
	propertyName: string,
	replicateRate: number?,
	replicateCallback: ((T) -> ())?
): OverriddenProperty<T>
	local self: OverriddenProperty<T> = setmetatable(BaseObject.new(robloxInstance) :: any, OverriddenProperty)

	assert(typeof(robloxInstance) == "Instance", "Bad robloxInstance")
	assert(type(propertyName) == "string", "Bad propertyName")

	self._disconnectCount = 0
	self._enabled = true
	self._propertyName = propertyName or error("No propertyName")
	self._value = (self._obj :: any)[self._propertyName]

	if replicateRate ~= nil then
		assert(type(replicateRate) == "number", "Bad replicateRate")
		assert(type(replicateCallback) == "function", "Bad replicateCallback")

		self._throttledExecuteReplicate = self._maid:Add(ThrottledFunction.new(replicateRate, replicateCallback))
	end

	self:_updateListenBinding()

	return self
end

--[=[
	Sets the property, including between nil and a value, keeping the last value and erroring if
	the property can't take it.

	@param value T
]=]
function OverriddenProperty.Set<T>(self: OverriddenProperty<T>, value: T): ()
	assert(typeof(value) == typeof(self._value) or value == nil or self._value == nil, "Bad value")

	local previousValue = self._value
	self._value = value

	local ok, err = self:_executeSet(true)
	if not ok then
		self._value = previousValue
		error(err, 2)
	end
end

--[=[
	Sets whether outside changes are written back over, where a disabled property accepts them and,
	once enabled again, holds the value it has at that moment.

	@param enabled boolean
]=]
function OverriddenProperty.SetEnabled<T>(self: OverriddenProperty<T>, enabled: boolean): ()
	assert(type(enabled) == "boolean", "Bad enabled")

	if self._enabled == enabled then
		return
	end

	self._enabled = enabled
	self._value = (self._obj :: any)[self._propertyName]
end

--[=[
	Returns whether the property is held against outside changes.

	@return boolean
]=]
function OverriddenProperty.IsEnabled<T>(self: OverriddenProperty<T>): boolean
	return self._enabled
end

--[=[
	Gets the property

	@return T
]=]
function OverriddenProperty.Get<T>(self: OverriddenProperty<T>): T
	return self._value
end

function OverriddenProperty._executeSet<T>(self: OverriddenProperty<T>, doReplicate: boolean): (boolean, string?)
	self:_pushDisconnectChange()

	local ok, err = pcall(function()
		local obj = self._obj :: any
		obj[self._propertyName] = self._value
	end)

	if ok and doReplicate and self._throttledExecuteReplicate then
		self._throttledExecuteReplicate:Call(self._value)
	end

	self:_popDisconnectChange()

	return ok, err
end

function OverriddenProperty._pushDisconnectChange<T>(self: OverriddenProperty<T>): ()
	self._disconnectCount = self._disconnectCount + 1

	if self._disconnectCount >= 5 then
		warn("[OverriddenProperty._pushDisconnectChange] - Disconnect count is somehow 5+")
	end

	self:_updateListenBinding()
end

function OverriddenProperty._popDisconnectChange<T>(self: OverriddenProperty<T>): ()
	self._disconnectCount = self._disconnectCount - 1

	if self._disconnectCount < 0 then
		warn("[OverriddenProperty._pushDisconnectChange] - Disconnect count is somehow less than 0")
	end

	self:_updateListenBinding()
end

function OverriddenProperty._updateListenBinding<T>(self: OverriddenProperty<T>): ()
	if self._disconnectCount == 0 then
		self:_listenForChange()
	else
		self:_disconnectListenForChange()
	end
end

function OverriddenProperty._disconnectListenForChange<T>(self: OverriddenProperty<T>): ()
	self._maid._update = nil
end

function OverriddenProperty._listenForChange<T>(self: OverriddenProperty<T>): ()
	if self._maid._update and self._maid._update.Connected then
		return
	end

	self._maid._update = self._obj:GetPropertyChangedSignal(self._propertyName):Connect(function()
		if self._enabled then
			self:_executeSet(false)
		else
			self._value = (self._obj :: any)[self._propertyName]
		end
	end)
end

return OverriddenProperty
