--!strict
--[=[
	Runs managed plugins: Rojo projects studio-bridge builds and sends, run the
	way Studio runs an installed plugin, for as long as this plugin stays
	loaded. It is the only way studio-bridge installs code into Studio.

	Each plugin's tree is parented to the container, the studio-bridge plugin's
	`Plugin`, where Studio starts its `RunContext` `Plugin` Scripts. Their first
	line asks [ManagedPluginProxyProvider], which the host also parents there,
	for the [ManagedPluginProxy] that stands in for `plugin`.

	The host can also add code to a plugin it runs, as one more of the plugin's
	Scripts with its own proxy: a file added with `action run -f`, which stays,
	or a `console exec --plugin` run. Only
	studio-bridge's own actions can ask for that, and no code can be added to
	them, so a plugin never runs code in another.

	A playtest can't deserialize a plugin, so the host plants the plugins a
	playtest needs into it before it starts, and the host in each playtest
	session starts them by calling their `PluginEntry` module rather than
	running their Scripts.

	@class PluginHost
]=]

local require = require(script.Parent.loader).load(script)

local ManagedPlugin = require("ManagedPlugin")
local ManagedPluginCode = require("ManagedPluginCode")
local StudioBridgeLogUtils = require("StudioBridgeLogUtils")

local PLANTED_FOLDER_NAME = "StudioBridgePlaytestPlugins"
local PLAYTEST_ID_ATTRIBUTE = "PlaytestId"
local HASH_ATTRIBUTE = "Hash"
local ENTRY_MODULE_NAME = "PluginEntry"
local EXEC_SCRIPT_NAME = "StudioBridgeExec"
local SCRIPT_START_TIMEOUT_SECONDS = 10

local PluginHost = {}
PluginHost.ClassName = "PluginHost"
PluginHost.__index = PluginHost
PluginHost.PLANTED_FOLDER_NAME = PLANTED_FOLDER_NAME

-- studio-bridge's own actions, which alone may add code to other plugins
PluginHost.ACTIONS_PLUGIN_ID = "@quenty/studio-bridge-actions-plugin"
PluginHost.EDIT_ONLY_MESSAGE =
	"Code runs in a managed plugin in Edit only, and this is a playtest. Target the Edit session with --context edit."

export type PluginHost = typeof(setmetatable(
	{} :: {
		_plugin: Plugin?,
		_container: Instance?,
		_clearProxyProviderHost: (() -> ())?,
		_plugins: { [string]: ManagedPlugin.ManagedPlugin },
	},
	{} :: typeof({ __index = PluginHost })
))

--[=[
	Constructs a host.

	@param plugin Plugin -- The real `Plugin` that proxies forward to
	@param container Instance -- Where plugin trees are parented, the `Plugin` itself
	@param proxyProviderModule ModuleScript -- The [ManagedPluginProxyProvider] module
	@return PluginHost
]=]
function PluginHost.new(plugin: Plugin, container: Instance, proxyProviderModule: ModuleScript): PluginHost
	assert(typeof(container) == "Instance", "Bad container")
	assert(
		typeof(proxyProviderModule) == "Instance" and proxyProviderModule:IsA("ModuleScript"),
		"Bad proxyProviderModule"
	)

	local self = PluginHost._new(plugin, container)

	proxyProviderModule.Parent = container
	self._clearProxyProviderHost = (require :: any)(proxyProviderModule).SetHost({
		GetProxy = function(guestScript: Instance)
			return self:GetProxy(guestScript)
		end,
		RunBody = function(guestScript: Instance, body: (...any) -> ...any)
			self:_findCode(guestScript):RunBody(body)
		end,
	})

	return self
end

--[=[
	Constructs a host for a playtest studio-bridge planted itself into, where
	there is no `Plugin`. It can only start planted plugins.

	@return PluginHost
]=]
function PluginHost.newPlanted(): PluginHost
	return PluginHost._new(nil, nil)
end

function PluginHost._new(plugin: Plugin?, container: Instance?): PluginHost
	local self: PluginHost = setmetatable({} :: any, PluginHost)

	self._plugin = plugin
	self._container = container
	self._clearProxyProviderHost = nil
	self._plugins = {}

	return self
end

--[=[
	The hash `pluginId` is installed with, or `nil` when it isn't installed.

	@param pluginId string
	@return string?
]=]
function PluginHost.GetHash(self: PluginHost, pluginId: string): string?
	local managedPlugin = self._plugins[pluginId]
	return if managedPlugin then managedPlugin:GetHash() else nil
end

