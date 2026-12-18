--# selene: allow(incorrect_standard_library_use)
--[[
	Turns a Rojo build of a project into a managed plugin: every script Studio
	would run in an installed plugin becomes a RunContext Plugin Script whose
	first line swaps in the studio-bridge proxy `plugin`.

	Usage: lune run transform-managed-plugin.lua <input.rbxm> <output.rbxm>
]]
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local ManagedPluginScriptUtils = require("./ManagedPluginScriptUtils")

local inputPath = process.args[1]
local outputPath = process.args[2]

if not inputPath or not outputPath then
	process.exit(1)
end

local function isEnabled(instance)
	-- Lune reads Disabled, the property a model file stores
	return not instance.Disabled
end

local function convertToPluginScript(instance)
	if instance.ClassName == "Script" then
		instance.RunContext = roblox.Enum.RunContext.Plugin
		instance.Source = ManagedPluginScriptUtils.injectProxyLine(instance.Source)
		return instance
	end

	local pluginScript = roblox.Instance.new("Script")
	pluginScript.Name = instance.Name
	pluginScript.RunContext = roblox.Enum.RunContext.Plugin
	pluginScript.Source = ManagedPluginScriptUtils.injectProxyLine(instance.Source)
	for name, value in instance:GetAttributes() do
		pluginScript:SetAttribute(name, value)
	end
	for _, tag in instance:GetTags() do
		pluginScript:AddTag(tag)
	end
	for _, child in instance:GetChildren() do
		child.Parent = pluginScript
	end
	pluginScript.Parent = instance.Parent
	instance:Destroy()

	return pluginScript
end

local roots = roblox.deserializeModel(fs.readFile(inputPath))

local scripts = {}
for _, root in roots do
	table.insert(scripts, root)
	for _, descendant in root:GetDescendants() do
		table.insert(scripts, descendant)
	end
end

for _, instance in scripts do
	local className = instance.ClassName
	if className ~= "Script" and className ~= "LocalScript" then
		continue
	end

	local runContext = if className == "Script" then instance.RunContext.Name else "Legacy"
	if ManagedPluginScriptUtils.runsInPlugin(className, runContext, isEnabled(instance)) then
		local converted = convertToPluginScript(instance)
		local rootIndex = table.find(roots, instance)
		if rootIndex then
			roots[rootIndex] = converted
		end
	end
end

fs.writeFile(outputPath, roblox.serializeModel(roots))
