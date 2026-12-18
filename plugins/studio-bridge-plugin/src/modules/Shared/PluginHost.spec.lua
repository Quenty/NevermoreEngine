--!strict
--[[
	@class PluginHost.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local PluginHost = require("PluginHost")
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

describe("PluginHost.LoadScriptAsync", function()
	it("should run the code at the plugin's root with its own proxy, and hand back its body", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })

		local body, remove =
			host:LoadScriptAsync("plugin-a", "return script.Parent, plugin, plugin == ..., select('#', ...)")
		local parent, proxy, _isSame, count = body("a", "b")

		expect(parent).toBe(tree)
		expect(tostring(proxy)).toEqual("plugin-a")
		expect(proxy).never.toBe(host:GetProxy(tree))
		expect(count).toEqual(2)

		remove()
		controller:Destroy()
	end)

	it("should run the code under the instance parentPath names, beside a module there", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		local modules = Instance.new("Folder")
		modules.Name = "modules"
		modules.Parent = tree
		local server = Instance.new("Folder")
		server.Name = "Server"
		server.Parent = modules
		host:Install("plugin-a", "hash-1", { tree })

		local body, remove = host:LoadScriptAsync("plugin-a", "return script.Parent", { "modules", "Server" })

		expect(body()).toBe(server)

		remove()
		controller:Destroy()
	end)

	it("should refuse a parentPath the plugin's tree doesn't have", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-a", "hash-1", { controller.newTree() })

		expect(function()
			host:LoadScriptAsync("plugin-a", "return 1", { "modules", "Missing" })
		end).toThrow("plugin-a has nothing at modules.Missing")

		controller:Destroy()
	end)

	it("should fire the run's Unloading and remove its Script when removed", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })
		local pluginUnloaded = false
		host:GetProxy(tree).Unloading:Connect(function()
			pluginUnloaded = true
		end)

		local body, remove = host:LoadScriptAsync("plugin-a", "return plugin, script")
		local proxy, runScript = body()
		local runUnloaded = false
		proxy.Unloading:Connect(function()
			runUnloaded = true
		end)
		remove()

		expect(runUnloaded).toEqual(true)
		expect(pluginUnloaded).toEqual(false)
		expect(runScript.Parent).toBeNil()

		controller:Destroy()
	end)

	it("should drop the handlers the run registered once it's removed", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-a", "hash-1", { controller.newTree() })

		local body, remove = host:LoadScriptAsync(
			"plugin-a",
			'plugin.__studioBridgeHost:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, function() return {} end)'
		)
		body()
		local managedPlugin = host:GetPlugin("plugin-a") :: any
		expect(managedPlugin:GetRegistration("Ping")).never.toBeNil()

		remove()

		expect(managedPlugin:GetRegistration("Ping")).toBeNil()

		controller:Destroy()
	end)

	it("should refuse studio-bridge's own actions", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install(PluginHost.ACTIONS_PLUGIN_ID, "hash-1", { controller.newTree() })

		expect(function()
			host:LoadScriptAsync(PluginHost.ACTIONS_PLUGIN_ID, "return 1")
		end).toThrow("No code can be added")

		controller:Destroy()
	end)

	it("should refuse a plugin that isn't installed", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()

		expect(function()
			host:LoadScriptAsync("plugin-a", "return 1")
		end).toThrow("plugin-a isn't installed")

		controller:Destroy()
	end)

	it("should refuse in a playtest host", function()
		local controller = PluginHostTestUtils.setup()
		local planted = controller.maid:Add(PluginHost.newPlanted())

		expect(function()
			planted:LoadScriptAsync("plugin-a", "return 1")
		end).toThrow("Edit only")

		controller:Destroy()
	end)
end)