--[=[
	Installs a plugin from its deserialized tree, unloading whatever was
	installed as `pluginId` first. Parenting the tree starts its scripts.

	@param pluginId string
	@param hash string
	@param roots { Instance }
]=]
function PluginHost.Install(self: PluginHost, pluginId: string, hash: string, roots: { Instance })
	assert(type(pluginId) == "string", "Bad pluginId")
	assert(type(hash) == "string", "Bad hash")
	assert(type(roots) == "table", "Bad roots")

	local container = self._container
	assert(container, "This host can't install plugins")

	self:Uninstall(pluginId)

	self._plugins[pluginId] = ManagedPlugin.new(self._plugin, pluginId, hash, roots)
	for _, root in roots do
		root.Parent = container
	end
end

--[=[
	Copies the installed plugins `pluginIds` into a folder for the playtest
	`playtestId`, as their trees were before they ran. Its Scripts are disabled,
	so nothing runs until a playtest session starts them.

	@param pluginIds { string }
	@param playtestId string
	@return Folder -- For the caller to parent where every playtest session can see it
]=]
function PluginHost.Plant(self: PluginHost, pluginIds: { string }, playtestId: string): Folder
	local folder = Instance.new("Folder")
	folder.Name = PLANTED_FOLDER_NAME
	folder:SetAttribute(PLAYTEST_ID_ATTRIBUTE, playtestId)

	for _, pluginId in pluginIds do
		local managedPlugin = self._plugins[pluginId]
		if not managedPlugin then
			folder:Destroy()
			error(`{pluginId} isn't installed, so it can't run in the playtest. Run the command again.`, 0)
		end

		local pluginFolder = Instance.new("Folder")
		pluginFolder.Name = pluginId
		pluginFolder:SetAttribute(HASH_ATTRIBUTE, managedPlugin:GetHash())
		for _, root in managedPlugin:CloneTemplates() do
			PluginHost._disableScripts(root)
			root.Parent = pluginFolder
		end
		pluginFolder.Parent = folder
	end

	return folder
end

--[=[
	Finds the plugins planted under `parent` for the playtest `playtestId`.

	@param parent Instance
	@param playtestId string
	@return Folder?
]=]
function PluginHost.findPlanted(parent: Instance, playtestId: string): Folder?
	for _, child in parent:GetChildren() do
		if
			child.Name == PLANTED_FOLDER_NAME
			and child:IsA("Folder")
			and child:GetAttribute(PLAYTEST_ID_ATTRIBUTE) == playtestId
		then
			return child
		end
	end
	return nil
end

--[=[
	Starts the plugins in a folder [PluginHost.Plant] made, by calling each
	one's `PluginEntry.start` with its proxy `plugin`. A plugin that fails to
	start is skipped with a warning.

	@param folder Folder
]=]
function PluginHost.StartPlanted(self: PluginHost, folder: Folder)
	for _, pluginFolder in folder:GetChildren() do
		local pluginId = pluginFolder.Name
		local hash = pluginFolder:GetAttribute(HASH_ATTRIBUTE)
		local roots = pluginFolder:GetChildren()
		if type(hash) ~= "string" then
			continue
		end

		self:Uninstall(pluginId)

		local managedPlugin = ManagedPlugin.new(self._plugin, pluginId, hash, roots)
		self._plugins[pluginId] = managedPlugin

		local ok, err = pcall(PluginHost._startEntry, roots, managedPlugin:GetProxy())
		if not ok then
			StudioBridgeLogUtils.warn(`{pluginId} couldn't start in this playtest: {err}`)
		end
	end
end

function PluginHost._startEntry(roots: { Instance }, proxy: any)
	for _, root in roots do
		local entry = root:FindFirstChild(ENTRY_MODULE_NAME)
		if entry and entry:IsA("ModuleScript") then
			(require :: any)(entry).start(proxy)
			return
		end
	end
	error(`it has no {ENTRY_MODULE_NAME} module`, 0)
end

function PluginHost._disableScripts(root: Instance)
	for _, instance in root:GetDescendants() do
		if instance:IsA("BaseScript") then
			instance.Enabled = false
		end
	end
	if root:IsA("BaseScript") then
		root.Enabled = false
	end
end

--[=[
	Unloads `pluginId`.

	@param pluginId string
	@return boolean -- Whether it was installed
]=]
function PluginHost.Uninstall(self: PluginHost, pluginId: string): boolean
	local managedPlugin = self._plugins[pluginId]
	if not managedPlugin then
		return false
	end

	self._plugins[pluginId] = nil
	managedPlugin:Destroy()
	return true
end

--[=[
	The installed plugin `pluginId`.

	@param pluginId string
	@return ManagedPlugin?
]=]
function PluginHost.GetPlugin(self: PluginHost, pluginId: string): ManagedPlugin.ManagedPlugin?
	return self._plugins[pluginId]
end

