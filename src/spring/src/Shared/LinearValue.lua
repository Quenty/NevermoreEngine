--!nocheck
--[=[
	Represents a value that can operate in linear space

	@class LinearValue
]=]

local require = require(script.Parent.loader).load(script)

local DuckTypeUtils = require("DuckTypeUtils")

local LinearValue = {}
LinearValue.ClassName = "LinearValue"
LinearValue.__index = LinearValue

export type LinearValue<T> = typeof(setmetatable(
	{} :: {
		_constructor: (...number) -> T,
		_values: { number },
	},
	{} :: typeof({ __index = LinearValue })
))

--[=[
	Constructs a new LinearValue object.

	@param constructor (number ...) -> T
	@param values ({ number })
	@return LinearValue<T>
]=]
function LinearValue.new<T>(constructor: (...number) -> T, values: { number }): LinearValue<T>
	return setmetatable({
		_constructor = constructor,
		_values = values,
	}, LinearValue)
end

--[=[
	Returns whether or not a value is a LinearValue object.

	@param value any -- A value to check
	@return boolean -- True if a linear value, false otherwise
]=]
function LinearValue.isLinear(value: any): boolean
	return DuckTypeUtils.isImplementation(LinearValue, value)
end

--[=[
	Converts an arbitrary value to a LinearValue if Roblox has not defined this value
	for multiplication and addition.

	@param value T
	@return LinearValue<T> | T
]=]
function LinearValue.toLinearIfNeeded<T>(value: any): LinearValue<any>
	if typeof(value) == "Color3" then
		return LinearValue.new(LinearValue._convertColor3, { value.R, value.G, value.B })
	elseif typeof(value) == "UDim2" then
		return LinearValue.new(
			LinearValue._convertUDim2,
			{ value.X.Scale, math.round(value.X.Offset), value.Y.Scale, math.round(value.Y.Offset) }
		)
	elseif typeof(value) == "UDim" then
		return LinearValue.new(LinearValue._convertUDim, { value.Scale, math.round(value.Offset) })
	elseif type(value) == "boolean" then
		return LinearValue.new(LinearValue._convertBoolean, { value and 1 or 0 })
	elseif typeof(value) == "Rect" then
		return LinearValue.new(LinearValue._convertRect, { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y })
	else
		return value
	end
end

--[=[
	Extracts the base value out of a packed linear value if needed.

	@param value LinearValue<T> | any
	@return T | any
]=]
function LinearValue.fromLinearIfNeeded<T>(value: LinearValue<T> | any): any
	if LinearValue.isLinear(value) then
		return value:ToBaseValue()
	else
		return value
	end
end

--[=[
	Converts the value back to the base value

	@return T
]=]
function LinearValue.ToBaseValue<T>(self: LinearValue<T>): T
	return self._constructor(unpack(self._values))
end

function LinearValue._operation(func: (number, number) -> number)
	return function(a: LinearValue<any>, b: LinearValue<any>)
		if LinearValue.isLinear(a) and LinearValue.isLinear(b) then
			assert(a._constructor == b._constructor, "a is not the same type of linearValue as b")

			local values = {}
			for index = 1, #a._values do
				values[index] = func(a._values[index], b._values[index])
			end
			return LinearValue.new(a._constructor, values)
		elseif LinearValue.isLinear(a) then
			if type(b) == "number" then
				local values = {}
				for index = 1, #a._values do
					values[index] = func(a._values[index], b)
				end
				return LinearValue.new(a._constructor, values)
			else
				error("Bad type (b)")
			end
		elseif LinearValue.isLinear(b) then
			if type(a) == "number" then
				local values = {}
				for index = 1, #b._values do
					values[index] = func(a, b._values[index])
				end
				return LinearValue.new(b._constructor, values)
			else
				error("Bad type (a)")
			end
		else
			error("Neither value is a linearValue")
		end
	end
end

--[=[
	Returns the magnitude of the linear value.

	@return number -- The magnitude of the linear value.
]=]
function LinearValue.GetMagnitude<T>(self: LinearValue<T>): number
	local dot: number = 0
	for index = 1, #self._values do
		local value: number = self._values[index]
		dot += value * value
	end
	return math.sqrt(dot)
end

--[=[
	Returns the magnitude of the linear value.

	@prop magnitude number
	@readonly
	@within LinearValue
]=]
function LinearValue.__index<T>(self: LinearValue<T>, key: string): any
	if LinearValue[key] then
		return LinearValue[key]
	elseif key == "magnitude" or key == "Magnitude" then
		return self:GetMagnitude()
	else
		return nil
	end
end

LinearValue.__add = LinearValue._operation(function(a, b)
	return a + b
end)

LinearValue.__sub = LinearValue._operation(function(a, b)
	return a - b
end)

LinearValue.__mul = LinearValue._operation(function(a, b)
	return a * b
end)

LinearValue.__div = LinearValue._operation(function(a, b)
	return a / b
end)

function LinearValue.__eq<T>(a: LinearValue<T>, b: LinearValue<T>): boolean
	if LinearValue.isLinear(a) and LinearValue.isLinear(b) then
		if #a._values ~= #b._values then
			return false
		end

		for index = 1, #a._values do
			if a._values[index] ~= b._values[index] then
				return false
			end
		end

		return true
	else
		return false
	end
end

function LinearValue._convertUDim2(scaleX: number, offsetX: number, scaleY: number, offsetY: number): UDim2
	-- Roblox UDim2.fromOffset(9.999, 9.999) rounds to UDim2.fromOffset(9, 9) which means small floating point
	-- errors can cause shaking UI.

	return UDim2.new(scaleX, math.round(offsetX), scaleY, math.round(offsetY))
end

function LinearValue._convertUDim(scale: number, offset: number): UDim
	-- Roblox UDim.new(0, 9.999) rounds to UDim.new(0, 9) which means small floating point
	-- errors can cause shaking UI.

	return UDim.new(scale, math.round(offset))
end

function LinearValue._convertBoolean(value: number): boolean
	return value ~= 0
end

function LinearValue._convertColor3(r: number, g: number, b: number): Color3
	return Color3.new(r, g, b)
end

function LinearValue._convertRect(x1: number, y1: number, x2: number, y2: number): Rect
	return Rect.new(x1, y1, x2, y2)
end

return LinearValue