describe("PluginHost.InstallScriptAsync", function()
	it("should run the file once at the plugin's root, where its registrations stay", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })

		host:InstallScriptAsync(
			"plugin-a",
			"Tools",
			"hash-1",
			'plugin.__studioBridgeHost:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, function() return { parent = script.Parent.Name } end)'
		)

		local registration = (host:GetPlugin("plugin-a") :: any):GetRegistration("Ping")
		expect(registration).never.toBeNil()
		expect(registration.handler()).toEqual({ parent = tree.Name })

		controller:Destroy()
	end)

	it("should add the file under the instance parentPath names", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		local modules = Instance.new("Folder")
		modules.Name = "modules"
		modules.Parent = tree
		host:Install("plugin-a", "hash-1", { tree })

		host:InstallScriptAsync(
			"plugin-a",
			"Tools",
			"hash-1",
			'plugin.__studioBridgeHost:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, function() return { parent = script.Parent.Name } end)',
			{ "modules" }
		)

		local registration = (host:GetPlugin("plugin-a") :: any):GetRegistration("Ping")
		expect(registration.handler()).toEqual({ parent = "modules" })

		controller:Destroy()
	end)

	it("should skip a file added with the same hash", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-a", "hash-1", { controller.newTree() })

		expect(host:InstallScriptAsync("plugin-a", "Tools", "hash-1", "local _ = 1")).toEqual(false)
		expect(host:InstallScriptAsync("plugin-a", "Tools", "hash-1", "local _ = 1")).toEqual(true)

		controller:Destroy()
	end)

	it("should fire the old file's Unloading and drop its handlers when it's replaced", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })
		local source =
			'plugin.__studioBridgeHost:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, function() return {} end)'
		host:InstallScriptAsync("plugin-a", "Tools", "hash-1", source)
		local oldScript = tree:FindFirstChild("Tools") :: Instance
		local unloaded = false
		host:GetProxy(oldScript).Unloading:Connect(function()
			unloaded = true
		end)

		host:InstallScriptAsync("plugin-a", "Tools", "hash-2", source)

		expect(unloaded).toEqual(true)
		expect(oldScript.Parent).toBeNil()
		expect((host:GetPlugin("plugin-a") :: any):GetRegistration("Ping")).never.toBeNil()

		controller:Destroy()
	end)

	it("should remove a file whose body errors, and report the error", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-a", "hash-1", { controller.newTree() })

		expect(function()
			host:InstallScriptAsync("plugin-a", "Tools", "hash-1", 'error("broken file")')
		end).toThrow("broken file")
		expect(#(host:GetPlugin("plugin-a") :: any):GetScripts()).toEqual(0)

		controller:Destroy()
	end)

	it("should refuse studio-bridge's own actions", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install(PluginHost.ACTIONS_PLUGIN_ID, "hash-1", { controller.newTree() })

		expect(function()
			host:InstallScriptAsync(PluginHost.ACTIONS_PLUGIN_ID, "Tools", "hash-1", "local _ = 1")
		end).toThrow("No code can be added")

		controller:Destroy()
	end)
end)

describe("PluginHost.RemoveScript", function()
	it("should fire the file's Unloading and remove its Script", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		host:Install("plugin-a", "hash-1", { tree })
		host:InstallScriptAsync("plugin-a", "Tools", "hash-1", "local _ = 1")
		local unloaded = false
		host:GetProxy(tree:FindFirstChild("Tools") :: Instance).Unloading:Connect(function()
			unloaded = true
		end)

		expect(host:RemoveScript("plugin-a", "Tools")).toEqual(true)
		expect(host:RemoveScript("plugin-a", "Tools")).toEqual(false)
		expect(unloaded).toEqual(true)
		expect(tree:FindFirstChild("Tools")).toBeNil()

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

describe("PluginHost.Plant", function()
	it("should copy the tree as it was installed, with its scripts disabled", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		local entry = Instance.new("Script")
		entry.Name = "Entry"
		entry.Parent = tree
		host:Install("plugin-a", "hash-1", { tree })
		Instance.new("Folder").Parent = tree

		local folder = controller.maid:Add(host:Plant({ "plugin-a" }, "playtest-1"))

		local pluginFolder = folder:FindFirstChild("plugin-a") :: Instance
		expect(pluginFolder:GetAttribute("Hash")).toEqual("hash-1")
		local copy = pluginFolder:FindFirstChild("Tree") :: Instance
		expect(#copy:GetChildren()).toEqual(2)
		expect((copy:FindFirstChild("Entry") :: Script).Enabled).toEqual(false)

		controller:Destroy()
	end)

	it("should be found again by its playtest id only", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		host:Install("plugin-a", "hash-1", { controller.newTree() })
		local parent = controller.maid:Add(Instance.new("Folder"))

		local folder = host:Plant({ "plugin-a" }, "playtest-1")
		folder.Parent = parent

		expect(PluginHost.findPlanted(parent, "playtest-1")).toBe(folder)
		expect(PluginHost.findPlanted(parent, "playtest-2")).toBeNil()

		controller:Destroy()
	end)
end)

describe("PluginHost.StartPlanted", function()
	it("should start each plugin through its PluginEntry with a proxy that can register handlers", function()
		local controller = PluginHostTestUtils.setup()
		local host = controller.newHost()
		local tree = controller.newTree()
		local entry = Instance.new("ModuleScript")
		entry.Name = "PluginEntry"
		entry.Source = [[
			return {
				start = function(plugin)
					plugin.__studioBridgeHost:RegisterHandler({ Name = "Ping", Description = "", Args = {} }, function()
						return {}
					end)
				end,
			}
		]]
		entry.Parent = tree
		host:Install("plugin-a", "hash-1", { tree })
		local folder = controller.maid:Add(host:Plant({ "plugin-a" }, "playtest-1"))

		local planted = controller.maid:Add(PluginHost.newPlanted())
		planted:StartPlanted(folder)

		local managedPlugin = planted:GetPlugin("plugin-a")
		expect(managedPlugin and managedPlugin:GetHash()).toEqual("hash-1")
		expect(managedPlugin and managedPlugin:GetRegistration("Ping")).never.toBeNil()

		controller:Destroy()
	end)
end)
