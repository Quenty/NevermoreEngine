## StudioBridgeUtils

<div align="center">
  <a href="http://quenty.github.io/NevermoreEngine/">
    <img src="https://github.com/Quenty/NevermoreEngine/actions/workflows/docs.yml/badge.svg" alt="Documentation status" />
  </a>
  <a href="https://discord.gg/mhtGUS8">
    <img src="https://img.shields.io/discord/385151591524597761?color=5865F2&label=discord&logo=discord&logoColor=white" alt="Discord" />
  </a>
  <a href="https://github.com/Quenty/NevermoreEngine/actions">
    <img src="https://github.com/Quenty/NevermoreEngine/actions/workflows/build.yml/badge.svg" alt="Build and release status" />
  </a>
</div>

Contract between studio-bridge and the plugins that offer it actions

<div align="center"><a href="https://quenty.github.io/NevermoreEngine/api/StudioBridgeRegistry">View docs →</a></div>

## Installation

```
npm install @quenty/studio-bridge-utils --save
```

## Usage

Give studio-bridge an action an agent or a script can call, from a plugin it runs. The action goes
away when the plugin unloads.

```lua
local registry = StudioBridgeRegistry.new(plugin)

registry:RegisterAction({
	Name = "CountInstances",
	Description = "Counts the instances of a class in the workspace",
	Args = {
		{ Type = "string", Name = "ClassName", Description = "The class to count, such as BasePart" },
	},
}, function(_context, className)
	local count = 0
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA(className) then
			count += 1
		end
	end
	return count
end)

plugin.Unloading:Connect(function()
	registry:Destroy()
end)
```

## Features

- Uses Cmdr's definition shape: `Name`, `Description` and `Args`.
- A registry is an object you own, so it works with `Maid` and removes everything it registered when destroyed.
- Depends only on Roblox, so a plugin that doesn't use Nevermore can use it.
- Does nothing in a plugin installed for real, so the same code runs either way.
- `ActionReply` and `InstanceRef` shape what a handler answers, the same way studio-bridge's own actions do.
