---
title: Luau Conventions
sidebar_position: 1
---
<!-- Copied from docs/conventions/luau/index.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Luau Conventions

This guide covers how to write Luau code in this project. All code uses `--!strict` mode, and every file follows consistent patterns for class structure, typing, and naming. These conventions are shared with the Raven companion repo. Formatting is left to stylua (`npm run format`), so this guide covers what a formatter can't fix: structure and [naming](#naming-conventions).

More on specific areas:

- **[Folder and File Layout](folder-and-file-layout.md)**: organizing modules into realm folders and subfolders as a package or game grows, including binders.
- **[Naming Concepts](concept-naming.md)**: naming modules by concept, importing under the module's own name, and naming collections, units and services.
- **[Avoiding Concept Proliferation](avoiding-concept-proliferation.md)**: reusing libraries and standard patterns instead of creating a new way to do the same thing.
- **[Docs and Comments](docs-and-comments.md)**: what to document, and which comments to leave out.

## Why strict typing?

Luau's type inference doesn't handle metatables well. When you write `setmetatable({}, MyClass)`, Luau can't automatically infer the fields you'll assign to `self` in the constructor. Without explicit type annotations, the type checker either flags legitimate code or loses track of types entirely.

The project uses an explicit typing pattern that tells the type checker exactly what fields exist on each class. This is more verbose than untyped Lua, but it catches real bugs — misspelled field names, wrong argument types, missing nil checks — at edit time instead of at runtime in a live game.

## File structure

Each file holds one module, and the file name is the module name. That's the name other packages
pass to `require`. Inside the file, sections always come in the same order, so you can find any
part of an unfamiliar module without reading all of it:

1. `--!strict`
2. The moonwave docstring with `@class`
3. The loader line, `local require = require(script.Parent.loader).load(script)`
4. Roblox services (`game:GetService(...)`)
5. Requires, sorted by stylua
6. Module constants (`UPPER_SNAKE_CASE`)
7. The class table, with `ClassName` (or `ServiceName`) and `__index`
8. Export types
9. The constructor (`new`)
10. Public methods
11. Private methods (`_camelCase`), including helpers. Top-level `local function`s are generally avoided
12. A single `return`, at the end

Public methods come before private ones. Someone opening the file wants to know what it offers
before how it works, and the private section can then be read as the implementation of what's
above it.

Helpers belong to the module they serve, rather than floating at the top of the file as a
`local function`. That keeps them in the private section, named and found like everything else, and
it applies to every kind of module:

- **In a class**, a helper is a private method. One that doesn't use `self` still takes it, as
  `_self`, so it stays with the class and reads like its other methods:

  ```lua
  function MyClass._computeOffset(_self: MyClass, size: Vector3): Vector3
  ```

- **In a utils module**, a helper is a private function on the module table:

  ```lua
  function CameraUtils._getSubRectAngles(...)
  ```

- **In a spec**, `setup()` is the one local function, and other helpers are fields on the controller
  it returns. See [Writing tests](../../testing/writing-tests/index.md).

The same goes for constants modules and anything else.

This is about *top-level* helpers. A `local function` nested inside a function body, scoped to the
one place that uses it, is often the clearest way to write that code, and is fine. And like any
convention, this one can be broken, as long as there's a good reason a reader can see. A top-level
`local function` should be a deliberate choice, not the default.

When a class collects a lot of stateless helpers, move them into a `<Class>Utils` module instead.
Where that line falls is a judgement call.

Many older files mix public and private methods together. Use this order in new files and when
you rewrite a file. Don't reorder an existing file as a drive-by change, because it buries the real
change in the diff.

## Class structure

Every class follows this structure:

### 1. File header and requires

```lua
--!strict
--[=[
    @class MyClass
]=]

local require = require(script.Parent.loader).load(script)

-- Requires are auto-sorted by stylua
local BaseObject = require("BaseObject")
local ServiceBag = require("ServiceBag")
```

The `require(script.Parent.loader).load(script)` line enables the custom module resolution system. Every file needs it. Roblox services (`game:GetService(...)`) go between it and the requires.

### 2. Class table setup

```lua
local MyClass = setmetatable({}, BaseObject)
MyClass.ClassName = "MyClass"
MyClass.__index = MyClass
```

`ClassName` is a static field used for debugging and identification. Always matches the class name.

### 3. Export type declaration

Place this after the class table setup, before the constructor. It tells the type checker what fields exist on instances of this class:

```lua
export type MyClass =
    typeof(setmetatable(
        {} :: {
            _obj: Instance,
            _serviceBag: ServiceBag.ServiceBag,
            _enabled: ValueObject.ValueObject<boolean>,
            -- list ALL instance fields with their types
        },
        {} :: typeof({ __index = MyClass })
    ))
    & BaseObject.BaseObject  -- intersection with parent type
```