--[=[
	Every installed plugin, sorted by id.

	@return { ManagedPlugin }
]=]
function PluginHost.GetPlugins(self: PluginHost): { ManagedPlugin.ManagedPlugin }
	local plugins: { ManagedPlugin.ManagedPlugin } = {}
	for _, managedPlugin in self._plugins do
		table.insert(plugins, managedPlugin)
	end
	table.sort(plugins, function(a, b)
		return a:GetPluginId() < b:GetPluginId()
	end)
	return plugins
end

--[=[
	The proxy `plugin` for a script in an installed plugin's tree.

	@param guestScript Instance
	@return table
]=]
function PluginHost.GetProxy(self: PluginHost, guestScript: Instance): any
	return self:_findCode(guestScript):GetProxy()
end

function PluginHost._findCode(self: PluginHost, guestScript: Instance): ManagedPluginCode.ManagedPluginCode
	for _, managedPlugin in self._plugins do
		local code = managedPlugin:FindCode(guestScript)
		if code then
			return code
		end
	end

	error(`{guestScript:GetFullName()} isn't part of a plugin studio-bridge runs`, 3)
end

--[=[
	Whether `pluginId` is studio-bridge's own actions, the one plugin allowed
	to add code to others.

	@param pluginId string
	@return boolean
]=]
function PluginHost.IsActionsPlugin(pluginId: string): boolean
	return pluginId == PluginHost.ACTIONS_PLUGIN_ID
end

--[=[
	Adds `source` to the plugin `pluginId` for one run, as a Script with its
	own proxy `plugin`, and returns the Script's body without running it.
	Calling the remover removes the Script, firing its proxy's `Unloading`.
	Edit only.

	@param pluginId string
	@param source string
	@param parentPath { string }? -- The names from the plugin's root down to the Script's parent; the root when nil
	@return (...any) -> ...any -- The body, which takes the run's arguments
	@return () -> () -- Removes the Script
]=]
function PluginHost.LoadScriptAsync(
	self: PluginHost,
	pluginId: string,
	source: string,
	parentPath: { string }?
): ((...any) -> ...any, () -> ())
	return self:_getGuest(pluginId):LoadScriptAsync(EXEC_SCRIPT_NAME, source, SCRIPT_START_TIMEOUT_SECONDS, parentPath)
end

--[=[
	Adds a file to the plugin `pluginId` that stays until it's replaced or the
	plugin unloads, as a Script named `name` with its own proxy `plugin`. It replaces the file added as `name`, firing that
	one's `Unloading` first, unless that one has the same hash. Waits for the
	file's body to run, and errors if it fails. Edit only.

	@param pluginId string
	@param name string
	@param hash string
	@param source string
	@param parentPath { string }? -- The names from the plugin's root down to the Script's parent; the root when nil
	@return boolean -- Whether it was skipped, since the same file was already added
]=]
function PluginHost.InstallScriptAsync(
	self: PluginHost,
	pluginId: string,
	name: string,
	hash: string,
	source: string,
	parentPath: { string }?
): boolean
	local managedPlugin = self:_getGuest(pluginId)
	if managedPlugin:GetScriptHash(name) == hash then
		return true
	end

	managedPlugin:InstallScriptAsync(name, hash, source, SCRIPT_START_TIMEOUT_SECONDS, parentPath)
	return false
end

--[=[
	Removes the file added to the plugin `pluginId` as `name`, firing its
	`Unloading`.

	@param pluginId string
	@param name string
	@return boolean -- Whether there was one
]=]
function PluginHost.RemoveScript(self: PluginHost, pluginId: string, name: string): boolean
	local managedPlugin = self._plugins[pluginId]
	return if managedPlugin then managedPlugin:RemoveScript(name) else false
end

-- A plugin code can be added to: installed in Edit, and not studio-bridge's own actions
function PluginHost._getGuest(self: PluginHost, pluginId: string): ManagedPlugin.ManagedPlugin
	assert(type(pluginId) == "string", "Bad pluginId")

	if not self._container then
		error(PluginHost.EDIT_ONLY_MESSAGE, 0)
	end
	if PluginHost.IsActionsPlugin(pluginId) then
		error(`No code can be added to {pluginId}, studio-bridge's own actions.`, 0)
	end

	local managedPlugin = self._plugins[pluginId]
	if not managedPlugin then
		error(`{pluginId} isn't installed in this session.`, 0)
	end
	return managedPlugin
end

--[=[
	Unloads every plugin.
]=]
function PluginHost.Destroy(self: PluginHost)
	for pluginId in table.clone(self._plugins) do
		self:Uninstall(pluginId)
	end

	if self._clearProxyProviderHost then
		self._clearProxyProviderHost()
		self._clearProxyProviderHost = nil
	end
end

return PluginHost
