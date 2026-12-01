--!strict
--[=[
	Utility functions that are related to the Spring object
	@class SpringUtils
]=]

local require = require(script.Parent.loader).load(script)

local LinearValue = require("LinearValue")
local Spring = require("Spring")

local EPSILON = 1e-6

local SpringUtils = {}

--[=[
	Utility function that returns whether or not a spring is animating based upon
	velocity and closeness to target, and as the second value, the value that should be
	used.

	@param spring Spring<T>
	@param epsilon number? -- Optional epsilon
	@return boolean, T
]=]
function SpringUtils.animating<T>(spring: Spring.Spring<T>, epsilon: number?): (boolean, T)
	local thisEpsilon = epsilon or EPSILON

	local position: any = spring.Position
	local target: any = spring.Target
	local velocity: any = spring.Velocity

	local animating
	if type(target) == "number" then
		animating = math.abs(position - target) > thisEpsilon or math.abs(velocity) > thisEpsilon
	else
		local valueType = typeof(target)
		if valueType == "Vector3" or valueType == "Vector2" or LinearValue.isLinear(target) then
			animating = (position - target).magnitude > thisEpsilon or velocity.magnitude > thisEpsilon
		else
			error("Unknown type")
		end
	end

	if animating then
		return true, position
	else
		-- Return the exact target, as if the spring were asleep, rather than a position epsilon away from it
		return false, target
	end
end

--[=[
	Add to spring position to adjust for velocity of target. May have to set clock to time().

	@param velocity T
	@param dampen number
	@param speed number
	@return T
]=]
function SpringUtils.getVelocityAdjustment<T>(velocity: T, dampen: number, speed: number): T
	assert(velocity, "Bad velocity")
	assert(dampen, "Bad dampen")
	assert(speed, "Bad speed")

	return (velocity :: any) * (2 * dampen / speed)
end

--[=[
	Converts an arbitrary value to a LinearValue if Roblox has not defined this value
	for multiplication and addition.

	@param value T
	@return LinearValue<T> | T
]=]
function SpringUtils.toLinearIfNeeded<T>(value: T): LinearValue.LinearValue<T> | T
	return LinearValue.toLinearIfNeeded(value)
end

--[=[
	Extracts the base value out of a packed linear value if needed.

	@param value LinearValue<T> | any
	@return T | any
]=]
function SpringUtils.fromLinearIfNeeded<T>(value: LinearValue.LinearValue<T> | T): T
	return LinearValue.fromLinearIfNeeded(value)
end

return SpringUtils
