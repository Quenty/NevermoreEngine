---
title: Avoiding Concept Proliferation
sidebar_position: 3
---
<!-- Copied from docs/conventions/luau/avoiding-concept-proliferation.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Avoiding concept proliferation

Most problems in a Nevermore codebase have come up before: attaching a class to an instance, owning
state, letting packages talk to each other, small algorithms like a throttle. Each already has a
standard way of being solved. When new code solves one of them a new way, with its own helper,
names or shape, readers have one more thing to learn, and the next person has to choose between
the two. The convention is to avoid creating that third standard.

## Libraries over hand-written copies

There are two ways to keep a pattern consistent across a codebase. One is a shared API: every use
calls the same function, so they can't drift apart, and a search for that function finds them all.
The other is naming: every hand-written copy picks the same names and the same shape. The second is
much harder to keep up. Naming is famously hard, and in a large change every new name is another
chance to drift.

That's why Nevermore code reaches for a library first:

1. **An existing function**, such as an Rx operator, a `*Utils` module or another package, is the
   first choice, even when it adds a dependency the code could technically do without. It brings
   no new concept and no new names.
2. **The existing standard** comes next, when a pattern has to be written by hand. The
   [standard patterns](#standard-patterns) below list the common ones. For anything else, other
   code in the codebase doing the same thing shows the names and shape to use.
3. **Something new** comes last. When it's a pattern that will recur, it belongs in the table
   below.

Throttling a per-frame handler is a good example. The standard is `Rx.throttleTime`, or written by
hand, an `UPDATE_RATE` constant with a `lastUpdateTime` timestamp. A new `SAMPLE_INTERVAL` with a
`nextSample` timestamp would work just as well, and would be a third standard.

## Repeated code

The same applies on a smaller scale. When a few lines repeat, where the repetition lives decides
where the shared version goes:

- **Within one module**, it becomes a small private helper on that module, such as
  `MyClass._formatEntry(_self: MyClass, entry: Entry)` or `MyUtils._formatEntry(entry)`. See the
  [file structure](index.md#file-structure) conventions for where helpers live.
- **Across modules**, it belongs in a library, either an existing `*Utils` or a new one, so every
  caller shares one copy.
- **Generic operations**, like trimming a string, copying a table or checking whether a table is an
  array, almost always exist already. Search the packages before writing one. When one doesn't
  exist yet, it usually deserves a place in the library it belongs to, such as `Table` or `String`,
  rather than a private helper. Then the next person who needs it finds it there too.

## Fixing libraries at the root

Nevermore's libraries are extensive, and most generic helpers (converting a list to a set, table
and string utilities, Rx operators, promise helpers) already exist in one of them.

When a library almost fits, has a bug, or is missing something, the fix belongs in the library. A
workaround in the calling code helps only that caller, and tends to be copied by the next person
who hits the same problem. A fix in the library helps everyone who uses it. Outside the Nevermore
repo, a pull request upstream is welcome, and a `pnpm patch` can carry the fix until it ships.

## Rx over hand-wired events

Code that tracks a changing set of things, such as players, characters, children or tagged
instances, can wire the events by hand. That takes three pieces that have to agree: a handler for
things being added, one for things being removed, and a loop over what's already there. It's easy
to miss one. The `Rx*Utils` helpers (`RxPlayerUtils`, `RxInstanceUtils`, `RxCharacterUtils`,
`RxBinderUtils`) do all three, and the brio's maid cleans up when the thing goes away:

```lua
-- Hand-wired
self._maid:GiveTask(Players.PlayerAdded:Connect(onPlayerAdded))
self._maid:GiveTask(Players.PlayerRemoving:Connect(onPlayerRemoving))
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

-- Rx
self._maid:GiveTask(RxPlayerUtils.observePlayersBrio():Subscribe(function(brio)
	local maid, player = brio:ToMaidAndValue()
	maid:GivePromise(self:_promiseRoleIds(player))
end))
```

The Rx version also reads better. One subscription says "for each player, while they're here", and
the promise is cancelled when the player leaves.

## State belongs to an owner

State lives on something that owns it: a service in the ServiceBag, a class instance, or a struct
that's passed around. It doesn't live in a module. A mutable module-level variable, like a
`local cache = nil` that a function fills in later, is shared by every caller and every test, and
it never gets cleaned up. In a `*Utils` module, which is meant to be stateless, it's a sure sign
something is in the wrong place.

Caching an engine call, such as a web request or an `*Async` read, has a standard shape. The
`*Utils` function stays stateless. A `<Thing>ServiceCache` service wraps it with
`MemorizeUtils.memoize`, which is an LRU cache with a `maxSize`, and keeps the memoized function on
`self`. `AssetServiceCache` and `MarketplaceServiceCache` both work this way. Code that wants the
shared cache gets it from the service, and a static util with no service bag simply stays uncached.

A module-level `MemorizeUtils.memoize` is reasonable in one case: a pure function of data that never
changes, like engine reflection. Anything per player, or anything that can change, belongs in a
service.

## Standard patterns

These are the standard answers to problems that come up again and again. The standard API is the
first choice. Writing a pattern by hand is for when the library really doesn't fit, and then the
names listed here are the ones to use. When a new pattern settles, it gets a row here.

### Structure and lifecycle

| Pattern | Standard |
| --- | --- |
| Attach behavior to tagged instances | `Binder` (or `PlayerBinder` for players), with `XBase`/`X`/`XClient` classes |
| Attach behavior to every player, character or child as it comes and goes | `RxPlayerUtils`, `RxCharacterUtils`, `RxInstanceUtils` brios, not hand-wired `Added`/`Removed` events |
| Clean up what an object creates | `Maid`, with `self._maid:Add(...)` / `GivePromise(...)` |
| A class with a maid and `Destroy` | Inherit `BaseObject` |
| Hold shared or cached state | A service in the `ServiceBag`, or an instance field, never module-level state |
| Cache an engine call (`*Async`, web request) | A `<Thing>ServiceCache` service wrapping the `*Utils` function with `MemorizeUtils.memoize` |
| Let another package call you without depending on you | `TieDefinition` (`XInterface`) |
| Replicated configuration stored in instance attributes | `AdorneeData` (`XData`) |
| A value that changes and can be observed | `ValueObject` |
| A collection other code watches (a registry, a lookup by key, a membership list) | An observable collection (see below) |
| An event | `Signal` |
| Async work that can fail | `Promise` |
| A fixed set of named values | `SimpleEnum` |
| Client/server calls | `Remoting` |

#### Observable collections

The observable collections in `@quenty/observablecollection` underlie a lot of other patterns:
registries of providers, things grouped by key, who is in what, ranked lists. Whenever a table
would otherwise need a `Signal` or callbacks so other code can react to it changing, one of these
does the job, and its `Observe*` and `Observe*Brio` methods keep the code that watches it in Rx.

| Shape | Use |
| --- | --- |
| Key to value | `ObservableMap` |
| Set of values | `ObservableSet` |
| Ordered list | `ObservableList` |
| Sorted by a score | `ObservableSortedList` |
| Key to set of values | `ObservableMapSet` |
| Key to list of values | `ObservableMapList` |
| Key to count (reference counting) | `ObservableCountingMap` |

### Small algorithms

| Pattern | Reuse first | If you write it by hand |
| --- | --- | --- |
| Run something at most every N seconds (throttle) | `Rx.throttleTime(UPDATE_RATE)` on an observable | `UPDATE_RATE` constant, `lastUpdateTime` timestamp, and `if now - lastUpdateTime < UPDATE_RATE then return end` |
| Recompute only after inputs change | Derive it with Rx (`Rx.combineLatest`, `Rx.map`) so it updates itself | `_isDirty` flag, set when an input changes and cleared after recomputing |
| Unique names or ids for created things | | `<thing>Counter` on the instance or test controller |
| Retry with backoff | `PromiseRetryUtils` | Not settled yet. Pick a name here when it next comes up |

#### Throttle, in full

```lua
local UPDATE_RATE = 0.1

local lastUpdateTime = 0
maid:GiveTask(RunService.Stepped:Connect(function()
	local now = os.clock()
	if now - lastUpdateTime < UPDATE_RATE then
		return
	end
	lastUpdateTime = now

	-- work
end))
```

Track the last time it ran, not the next time it may run. Code around a throttle usually tracks
other `last*` timestamps already, and `nextSample`-style names add a second way of thinking about
time.
