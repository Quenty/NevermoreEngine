---
title: Writing Tests
sidebar_position: 1
---
<!-- Copied from docs/testing/writing-tests/index.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Writing tests

We use [Jest3](https://github.com/jsdotlua/jest-lua) via the Nevermore-compatible wrapper `@quentystudios/jest-lua`. The only difference from upstream Jest is how you access globals — require `Jest` and access them via `Jest.Globals`.

Test files must end in `.spec.lua` and live alongside the code they test (e.g. `src/Shared/MyUtils.spec.lua`).

## Example test

```luau
--!strict
--[[
	@class MyUtils.spec.lua
]]

local require = require(script.Parent.loader).load(script)

local Jest = require("Jest")
local MyUtils = require("MyUtils")

local describe = Jest.Globals.describe
local expect = Jest.Globals.expect
local it = Jest.Globals.it

describe("MyUtils", function()
	it("should do something", function()
		expect(MyUtils.doSomething()).toBe(true)
	end)
end)
```

## Performance

* Never wait for frames (task.wait(), Heartbeat, Stepped) in a test. Instead, use Jest fake timers, immediate work, or other strategies to avoid yielding or busy looping. You may also use a single StepUtils.deferWait() to flush events.
* Don't poll for a condition. Assert it right away. Attribute writes, `ObservableMap` changes and `PlayerBinder` binding a mock all happen before the next line, so a server and a client `ServiceBag` in one place replicate synchronously.
* `StepUtils.deferWait()` flushes one deferred step. If the code under test defers twice in a chain, you need two.
* Jest fake timers also replace `task.delay`, `task.wait` and `os.clock` inside package code, so a real delay like a retry backoff or a slow-reply threshold can be advanced with `jest.advanceTimersByTime`. This only holds for modules that the current spec file loaded first. A module an earlier spec already loaded keeps its real timers, and it does so silently. An advance followed by "nothing happened" then passes without testing anything, so check the timer actually fires (assert something happens at the deadline), not only that nothing happens before it.

## Self-documenting code

Spec files should be comment-free apart from lint directives (`--!strict`, `-- selene:`) and the
`@class` docstring — the code and test names carry the intent. Do **not** write prose headers above
`setup()` or other helpers describing what they build, comments narrating test flow, or comments
restating what an assertion checks — `setup()`/`Destroy()` is an established pattern and needs no
explanation. The only comment worth keeping is one documenting something impossible to infer from
the code (e.g. an engine-bug workaround, with a link). When in doubt, omit it.

## Clean up everything a test creates

Batch runs (and CI) execute every package's specs in **one shared place**, sequentially, under
`ServerScriptService.<package>`. There is no per-package isolation, so any background work a spec
leaves running keeps executing after the test ends and can throw during a *later* package's window —
which the runner reports as that innocent later package failing. A leaked `DataStore` auto-save loop
throwing during the `secrets` suite is a real example we hit.

So every object a test constructs must be torn down. Use the **`setup()` / `Destroy()` controller
pattern** — the standard across the codebase (see the `rogue-properties` specs and
`saveslot/.../HasSaveSlots.spec.lua`). A local `setup()` creates a `Maid`, `maid:Add`s the
`ServiceBag` and every object it builds, and returns a controller: named fields plus factory
functions, and a `Destroy` that cleans the maid. Each test calls `setup()`, does its work, and calls
`controller:Destroy()` at the end. This is the same object-ownership idiom the Hoarcekat stories use.

```luau
local function setup()
	local maid = Maid.new()

	local serviceBag = maid:Add(ServiceBag.new())
	serviceBag:GetService(require("SomeService"))
	serviceBag:Init()
	serviceBag:Start()

	local thing = maid:Add(SomeClass.new(serviceBag))

	local controller = {
		maid = maid,
		thing = thing,
		Destroy = function(_self)
			maid:DoCleaning()
		end,
	}

	maid:GiveTask(JestUtils.afterThis(controller))

	return controller
end

it("does a thing", function()
	local controller = setup()
	expect(controller.thing:DoSomething()).toEqual(true)
	controller:Destroy()
end)
```

Guidelines:

- `maid:Add` **every** object `setup()` creates, not just the `ServiceBag`. A standalone object the
  bag does not own — a manager, a `DataStore`, a bound class — keeps its background work (an auto-save
  loop, a subscription) running otherwise. This is the exact bug that leaked into the `secrets` suite.
- Destroying a server `ServiceBag` does not close the game, so work that only stops on game close
  outlives the bag — a `PlayerDataStoreService` store and its auto-save loop, for one. Close first:
  `PromiseTestUtils.awaitFulfilled(bindToCloseService:PromiseClose())`, then clean the maid.
- For objects a test builds on demand (multiple stores, per-test config), expose a factory that
  returns `maid:Add(X.new(...))` — e.g. a `newDataStore()` on the controller.
- Await a promise's value with `PromiseTestUtils.awaitFulfilled(promise)`, or its error with
  `awaitRejected`. Both error when the promise hangs or settles the other way, so the test fails at
  the await with nothing else to write. Do not hand-roll an `if not awaitSettled(...) then expect(...)
  controller:Destroy() return end` guard: the `expect` throws, so the lines after it never run.
- A test may still `:Destroy()` an object mid-test when that teardown *is* the behavior under test —
  the maid safely skips an already-destroyed object at `DoCleaning` (a destroyed `BaseObject` has its
  metatable nil'd), so there is no double-destroy.
- A plain object with no `ServiceBag` can skip the controller: create it in the test and
  `object:Destroy()` at the end (and in any early-return guard).

**Read a failure list from the top.** A failing `expect` throws, so the trailing
`controller:Destroy()` never runs and that test leaks everything it built into the shared place.
Later tests then fail for reasons of their own — timing out on an observable, seeing a slot that
should have been filtered — and those look like independent bugs. They are usually one bug plus its
wake. Fix the earliest failure and re-run before investigating any of the others; the count often
drops by more than one. (This is why the guideline above matters even though it reads as
belt-and-braces: teardown you only reach on the happy path is teardown you lose exactly when a test
is failing.)

**`JestUtils.afterThis` queues cleanup that survives a failed assertion.** `@quenty/jestutils` takes
any maid task — a function, an `Instance`, a connection, a thread, anything with `Destroy` — next to
the code that creates it, and unwinds the queue in reverse once the test finishes, pass or fail:

```luau
local JestUtils = require("JestUtils")

it("does a thing", function()
	local controller = setup()

	local thing = controller.maid:Add(SomeClass.new())
	expect(thing:DoSomething()).toEqual(true)

	controller:Destroy()
end)
```

The queue unwinds from a Jest `afterEach`, so a throwing `expect` no longer strands what the test
built. Every queued task runs even when an earlier one throws, and the failures are reported together
against the test that queued them.

`afterThis` returns a function that unqueues the task again, and that function is itself a maid task.
An object that already cleans up on its own can hand it back to its own maid, so whichever happens
first wins and nothing is destroyed twice:

```luau
local maid = Maid.new()
maid:GiveTask(JestUtils.afterThis(maid))
```

## Testing observables

Collect what an observable emits with `RxTestUtils.collectList(maid, observable)` from `@quenty/rx`,
then assert on the list. Attribute and instance changes emit synchronously, so assert right after
the change:

```luau
local versions = RxTestUtils.collectList(controller.maid, attributeValue:Observe())

attributeValue.Value = "2.0.0"

expect(versions).toEqual({ "1.0.0", "2.0.0" })
```

`RxTestUtils.collectSet` checks what arrived when order doesn't matter. `ObservableSpy` adds
completion, failure and `nil` emissions: `GetCount()`, `IsComplete()`, `PromiseOnError()`.

## Consume every rejection (or Jest passes but the run still fails)

Jest only tracks assertions that run inside an `it`. Any **uncaught Luau error** raised outside that —
printed as a `Stack Begin` / `Stack End` block — fails the whole run, so you can see
`Tests: N passed` from Jest and `Tests failed!` from the CLI in the same output. It is a real leak to
fix, not a false positive.

The most common cause is an **unconsumed promise rejection**. A rejected `Promise` warns
`[Promise] - Uncaught exception in promise: ...` at the end of the frame unless something consumes the
rejection. Attaching a rejection handler (`Catch`, or `Then` with a reject callback) consumes it — and so
does reading the settled outcome: `GetResults`, `Yield`, and `Wait` all mark the rejection consumed, since
the caller has inspected it. What still leaks is the **fire-and-forget** promise nobody ever reads:

```luau
-- Leaks: nothing ever consumes the rejection
store:Save()

-- Fixed: a best-effort call consumes its own failure
store:Save():Catch(function() end)
```

When you need to wait for a promise, `PromiseTestUtils.awaitFulfilled` / `awaitRejected` / `awaitOutcome` /
`awaitSettled` attach handlers synchronously — prefer them over hand-rolled awaits, and over a spec-local
`await` helper that re-implements one of them.

A rejection is only reported if it carries information. Rejecting with no values at all (what `Destroy()`
and cancellation produce), with values that are all nil (`Promise.rejected(nil)`), or with a single empty
table (aggregators rejecting with an empty results table) is silent, because there is nothing a warning
could relay. So an unconsumed cancellation is not noise you need to `Catch` away — only a *valued*
rejection warns.

One case is untestable rather than fixable: an error raised inside a `BindableFunction`/`BindableEvent`
handler is **always printed by the engine** (as a `Stack Begin` block), even when the invoker wraps the
call in `pcall` and correctly converts it to a rejection. So a round-trip spec asserting "a bound
callback that errors rejects the caller's promise" cannot pass in a cloud run — assert the two halves
separately instead: the callback-side error with `expect(...).toThrow()` in the test's own thread, and
the `pcall`→reject conversion at the utility layer (e.g. `RemoteFunctionUtils`). See the note at the
end of `Remoting.spec.lua`'s fidelity describe for a worked example.

## Migration from TestEZ to Jest

Legacy tests use the TestEZ pattern (`return function()` wrapper, `.to.equal()` matchers). New tests should use the explicit Jest pattern. Key differences:

| TestEZ (old) | Jest (new) |
|---|---|
| `--!nonstrict` | `--!strict` |
| No `Jest` require | `local Jest = require("Jest")` |
| Implicit `describe`/`it`/`expect` globals | Extract from `Jest.Globals` |
| `return function() ... end` wrapper | Top-level `describe()` (no wrapper) |
| `expect(x).to.equal(y)` | `expect(x).toEqual(y)` |
| `expect(x).to.be.ok()` | `expect(x).toBeTruthy()` |
| `expect(x).to.be.near(y, 1e-3)` | `expect(x).toBeCloseTo(y, 3)` |
| `expect(fn).to.throw()` | `expect(fn).toThrow()` |
| `expect(x).never.to.equal(y)` | `expect(x).never.toEqual(y)` |

Note: `toBeCloseTo(value, numDigits)` takes the number of decimal digits of precision (e.g. `3` means `1e-3` tolerance), not an absolute epsilon.