The `& ParentClass.ParentClass` intersection gives you access to inherited fields like `_maid` and `_obj`.

### 4. Constructor

```lua
function MyClass.new(obj: Instance, serviceBag: ServiceBag.ServiceBag): MyClass
    local self: MyClass = setmetatable(BaseObject.new(obj) :: any, MyClass)

    self._serviceBag = assert(serviceBag, "No serviceBag")
    -- Initialize fields...

    return self
end
```

The `:: any` cast on `setmetatable` is necessary because Luau can't verify the metatable transformation preserves the type. This is one of the few places `:: any` is acceptable.

### 5. Methods — use dot syntax

Strict mode requires explicit `self` typing. Use dot syntax (not colon syntax) for method definitions:

```lua
-- Correct: dot syntax with explicit self type
function MyClass.GetEnabled(self: MyClass): boolean
    return self._enabled.Value
end

-- Wrong: colon syntax loses self type in strict mode
function MyClass:GetEnabled(): boolean
    return self._enabled.Value  -- type error: _enabled not known
end
```

Callers still use colon syntax (`myObj:GetEnabled()`). Only the definition changes.

### 6. Binder return

When a class is bound to Roblox instances via a tag:

```lua
return Binder.new("MyTag", MyClass :: any) :: Binder.Binder<MyClass>
```

The `:: any` on the class and the `:: Binder.Binder<MyClass>` on the return give the binder system proper generic typing.

## Common type imports

These are the types you'll use most often:

| Type | Package | Description |
|------|---------|-------------|
| `ServiceBag.ServiceBag` | ServiceBag | Dependency injection container |
| `Observable.Observable<T>` | Rx | Reactive observable stream |
| `Brio.Brio<T>` | Brio | Value with lifecycle (value + cleanup) |
| `Maid.Maid` | Maid | Resource cleanup tracker |
| `ValueObject.ValueObject<T>` | ValueObject | Reactive value container |
| `Signal.Signal<T>` | Signal | Event signal |
| `BaseObject.BaseObject` | BaseObject | Base class type |
| `Binder.Binder<T>` | Binder | Tag-based instance binder |
| `AttributeValue.AttributeValue<T>` | AttributeValue | Attribute-backed reactive value |

## Naming conventions

Names in Nevermore tell you two things before you open a file: what kind of module something is,
and what a method gives back. Code depends on hundreds of packages by `require("Name")` alone, so
these conventions are what keep that readable.

### Modules

The file name is the module name, and there is one module per file. The suffix says what kind of
module it is:

| Kind | Name | Example |
|------|------|---------|
| Class | The noun it models | `ValueObject`, `PlayerHumanoidBinder` |
| Stateless helpers | `<Thing>Utils` | `MaidTaskUtils` |
| Observable helpers | `Rx<Thing>Utils` | `RxInstanceUtils` |
| ServiceBag service | `<Thing>Service`, `<Thing>ServiceClient` | `AccessService` |
| Client half of a shared concept | `<Thing>Client` | `AccessPlayerClient` |
| Constants | `<Thing>Constants`, returning `Table.readonly({ ... })` | `BodyColorsDataConstants` |
| Tie interface | `<Thing>Interface` | `AccessDataServiceInterface` |
| Types only | `<Package>Types` | |
| Binder registration | `<Package>BindersServer`, `<Package>BindersClient` | `RagdollBindersServer` |

Prefer `Utils` over `Util`, `Helpers` or `Manager`. Server-side modules usually take no suffix,
and the client counterpart is the one called `Client`. Files live in the realm folder they run in:
`Shared/`, `Client/` or `Server/`.

### Members

- **Methods and public fields**: PascalCase (`GetEnabled`, `self.Changed`)
- **`*Utils` functions**: camelCase (`MaidTaskUtils.doTask`, `RxBrioUtils.switchToBrio`)
- **Private fields and methods**: `_camelCase` (`self._maid`, `self:_update()`)
- **Locals**: camelCase. **Module-level constants**: `UPPER_SNAKE_CASE`
- **Full words, not single letters**: `player`, `index`, `value`, not `p`, `i`, `v`. Single
  letters are fine in math, where they are the conventional names (`x`, `y`, `t`, `a`, `b`)
- **ClassName / ServiceName**: always matches the module name exactly

### Method prefixes

The prefix tells the caller what they get back, so pick the one that matches the return value:

