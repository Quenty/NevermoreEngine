# Managed plugins

A managed plugin is a Rojo project that studio-bridge builds, sends to a Studio session, and runs
the way Studio runs an installed plugin, for as long as that session lasts. It's how a project's
scripts can `require` their own modules and npm dependencies, how an agent can try out a plugin it
just wrote without installing it, and how studio-bridge ships its own actions.

## The three packages

| Package | What it is | How it gets into Studio |
| --- | --- | --- |
| `plugins/studio-bridge-plugin` | The host: the connection, discovery, playtest planting, and `PluginHost`, which installs and runs managed plugins | Installed for real, like any plugin, with its dependencies. Changes rarely, so it rarely needs reinstalling |
| `plugins/studio-bridge-actions-plugin` | Builds studio-bridge's own actions, whose `.lua` files sit next to their commands in `tools/studio-bridge/src/commands`, with the libraries only they use | As a managed plugin, the first one the host loads. A CLI upgrade swaps it without touching the host |
| `src/studio-bridge-utils` | The contract: `StudioBridgeRegistry`, `ActionReply`, `InstanceRef` | A dependency of the actions plugin and of any plugin that offers actions |

## Rules that keep built-in and guest code the same

Every rule here exists so that studio-bridge's own actions and a guest plugin's actions take the same
path. Two paths drift apart, and the drift spreads through the CLI, the protocol and the plugin.

- **`PluginHost` is the only way code gets installed.** It lives in `studio-bridge-plugin`. Hosting
  plugins is never itself an action.
- **Actions register through `StudioBridgeRegistry`**, built-in and guest alike. A registry is an
  object its owner creates and destroys, not a global. Definitions use Cmdr's table shape: `Name`,
  `Description`, `Args`.
- **Requests carry `{ pluginId, name, payload }`.** The host routes them. studio-bridge's actions are
  one `pluginId` among others, and each plugin's names are its own, so a guest can't register over
  ours.
- **Code we start runs as a plugin Script, following Roblox's contract.** It gets an injected
  `plugin`, a proxy with its own `Unloading`, which ends everything that code registered.
- **`console exec` without `--plugin` stays standalone.** Only studio-bridge's own actions run in the
  actions plugin's context. With `--plugin`, code runs in that plugin's context and requires through
  its loader, the same as the plugin's own code.

## Running a project like Studio runs a plugin

The guest's scripts stay Scripts, and Studio runs them. A Script whose `RunContext` is `Plugin` starts
as soon as it's parented anywhere under a plugin, so the host parents the guest's tree under its own
`Plugin` and lets the engine do the rest. Destroying the tree stops every script in it.

To get there, the CLI builds the project with Rojo and adjusts the scripts Roblox would run in an
installed plugin:

- **Each one becomes a `Script` with `RunContext` `Plugin`**, since a Legacy Script or a LocalScript
  added after a plugin loads never starts.
- **Its first line of code gains a call that swaps in a proxy `plugin`.** It goes after any `--!`
  directives and on the same line as the original code, so line numbers stay the same.

Scripts Roblox wouldn't run in a plugin (`Server` or `Client` RunContext, or disabled) are left as
they are, and stay inert.

The proxy forwards to the host's real `Plugin` and records what the guest creates, so uninstalling or
reloading leaves no toolbar button or widget behind. Its `Unloading` fires before the tree is
destroyed. It prefixes widget and action IDs and keeps settings separate per plugin, since a guest
installed both ways at once would otherwise collide with itself.

:::info What Roblox does, measured in Studio
In an installed plugin, Studio runs every Script at any depth (under Folders and other Scripts too),
and every LocalScript, then the Scripts whose `RunContext` is `Plugin`. Scripts with `RunContext`
`Server` or `Client`, and disabled Scripts, don't run. Each script sees the whole tree, and a
top-level script's `Parent` is the `Plugin`.

After the plugin has loaded, only a `RunContext` `Plugin` Script starts when it's added, at any depth
and after a `SerializationService` round trip. Its `plugin` is the plugin it was added to.

The `plugin` global reaches Scripts only. A ModuleScript reads `nil`, even inside a real plugin.
:::

## Running code against a plugin

| Command | What runs | Lifetime |
| --- | --- | --- |
| `console exec 'code'` or `-f file` | Code with no plugin context, as before | One run |
| `console exec --plugin [path] ...` | The same code, run as one of that plugin's Scripts | One run, then its `Unloading` fires |
| `action run [--plugin X] [-f file] Name` | An action, from a file added with `-f` or one the plugin registered itself | The file stays until a changed file with its name replaces it, `action remove`, or the plugin unloads |

`--plugin` with no path finds the plugin from `-f`: the nearest folder above the file with a
`default.project.json`. An exec and an action differ only in how long they last. Both run as plugin
Scripts and both use the registry, so anything that works in one works in the other.

The host installs each of these as one more piece of the plugin's code, beside the plugin's own
tree. Each piece gets its own proxy `plugin`, and removing a piece fires its `Unloading` and drops
what it created and registered, without touching the rest of the plugin:

- **The code becomes a `RunContext` `Plugin` Script where its file sits in the plugin's tree.** For
  a `-f` file the project builds, the CLI looks the file up in the project's Rojo sourcemap and the
  host parents the Script beside the module that file builds into, so `script.Parent` and its
  `require`s resolve exactly as they do for that module, whatever loader the plugin uses. Inline
  code, and a file the project doesn't build, go at the root of the tree.
- **Its first line hands its body to the host**, on the same line as the code so line numbers stay
  the same. For an exec run, the host gives the body to `execute`, which runs it the way it runs
  any code: one at a time, with the timeout, the output it captures and the return values it
  serializes. Then the host removes the Script.
- **A file added with `action run -f` runs its body in its own Script's thread**, so what it
  connects or spawns stops when it's removed, and the host waits for the body to finish before
  answering, so its actions are registered by the time the call comes. A body that errors is
  removed again and the error is reported. The file is named after its file name, so a changed
  file replaces the one with its name, and the host keeps its hash to skip an unchanged one.

An action is what `RegisterAction` registers. Its result always comes back as one message type,
`actionResult`, so the CLI reads any plugin's action the same way, and `action list` tells actions
apart from the raw handlers `RegisterHandler` registers, like studio-bridge's own.

Running code inside another plugin is the host's to grant. Only studio-bridge's own actions get
the call that does it, in the context of each request routed to them, and the host refuses to add
code to studio-bridge's own actions, so a guest can neither run code in another plugin nor reach
code into ours. Guests share one Luau VM with plugin security, so this keeps the API apart rather
than sandboxing them.

## Not covered yet

- **Plugins installed for real** can't offer actions to studio-bridge, since their code runs apart
  from ours. A TieDefinition or another lookup between plugins can fill this in later, inside
  `studio-bridge-utils`, without changing its callers.
- **A per-project list of plugins to load** would let `action run Name` skip `--plugin`. A plugin is
  never unloaded automatically, because a Studio session can be shared between projects.
- **Playtests.** A playtest can't use `SerializationService`, so guest plugins run in Edit only.
  studio-bridge's actions reach a playtest by being planted into it when it starts, as
  [the planted playtest bridge](playtest-bridge.md) describes.
