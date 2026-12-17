--!strict
--[[
	@class OverriddenProperty.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local Maid = require("Maid")
local OverriddenProperty = require("OverriddenProperty")
local StepUtils = require("StepUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local maid = Maid.new()

	local controller
	controller = {
		maid = maid,
		replicatedList = {} :: { any },
		serverValue = maid:Add(Instance.new("NumberValue")),
		clientValue = maid:Add(Instance.new("NumberValue")),
		_lastReplicatedValue = 0,
		replicateToClient = function()
			local serverValue = controller.serverValue.Value
			if serverValue ~= controller._lastReplicatedValue then
				controller._lastReplicatedValue = serverValue
				controller.clientValue.Value = serverValue
			end
		end,
		newNumberValue = function(value: number): NumberValue
			local numberValue = maid:Add(Instance.new("NumberValue"))
			numberValue.Value = value
			return numberValue
		end,
		newOverriddenProperty = function(
			instance: Instance,
			propertyName: string
		): OverriddenProperty.OverriddenProperty<any>
			return maid:Add(OverriddenProperty.new(instance, propertyName))
		end,
		newReplicatedOverriddenProperty = function(
			instance: Instance,
			propertyName: string
		): OverriddenProperty.OverriddenProperty<any>
			return maid:Add(OverriddenProperty.new(instance, propertyName, 0.1, function(value)
				table.insert(controller.replicatedList, value)
			end))
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	return controller
end

describe("OverriddenProperty", function()
	it("should start from the property's value", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)

		local property = controller.newOverriddenProperty(numberValue, "Value")

		expect(property:Get()).toBe(5)
		controller:Destroy()
	end)

	it("should write the property when set", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")

		property:Set(10)

		expect(property:Get()).toBe(10)
		expect(numberValue.Value).toBe(10)
		controller:Destroy()
	end)

	it("should write back over an outside change", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:Set(10)

		numberValue.Value = 20
		StepUtils.deferWait()

		expect(numberValue.Value).toBe(10)
		controller:Destroy()
	end)

	it("should keep writing back over repeated outside changes", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:Set(10)

		numberValue.Value = 20
		StepUtils.deferWait()
		numberValue.Value = 30
		StepUtils.deferWait()

		expect(numberValue.Value).toBe(10)
		controller:Destroy()
	end)

	it("should hold the starting value when never set", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		controller.newOverriddenProperty(numberValue, "Value")

		numberValue.Value = 20
		StepUtils.deferWait()

		expect(numberValue.Value).toBe(5)
		controller:Destroy()
	end)

	it("should accept outside changes once destroyed", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:Set(10)

		property:Destroy()
		numberValue.Value = 20
		StepUtils.deferWait()

		expect(numberValue.Value).toBe(20)
		controller:Destroy()
	end)

	it("should accept outside changes while disabled", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:Set(10)

		property:SetEnabled(false)
		numberValue.Value = 20
		StepUtils.deferWait()

		expect(property:IsEnabled()).toBe(false)
		expect(numberValue.Value).toBe(20)
		expect(property:Get()).toBe(20)
		controller:Destroy()
	end)

	it("should still write the property when set while disabled", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:SetEnabled(false)

		property:Set(10)

		expect(numberValue.Value).toBe(10)
		controller:Destroy()
	end)

	it("should hold the property's value from when it was enabled again", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		local property = controller.newOverriddenProperty(numberValue, "Value")
		property:Set(10)
		property:SetEnabled(false)
		numberValue.Value = 20
		StepUtils.deferWait()

		property:SetEnabled(true)
		numberValue.Value = 30
		StepUtils.deferWait()

		expect(numberValue.Value).toBe(20)
		controller:Destroy()
	end)

	it("should reject a value of another type", function()
		local controller = setup()
		local property = controller.newOverriddenProperty(controller.newNumberValue(5), "Value")

		expect(function()
			property:Set("10" :: any)
		end).toThrow("Bad value")
		controller:Destroy()
	end)

	it("should reject a value the property can't take, and keep holding the last one", function()
		local controller = setup()
		local part = controller.maid:Add(Instance.new("Part"))
		local property = controller.newOverriddenProperty(part, "CFrame")
		local heldCFrame = CFrame.new(0, 10, 0)
		property:Set(heldCFrame)

		expect(function()
			property:Set(nil)
		end).toThrow()

		part.CFrame = CFrame.new(0, 20, 0)
		StepUtils.deferWait()

		expect(property:Get()).toBe(heldCFrame)
		expect(part.CFrame).toBe(heldCFrame)
		controller:Destroy()
	end)

	it("should set a property that starts out nil", function()
		local controller = setup()
		local objectValue = controller.maid:Add(Instance.new("ObjectValue"))
		local target = controller.maid:Add(Instance.new("Folder"))
		local property = controller.newOverriddenProperty(objectValue, "Value")

		property:Set(target)

		expect(objectValue.Value).toBe(target)
		controller:Destroy()
	end)

	it("should set a nil-able property back to nil", function()
		local controller = setup()
		local objectValue = controller.maid:Add(Instance.new("ObjectValue"))
		objectValue.Value = controller.maid:Add(Instance.new("Folder"))
		local property = controller.newOverriddenProperty(objectValue, "Value")

		property:Set(nil)

		expect(objectValue.Value).toBeNil()
		controller:Destroy()
	end)

	it("should replicate values it sets", function()
		local controller = setup()
		local property = controller.newReplicatedOverriddenProperty(controller.newNumberValue(5), "Value")

		property:Set(10)

		expect(controller.replicatedList).toEqual({ 10 })
		controller:Destroy()
	end)

	it("should not replicate the values it writes back over outside changes", function()
		local controller = setup()
		local numberValue = controller.newNumberValue(5)
		controller.newReplicatedOverriddenProperty(numberValue, "Value")

		numberValue.Value = 20
		StepUtils.deferWait()

		expect(controller.replicatedList).toEqual({})
		controller:Destroy()
	end)
end)

describe("OverriddenProperty with the server's value replicating back", function()
	it("should follow the server's value without an override", function()
		local controller = setup()

		controller.serverValue.Value = 20
		controller.replicateToClient()

		expect(controller.clientValue.Value).toBe(20)
		controller:Destroy()
	end)

	it("should keep its value when the server's older value pings back", function()
		local controller = setup()
		local property = controller.newOverriddenProperty(controller.clientValue, "Value")

		property:Set(30)
		controller.serverValue.Value = 20
		controller.replicateToClient()
		StepUtils.deferWait()

		expect(controller.clientValue.Value).toBe(30)
		controller:Destroy()
	end)

	it("should keep its newest value when the server catches up to an older one", function()
		local controller = setup()
		local property = controller.newOverriddenProperty(controller.clientValue, "Value")

		property:Set(30)
		controller.serverValue.Value = 30
		property:Set(40)
		controller.replicateToClient()
		StepUtils.deferWait()

		expect(controller.clientValue.Value).toBe(40)
		controller:Destroy()
	end)

	it("should keep its newest value as its own replicated values ping back", function()
		local controller = setup()
		local property = controller.newReplicatedOverriddenProperty(controller.clientValue, "Value")

		property:Set(30)
		controller.serverValue.Value = controller.replicatedList[1]
		property:Set(40)
		controller.replicateToClient()
		StepUtils.deferWait()

		expect(controller.replicatedList).toEqual({ 30 })
		expect(controller.clientValue.Value).toBe(40)
		controller:Destroy()
	end)

	it("should follow the server again once destroyed, from the server's next change", function()
		local controller = setup()
		local property = controller.newOverriddenProperty(controller.clientValue, "Value")
		property:Set(30)
		controller.serverValue.Value = 20
		controller.replicateToClient()
		StepUtils.deferWait()

		property:Destroy()
		controller.replicateToClient()
		expect(controller.clientValue.Value).toBe(30)

		controller.serverValue.Value = 10
		controller.replicateToClient()
		expect(controller.clientValue.Value).toBe(10)
		controller:Destroy()
	end)
end)
