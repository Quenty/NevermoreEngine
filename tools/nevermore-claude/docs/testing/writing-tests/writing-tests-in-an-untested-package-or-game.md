---
title: Writing Tests in an Untested Package or Game
sidebar_position: 3
---
<!-- Copied from docs/testing/writing-tests/writing-tests-in-an-untested-package-or-game.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Writing tests in an untested package or game

Each testable package needs:

1. **A `deploy.nevermore.json`** with a `test` target
2. **A Rojo project file** (typically `test/default.project.json`) that builds the test place
3. **A script template** (typically `test/scripts/Server/ServerMain.server.lua`) that boots the package and runs tests
4. **A `@quentystudios/jest-lua` dependency** in the package's `package.json` (plus a `jest.config.lua`, see below) — the first `.spec.lua` in a package that has never had one must add this. Without it every spec fails to *run* with `[Loader] - "Jest" is not available` (a load error, not an assertion failure), because `require("Jest")` resolves through the package's own dependency graph. Run `pnpm install` after adding it so the workspace symlink is created.
5. **A `@quenty/nevermore-test-runner` dependency**, for the same reason — the script template's `require("NevermoreTestRunnerUtils")` resolves through the package's own dependency graph.

## 1. deploy.nevermore.json

Run `nevermore deploy init` from inside a package directory. The interactive wizard will walk you through setting up the test target, or use flags for non-interactive setup:

```bash
# Interactive (recommended for first time)
nevermore deploy init

# Non-interactive
nevermore deploy init --yes --universe-id 12345 --create-place --project test/default.project.json --script-template test/scripts/Server/ServerMain.server.lua
```

The resulting config looks like:

```json
{
  "targets": {
    "test": {
      "universeId": 12345,
      "placeId": 67890,
      "project": "test/default.project.json",
      "scriptTemplate": "test/scripts/Server/ServerMain.server.lua"
    }
  }
}
```

## 2. Rojo project (test/default.project.json)

The test project maps the package into `ServerScriptService` so the test runner can find it:

```json
{
  "name": "MyPackageTest",
  "tree": {
    "$className": "DataModel",
    "ServerScriptService": {
      "$properties": {
        "LoadStringEnabled": true
      },
      "mypackage": {
        "$path": ".."
      },
      "Script": {
        "$path": "scripts/Server"
      }
    }
  }
}
```

## 3. Script template (test/scripts/Server/ServerMain.server.lua)

The script template is executed via Open Cloud (or locally via studio-bridge). It bootstraps the loader and delegates to `NevermoreTestRunnerUtils`:

```luau
--!nonstrict
--[[
	@class ServerMain
]]

local ServerScriptService = game:GetService("ServerScriptService")

local root = ServerScriptService.mypackage
local loader = root:FindFirstChild("LoaderUtils", true).Parent
local require = require(loader).bootstrapGame(root)

local NevermoreTestRunnerUtils = require("NevermoreTestRunnerUtils")

local results = NevermoreTestRunnerUtils.runTestsIfNeededAsync(root)
if results then
	return results
end
```

Replace `mypackage` with the key used in your Rojo project tree.

Return the guard's results, as above. A single package run reads its counts from what the
script returns, and a script that returns nothing falls back to scraping them out of the log,
with a warning. This matters because the engine truncates a long run's logs, and counts
scraped back out of that text are exactly what goes missing on the runs where they matter
most. The batch runner also finds results a script discarded, through a module every run
leaves them in, but a single run has no such fallback.

A package whose test place is a hand-driven demo (it boots a `ServiceBag` and sets up a scene to play in)
keeps that code — put the `runTestsIfNeededAsync` guard above it. The guard returns `nil` when script
source is unreadable, which is the case during ordinary play, so the demo still runs when you join the
place and only the cloud/local test runs take the early return.

## 4. jest.config.lua

Every testable package needs a `jest.config.lua` in its `src/` directory. This tells the test runner to discover `.spec` files:

```luau
return {
	testMatch = { "**/*.spec" },
}
```

## NevermoreTestRunnerUtils

The `@quenty/nevermore-test-runner` package provides `NevermoreTestRunnerUtils`, which handles the test execution lifecycle:

- If a `jest.config` is found under the given root, it runs Jest tests
- If no `jest.config` is found, boot success is the test (smoke test)
- Detects Open Cloud vs local execution context and exits appropriately
- Returns a [TestRunResults](https://quenty.github.io/NevermoreEngine/api/NevermoreTestRunnerUtils) table — counts, a capped failure
  list, and the run's verdict — or `nil` when no test run was attempted, which is how a real
  game server tells itself apart from a test place and falls through to its normal boot
