# The planted playtest bridge

Studio only loads plugins into a playtest when **Load user plugins on playtest** is on. When it's off, `studio-bridge` still needs a session inside the playtest, so `playtest start` plants a copy of the plugin into the place before the playtest begins.

With the setting on, the plugin itself provides the playtest's sessions, and only the actions are planted.

## What gets planted

| Where | As | Becomes |
|---|---|---|
| `ReplicatedStorage` | Folder | studio-bridge's actions, which every session of the playtest starts |
| `ServerScriptService` (setting off) | Script | the playtest's **server** session |
| `StarterPlayerScripts` (setting off, play mode only) | LocalScript | each player's **client** session |

The scripts are copies of the plugin's single entry script, `plugins/studio-bridge-plugin/src/init.server.lua`, and its modules. The playtest copies the edit place, so the copies come along and run as ordinary game scripts.

Because the edit plugin plants itself, a playtest always runs the plugin version installed in Edit. `playtest start` therefore requires the current plugin.

## The actions

studio-bridge's actions are a [managed plugin](managed-plugins.md), and a playtest can't install one, since `SerializationService` isn't available to it. So `playtest start` names the plugins to plant, and the Edit host copies their trees, as they were before they ran, into `ReplicatedStorage`, with their Scripts disabled. The host in each playtest session, planted or loaded by Studio, starts each one by requiring its `PluginEntry` module and calling `start` with a proxy `plugin`. A planted session has no `Plugin`, so its proxy offers only `Unloading` and the registry's host.

Only studio-bridge's actions are planted. Guest plugins run in Edit only.

## How a copy knows to run

The entry script checks for the `plugin` global, which only a plugin has. Without it, the script is a planted copy, and it starts only if the playtest's StudioTestService arguments name the playtest it was planted for.

A copy saved into a place, or left behind by an earlier playtest, never starts.

## What a playtest script can't do

A planted copy runs with game-script permissions, measured in a Studio playtest:

| Capability | In a playtest script |
|---|---|
| WebSocket to localhost (`CreateWebStreamClient`) | Works, even with HTTP requests off |
| `HttpService` to localhost | Refused. The bridge port comes from the StudioTestService arguments instead |
| `loadstring` | Off, and a plugin can't turn it on |
| Setting `ModuleScript.Source` | Refused |
| `SerializationService` | Unavailable |

So a planted copy can't compile code.

## Running code without compiling

Everything a planted copy runs must exist before the playtest starts.

- **Actions** are planted with the playtest, as above, and need nothing compiled.
- **`playtest run` scripts** are compiled ahead of time into ModuleScripts that the copy looks up by their exact source text. `playtest start` loads each one in Edit first, so a compile error shows there instead of being skipped silently.
- **Anything else** sent to a planted session fails with a message to turn on the setting.

## Updates during a playtest

A playtest keeps the actions it was started with. When the CLI has a newer build, for example after a rebuild, it can't install it there, so it uses the actions the playtest has and warns:

```
This playtest runs the actions of an older studio-bridge, so they may not do what this version does.
Run 'studio-bridge playtest restart' to update them.
```

## Gotcha

`LogService.MessageOut` reaches a playtest server a frame or two after the `print`, later than in a plugin. Code that captures output must wait a few frames before it stops listening.
