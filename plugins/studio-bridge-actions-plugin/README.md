## Studio-Bridge-Actions-Plugin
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

The actions [studio-bridge](../../tools/studio-bridge/README.md) runs in Studio: running Luau, reading logs, finding and inspecting instances, capturing the viewport and the rest. Each action's `.lua` lives next to the command that uses it, in `tools/studio-bridge/src/commands/`; `src/modules/Shared/Actions.project.json` maps that folder into this plugin.

You don't install this package yourself. studio-bridge's `npm run build` builds it, and the CLI installs it into Studio as a [managed plugin](../../tools/studio-bridge/docs/managed-plugins.md). `src/modules/Shared/StudioBridgeActions.lua` registers each action, and `src/PluginEntry.lua` starts them, both from the entry Script and in a playtest the actions were planted into.

## Working on this package

Run the specs with `nevermore test --cloud` from this directory.