| Name | Returns |
|------|---------|
| `Get*` | The current value, synchronously |
| `Set*` | Nothing; it sets a value |
| `Is*` / `Has*` | A boolean |
| `Observe*` | An `Observable` of the value over time |
| `*Brio` suffix | Brios, or an `Observable` of them (`ObserveItemsBrio`) |
| `Promise*` | A `Promise` (`PromiseBundleDetails`) |
| `*Async` suffix | Yields the calling thread rather than returning a Promise |

A value that can be read and also changes usually has both a `Get*` and an `Observe*`. Utils use
the same words in camelCase (`observeChildrenBrio`).

## Coding conventions

- **Require pattern**: `local require = require(script.Parent.loader).load(script)` at the top of every file
- **Requires sorted**: stylua sorts requires alphabetically (`[sort_requires] enabled = true`)
- **Assert serviceBag**: `self._serviceBag = assert(serviceBag, "No serviceBag")` in constructors
- **Validate arguments at public entry points**: `assert(type(name) == "string", "Bad name")`
- **Give cleanup to a maid when you create it**: `self._thing = self._maid:Add(Thing.new())`. Promises too: `self._maid:GivePromise(promise)`. A promise nobody owns keeps running, and its callbacks still fire, after the object or player it was for is gone
- **`pcall` only around engine calls**: wrap an engine API call that can fail, such as a DataStore or `HttpService` request, and nothing else. Don't wrap your own Luau code in `pcall` to catch or hide its errors
- **Moonwave docstrings**: `--[=[ @class ClassName ]=]` at the top of each file
- **Self-documenting code**: For private members, prefer self documenting code over lots of of comments. If you must document private things, use `--[[ ]]`, not `--[=[ ]=]`, as moonwave only parses `--[=[ ]=]` blocks. See [Docs and Comments](docs-and-comments.md).
- **Conventional commits**: `feat(scope):`, `fix(scope):`, `chore(scope):`, etc.
- **Commit messages describe impact, not reasoning**: Keep them short. e.g. `fix(localizedtextutils): make translationArgs optional`
- **Squash before pushing**: Rebase and squash into a single cohesive commit before pushing

## When to use `:: any` casts

`:: any` is a last resort. Acceptable uses:
- `setmetatable(ParentClass.new(obj) :: any, MyClass)` — metatable transformation in constructors
- `Binder.new("Tag", MyClass :: any)` — binder registration
- Rx `Pipe` chains where intermediate types can't be inferred
- `Signal.new() :: any` — when the signal type would be too complex to annotate inline
- `local t: any = require("t")` — `t`'s combinators are inferred from its own untyped source, so `t.optional(t.callback)` inside a `t.interface({...})` fails strict inference no matter how the call sites are annotated. One cast at the require keeps the rest of the file honest; casting the individual combinators takes more casts for the same result.

When forced to write `any`, give it a trailing comment with the real type and nothing else:

```lua
_contentStack: any, -- ContentStack.ContentStack
_unpurchasedAssetIdList: any, -- ObservableList.ObservableList<MarketplaceLineItem>
```

Don't explain the `any`, a cast or a structural subset in a comment.

**Prefer fixing upstream types** over casting. If a type is wrong, fix it in the source package.

## "Code is too complex to typecheck"

The old solver has a per-module complexity budget, and a class that both inherits from a base class
and names another class's type can exceed it. The error is reported at `(1,1)` with no useful
location, and it **masks every other error in the file** — clearing it usually reveals real ones
underneath, so never treat it as the only problem.

It is cumulative, not caused by one construct, so hunt for the cheapest thing to give up rather than
the "wrong" one. The cost is concentrated in `typeof(setmetatable(...))` class types: a single
mention of one imported from another module can be enough to tip a file over.

Two remedies, both in use:

- **Inherit at runtime only.** Instead of `local MyClass = setmetatable({}, BaseClass)`, write
  `setmetatable(MyClass :: any, BaseClass)` and supply the inherited surface structurally as a
  `BaseClassLike` record you intersect instead. See `HasSaveSlotsDataStore` and `PlayerSettings`.
- **Name a minimal structural type** for a collaborator rather than its real one — a `FooLike`
  record listing only the members you call. See `PlayerSettings`' `SettingsDataServiceLike`.

Where even one mention is too many, typing the field `any` at that single boundary is acceptable —
comment it with the reason, and keep the surrounding methods' own return types precise, since those
are what callers read. `HasSaveSlots.GetSlotsDataStore` is the worked example.

Measure, don't guess: change one annotation, re-run `npm run lint:luau`, repeat. And run it through
`npm run` — invoking `luau-lsp analyze` by hand without the script's flags produces hundreds of
bogus "Unknown require: loader" / "Unknown type" errors that look like real breakage.
