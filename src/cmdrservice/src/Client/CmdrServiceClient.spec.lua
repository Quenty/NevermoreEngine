--!strict
--[[
	@class CmdrServiceClient.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local CmdrServiceClient = require("CmdrServiceClient")
local Jest = require("Jest")
local JestUtils = require("JestUtils")
local Maid = require("Maid")
local PermissionServiceClient = require("PermissionServiceClient")
local Promise = require("Promise")
local ServiceBag = require("ServiceBag")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it
local jest = Jest.Globals.jest

local function setup(options: { isAdmin: boolean })
	local maid = Maid.new()

	local isAdminSpy = jest.spyOn(PermissionServiceClient :: any, "PromiseIsAdmin").mockImplementation(function()
		return Promise.resolved(options.isAdmin)
	end)
	maid:GiveTask(function()
		isAdminSpy.mockRestore()
	end)

	local serviceBag = maid:Add(ServiceBag.new())
	local cmdrServiceClient: CmdrServiceClient.CmdrServiceClient = serviceBag:GetService(CmdrServiceClient) :: any

	local controller = {
		maid = maid,
		cmdrServiceClient = cmdrServiceClient,
		isAdminSpy = isAdminSpy,
		init = function()
			serviceBag:Init()
		end,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

describe("CmdrServiceClient.SetAdminOnly", function()
	it("does not load cmdr for a player who is not an admin", function()
		local controller = setup({ isAdmin = false })

		controller.cmdrServiceClient:SetAdminOnly(true)
		controller.init()

		expect(controller.isAdminSpy).toHaveBeenCalled()
		expect(controller.cmdrServiceClient:PromiseCmdr():IsPending()).toEqual(true)

		controller:Destroy()
	end)

	it("loads cmdr without checking admin when it is off", function()
		local controller = setup({ isAdmin = false })

		controller.init()

		expect(controller.isAdminSpy).never.toHaveBeenCalled()

		controller:Destroy()
	end)

	it("throws once cmdr has started loading", function()
		local controller = setup({ isAdmin = true })

		controller.init()

		expect(function()
			controller.cmdrServiceClient:SetAdminOnly(true)
		end).toThrow("Set before PromiseCmdr is called")

		controller:Destroy()
	end)
end)
