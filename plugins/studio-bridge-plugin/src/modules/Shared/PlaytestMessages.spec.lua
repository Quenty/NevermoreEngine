--!strict
--[[
	@class PlaytestMessages.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ActionRouter = require("ActionRouter")
local Jest = require("Jest")
local PlaytestMessages = require("PlaytestMessages")
local PluginHost = require("PluginHost")
local PluginHostTestUtils = require("PluginHostTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

local function setup()
	local controller: any = PluginHostTestUtils.setup()

	controller.host = controller.newHost()
	controller.template = controller.maid:Add(Instance.new("Script"))
	local modules = Instance.new("Folder")
	modules.Name = "modules"
	modules.Parent = controller.template
	controller.playtestId = `PlaytestMessagesSpec{HttpService:GenerateGUID(false)}`

	function controller.plant(pluginIds: { string }, bridge: any?): { Instance }
		local planted = PlaytestMessages._plant(ActionRouter.new(), {
			sendMessage = function() end,
			template = controller.template,
			pluginHost = controller.host,
		}, pluginIds, bridge, controller.playtestId)
		for _, instance in planted do
			controller.maid:GiveTask(instance)
		end
		return planted
	end

	return controller
end

describe("PlaytestMessages._plant", function()
	it("should plant the plugins it names where every playtest session can find them", function()
		local controller = setup()
		controller.host:Install("plugin-a", "hash-1", { controller.newTree() })

		local planted = controller.plant({ "plugin-a" }, nil)

		expect(#planted).toEqual(1)
		local folder = PluginHost.findPlanted(ReplicatedStorage, controller.playtestId)
		expect(folder).toBe(planted[1])
		expect((folder :: Folder):FindFirstChild("plugin-a")).never.toBeNil()

		controller:Destroy()
	end)

	it("should plant the bridge with its precompiled scripts", function()
		local controller = setup()

		local planted = controller.plant({}, { precompiled = { "return nil" } })

		expect(#planted).toEqual(1)
		expect(planted[1].Parent).toBe(ServerScriptService)
		expect(planted[1]:GetAttribute("PlaytestId")).toEqual(controller.playtestId)
		expect(planted[1]:FindFirstChild("Precompiled")).never.toBeNil()

		controller:Destroy()
	end)

	it("should plant nothing when a precompiled script doesn't compile", function()
		local controller = setup()
		controller.host:Install("plugin-a", "hash-1", { controller.newTree() })

		expect(function()
			controller.plant({ "plugin-a" }, { precompiled = { "local x = = 1" } })
		end).toThrow("Fix it, then run the command again")
		expect(PluginHost.findPlanted(ReplicatedStorage, controller.playtestId)).toBeNil()

		controller:Destroy()
	end)

	it("should refuse a plugin that isn't installed", function()
		local controller = setup()

		expect(function()
			controller.plant({ "plugin-a" }, nil)
		end).toThrow("plugin-a isn't installed")

		controller:Destroy()
	end)
end)
