--!strict
--[[
	@class PluginHost.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local PluginHostTestUtils = require("PluginHostTestUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("PluginHost.new", function()
	it("should parent the proxy provider into the container", function()
		local controller = PluginHostTestUtils.setup()
		local _host, proxyProviderModule = controller.newHost()

		expect(proxyProviderModule.Parent).toBe(controller.container)

		controller:Destroy()
	end)
end)

describe("PluginHost.Install", function()
	it("should parent the tree into the container and remember its hash", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()

		host:Install("plugin-a", "hash-1", { tree })

		expect(tree.Parent).toBe(controller.container)
		expect(host:GetHash("plugin-a")).toEqual("hash-1")

		controller:Destroy()
	end)

	it("should unload what was installed under the same id first", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local oldTree = controller.newTree("Old")
		host:Install("plugin-a", "hash-1", { oldTree })
		local unloaded = false
		host:GetProxy(oldTree).Unloading:Connect(function()
			unloaded = true
		end)

		local newTree = controller.newTree("New")
		host:Install("plugin-a", "hash-2", { newTree })

		expect(unloaded).toEqual(true)
		expect(oldTree.Parent).toBeNil()
		expect(newTree.Parent).toBe(controller.container)
		expect(host:GetHash("plugin-a")).toEqual("hash-2")

		controller:Destroy()
	end)
end)

describe("PluginHost.GetProxy", function()
	it("should give a script in a tree its plugin's proxy", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local firstTree, firstMain = controller.newTree()
		local secondTree, secondMain = controller.newTree()
		host:Install("plugin-a", "hash-1", { firstTree })
		host:Install("plugin-b", "hash-1", { secondTree })

		local firstProxy = host:GetProxy(firstMain)

		expect(tostring(firstProxy)).toEqual("plugin-a")
		expect(host:GetProxy(firstTree)).toBe(firstProxy)
		expect(host:GetProxy(secondMain)).never.toBe(firstProxy)

		controller:Destroy()
	end)

	it("should refuse a script outside every tree", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()

		expect(function()
			host:GetProxy(controller.container)
		end).toThrow("isn't part of a plugin studio-bridge runs")

		controller:Destroy()
	end)

	it("should be what the proxy provider hands a script", function()
		local controller = PluginHostTestUtils.setup()
		local host, proxyProviderModule = controller.newHost()
		local tree, main = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })

		local getProxy = (require :: any)(proxyProviderModule)

		expect(getProxy(main)).toBe(host:GetProxy(main))

		controller:Destroy()
	end)
end)

describe("PluginHost.Uninstall", function()
	it("should unload the plugin and report whether it was installed", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })

		expect(host:Uninstall("plugin-a")).toEqual(true)
		expect(host:Uninstall("plugin-a")).toEqual(false)
		expect(tree.Parent).toBeNil()
		expect(host:GetHash("plugin-a")).toBeNil()

		controller:Destroy()
	end)
end)

describe("PluginHost.GetPlugins", function()
	it("should list every installed plugin, sorted by id", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-b", "hash-1", { controller.newTree() })
		host:Install("plugin-a", "hash-2", { controller.newTree() })

		local pluginIds = {}
		for _, managedPlugin in host:GetPlugins() do
			table.insert(pluginIds, managedPlugin:GetPluginId())
		end

		expect(pluginIds).toEqual({ "plugin-a", "plugin-b" })

		controller:Destroy()
	end)
end)

describe("PluginHost.Destroy", function()
	it("should unload every plugin and stop handing out proxies", function()
		local controller = PluginHostTestUtils.setup()
		local host, proxyProviderModule = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })
		local getProxy = (require :: any)(proxyProviderModule)

		host:Destroy()

		expect(tree.Parent).toBeNil()
		expect(function()
			getProxy(tree)
		end).toThrow("isn't hosting managed plugins")

		controller:Destroy()
	end)
end)
