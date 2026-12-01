---
name: nevermore-unit-test-luau
description: "Write, run and fix Jest unit tests (.spec.lua) in any Nevermore-style Luau codebase (packages, games or plugins): the setup() controller, cleanup, shared TestUtils, promises, observables and PlayerMock. Use whenever you add, change, debug or review a spec, or set a package up for testing."
---

# Nevermore unit tests

Specs are ordinary Jest, run in a real Roblox place by `nevermore test` (locally) or
`nevermore test --cloud`. This applies to games and plugins as well as Nevermore packages: a game
with a `deploy.nevermore.json` test target runs its specs the same way.

## Read the guides

The testing guides ship with this plugin. Before writing a spec, read
[Writing tests](../../docs/testing/writing-tests/index.md): the shape of a spec, never waiting on
frames, cleaning up with the `setup()` controller, observables, and consuming rejections. Then read
the guide for what you're doing:

| Guide | Read it when |
| --- | --- |
| [Writing PlayerMock tests](../../docs/testing/writing-tests/writing-player-mock-tests.md) | The code touches players, or the spec runs a server and a client bag |
| [Writing tests with Roblox signals](../../docs/testing/writing-tests/writing-tests-with-roblox-signals.md) | The code uses step signals, humanoid states or anything frame-driven |
| [Writing tests in an untested package or game](../../docs/testing/writing-tests/writing-tests-in-an-untested-package-or-game.md) | Adding the first spec to a package or game |
| [Running tests](../../docs/testing/running-tests/index.md) | Running specs, or a run fails outside Jest's own results |

This skill adds the conventions for how specs are organized.

## Always run through `nevermore test`

Don't run specs through Lune, a standalone Luau runtime, or any other shim that fakes the engine. A
shim tests something other than what ships. If tests are too slow through the real runner, split
the code into smaller packages, or leave the slow integration-style specs out.

## Controller conventions

The guide's `setup()` / `Destroy()` controller is the shape of every spec. On top of it:

- **`setup()` is the only local function in a spec.** Every other helper is a field on the
  controller: factories (`newWidget`), actions (`storeAndAwaitLock`) and waits (`awaitOwn`). A free
  `local function makeWidget()` leaves ownership to every caller, and one of them will forget.
- **The result is always named `controller`**, never `service`, `context` or the thing under
  test, which is a field on it (`controller.widgetList`). With two worlds, name each
  `...Controller` (`serverController`, `clientController`).
- **No state outside the controller.** A spec has no module-level variables beyond requires and
  constants. A counter, cache or list of created things goes on the controller, so each test starts
  fresh:

  ```lua
  local controller
  controller = {
  	_remoteNameCounter = 0,
  	getNextRemoteName = function(): string
  		controller._remoteNameCounter += 1
  		return `Remote{controller._remoteNameCounter}`
  	end,
  	...
  }
  ```

- **`setup` takes options** (`setup({ messaging = true })`) rather than growing a second setup
  function.
- **Specs get the same standards as production code**: naming, typing, private fields.

## Splitting a large suite

A module starts with one spec beside it: `DataStore.spec.lua` next to `DataStore.lua`. As the module
grows features, that one file collects tests for unrelated behavior, and it gets hard to find a test
or to see at a glance what a failure is about. That's the point to split it by area:

```
DataStore.spec.lua                 -- the core behavior
DataStore.SessionLock.spec.lua     -- one area each
DataStore.LoadErrors.spec.lua
DataStore.GracefulClose.spec.lua
```

The name is `<Module>.<Area>.spec.lua`, with the area as a short PascalCase noun for the feature or
scenario: `SessionLock`, `ExportImport`, `Temperature`. The module name comes first, so a module's
specs sort together, and a failing file names the area that broke. `<Module>.spec.lua` keeps the core
behavior.

A good split is along a line the module already has: a feature (`HasSaveSlots.ExportImport`), a
failure mode (`DataStore.LoadErrors`), or a family of cases (`MetricUnit.Temperature`). Areas that
build a noticeably different world to test are natural candidates, since their setup stops cluttering
the rest. Size alone isn't the trigger: a long spec that tests one cohesive thing can stay whole. Once several of these files build the same world, the shared
setup moves into a `<Module>TestUtils`, as described below.

## Sharing setup between specs

Default to keeping `setup()` in the spec. Move it out when the duplication is real:

| Situation | Where it goes |
| --- | --- |
| One spec file uses it | A local `setup()` in that spec |
| Two or more specs in the package build the same world | `<Package>TestUtils.lua` beside them, with a `setup(options)` that returns the controller |
| Specs in *other* packages need it to test against this package | `<Thing>TestUtils` in **the package that owns the thing** |

- A shared controller gets an `export type <Package>TestController`. `DataStoreTestUtils` and
  `DeathReportTestUtils` are the examples to copy.
- Cross-package helpers live beside what they test: `PromiseTestUtils` in `promise`, `RxTestUtils`
  in `rx`, `GroupTestUtils` in `grouputils`, `BinderTestUtils` in `binder`. Check for one before
  writing an await or collect helper inside a spec.
- Don't share setup in advance. Specs that build *slightly* different worlds are better off with
  their own `setup()` than with one `setup` full of flags.

## Specs that boot a ServiceBag

A spec that boots a ServiceBag works more like an integration test: very useful, but slower to run
and to iterate on. Where behavior can be checked in a plain unit test, that keeps the loop short.

- A ServiceBag builds its own copy of every service it runs. Expose the instance
  `serviceBag:GetService(...)` returned on the controller and use that one. The module from
  `require` was never started, and calling it or binding through it fails. Binders work the same
  way.
- Register every service before `Init`.
- For a server and a client bag in one place (realms, players, teardown order), see
  [Writing PlayerMock tests](../../docs/testing/writing-tests/writing-player-mock-tests.md).
