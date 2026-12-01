---
title: Writing PlayerMock Tests
sidebar_position: 1
---
<!-- Copied from docs/testing/writing-tests/writing-player-mock-tests.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Writing PlayerMock tests

A real `Player` cannot be `Instance.new`'d, and no client joins a headless test place — `Players.LocalPlayer`
is nil and `Players:GetPlayers()` is empty. Tests use **[PlayerMock](https://quenty.github.io/NevermoreEngine/api/PlayerMock)** (package
`@quenty/playermock`): a real `Instance` typed as `Player` that stands in anywhere production code touches a
player.

**The design contract is that it just works.** PlayerMock is the interception layer for everything that hits
I/O for a player — properties, character and backpack, remoting, ID-keyed engine calls (group rank, asset
ownership, ...). Core packages already branch on the mock internally, at the lowest level of the stack, so a
test creates a mock and drives production APIs unchanged. You should not need to know how the mock is
implemented to test against it; the API reference lives in the [moonwave docs](https://quenty.github.io/NevermoreEngine/api/PlayerMock).

If production code does **not** work against a mock, that is the package failing its contract — the fix is a
seam in the package (an `isMock` branch at the engine call, or a new domain in the `METHODS` table in
`PlayerMockMethodUtils.lua`), never a stub in your test or at a call site. If the package isn't yours to change, file
the gap upstream instead of working around it.

Add `@quenty/playermock` to the package's `package.json` (then `pnpm install`) before requiring it.

**Quick unit tests** construct mocks directly:

```luau
local PlayerMock = require("PlayerMock")

local player = PlayerMock.new({ UserId = 12345, AccountAge = 30 })
player.Parent = game:GetService("Players") -- where real players live; CreatePlayer does this for you

PlayerMock.write(player, "AccountAge", 31) -- mock a property
PlayerMock.writeLookup(player, "MarketplaceService.UserOwnsGamePassAsync", true, gamePassId)
```

`PlayerMock.writeLookup` injects the result of an engine call, keyed by the arguments that call turns on
(here the gamePassId). Domains are named after the canonical engine `Service.Method` the production code
path bottoms out in, and injected values are the raw engine result shape — the consuming util's real
parsing, fallback ordering, and reject paths all execute; only the engine call is stubbed. (For coherent
group rank/role pairs, see `GroupTestUtils.assignGroupInfo` in `@quenty/grouputils`.)

**Full-flow tests** use the services:

- Create mocks before or after booting bags — both work. `playerMockService:CreatePlayer({ UserId = 12345 })`
  ties the mock's lifetime to the bag (teardown cleans it up); a hand-built `PlayerMock.new` is yours to
  destroy.
- For client-realm code, designate the local player — before boot via
  `PlayerMock.setMockedLocalPlayer(player)` (the booting `PlayerMockServiceClient` adopts it, matching
  production where `Players.LocalPlayer` exists before any service runs), or after boot via
  `playerMockServiceClient:SetLocalPlayer(player)`. Client code resolves it as
  `Players.LocalPlayer or PlayerMock.getMockedLocalPlayer()`, and dummy-mode `Remoting` routes fires the
  same way — client↔server round-trips run headless against production remoting, with no loopback stubs.
- To run a server and a client bag in one DataModel, tell each bag its realm before `Init` with
  `serviceBag:GetService(TieRealmService):SetTieRealm(TieRealms.CLIENT)`. A headless test reports
  `RunService:IsServer()` even though nothing is running, so an untold bag infers the server. A service
  whose server behavior is unsafe outside a running game (`TemplateProvider` hides templates under a
  Camera) checks `TieRealmService:HasExplicitTieRealm()` and keeps its own inference otherwise.
- A mock carries Folder stand-ins for the engine-inserted containers `PlayerGui` and `PlayerScripts`
  (`PlayerMock.getPlayerGui` / `PlayerMock.getPlayerScripts`) — both classes are NotCreatable, so a Folder
  is the best a mock can do. That means an `IsA`-class-filtered observe (e.g.
  `RxInstanceUtils.observeLastNamedChildBrio(player, "PlayerScripts", "PlayerScripts")`) silently never
  fires against a mock; the seam is the explicit class branch
  `if PlayerMock.isMock(localPlayer) then "Folder" else "PlayerScripts"`. `LocalScript` **is**
  `Instance.new`-able server-side, so a test can parent e.g. an `RbxCharacterSounds` stand-in into the
  PlayerScripts Folder and assert production toggles its `Enabled`.
- One server-realm mock service may be alive at a time; multiple client services (simulated clients) may
  coexist, each knowing its own local player (`playerMockServiceClient:GetLocalPlayer()`).
- Destroy every mock the test creates. Leak detection is built in: a mock may not outlive the mock service
  that observed it — the next boot that sees one fails loudly.
- **Tear down client bags before the server bag** — explicitly, not via a shared maid (maid order is not a
  contract). Destroying the server side first destroys its mocks under a still-live client, and a mock's
  PlayerGui may hold mounted UI: client code reacting to the engine's destroy cascade through a
  ViewportFrame's `WorldModel` hard-crashes the engine, which cloud runs report only as a silent timeout.
  Production parity: a client is gone before its player is removed — no client ever watches its own
  PlayerGui die.

Behavior beyond seeded properties is emulated with real engine semantics rather than recorded:
`PlayerMock.loadCharacterAsync` is the spawn path (full avatar-loading event order, fresh `Backpack` per
spawn) and `PlayerMock.kick` really performs the removal sequence. See each function's docs.

:::warning
Never fork production behavior at a call site to survive a headless test — no `pcall` around
context-restricted engine calls, no gating on `RunService:IsRunning()`/`IsStudio()` environment queries.
Both silently change what production executes. The one acceptable `RunService` branch is **signal
selection**, and it lives centrally in `StepUtils`, never at call sites. `getAnimationStepSignal()`
returns `RenderStepped` on the client and `Stepped` (the physics pre-step) on a live server so
server-side writes stay in sync with constraints and replication (`SpringObject`, `TimedTween`);
`getSteppedSignal()` drops the client branch for per-frame bookkeeping that is not driving visuals
(`ScoredActionServiceClient` rescoring its pickers). Both fall back to `Heartbeat` on a non-running
DataModel, where `Stepped` never fires.

A loop reached through either getter therefore still ticks in a test place, so assert its effect by
waiting on the getter's signal rather than poking a different input to force an update. Wait
**twice**: the first fire may be the same one the code under test is already resuming from.
:::

## Adding a seam to a package

For package authors adding a seam, the branch is explicit and greppable — `PlayerMock.read`/`write` error on
anything that is not a mock, so the real-player branch stays a typed native access:

```luau
local userId = if PlayerMock.isMock(player) then PlayerMock.read(player, "UserId") else player.UserId

assert((typeof(player) == "Instance" and player:IsA("Player")) or PlayerMock.isMock(player), "Bad player")
```

`PlayerMock.findFirstAncestorMock` covers ancestor walks (`FindFirstAncestorWhichIsA("Player")` cannot see
the mock) and `PlayerMock.getMockByUserId` covers utils that only hold a `userId`. Code that enumerates or
watches the players present adds the mock counterparts alongside the engine calls, in the same body, so both
kinds of player flow through one code path — `PlayerMock.getMocks` beside `Players:GetPlayers()`, and
`PlayerMock.getMockAddedSignal` / `getMockRemovingSignal` beside `Players.PlayerAdded` / `PlayerRemoving`
(mocks are invisible to the `Players` service, so its events never fire for them).

Known limits — these are gaps in `player-mock`'s contract to fix there, not patterns to work around in tests:

- Headless UI mounts into the designated mock's PlayerGui automatically (`ScreenGuiService` falls back to
  it, resolved reactively — designation may happen after services boot). `SetGuiParent` remains for the
  cases that need an explicitly *sized* surface (e.g. a 1280×720 `Frame`), since nothing computes a
  viewport headless.
- Concurrent simulated clients are distinct only through their services — the ambient
  `PlayerMock.getMockedLocalPlayer()` global holds a single designation, so bag-less call sites (dummy-mode
  `Remoting`) see the most recent one.
- Per-player data with no lookup domain yet: add a domain to `LOOKUPS` rather than stubbing per call
  site.
