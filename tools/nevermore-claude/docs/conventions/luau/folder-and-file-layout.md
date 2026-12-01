---
title: Folder and File Layout
sidebar_position: 1
---
<!-- Copied from docs/conventions/luau/folder-and-file-layout.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Folder and file layout

This page covers how modules are organized inside the `Shared/`, `Client/` and `Server/` folders as
a codebase grows, whether that's a Nevermore package or a game's module tree.

The loader resolves `require("Name")` by module name alone, so folders never change a require. They
exist only to make a package easy to find your way around, which also means files can move freely
whenever a better grouping appears.

## Package layout

New packages are generated with `nevermore init package <name>`, which creates the standard
skeleton. Run with no arguments inside an existing package, it adds any standard files that are
missing.

Modules go under `src/` in the realm they run in. As a package grows, they're grouped into
subfolders. Here's `ik`, trimmed:

```
src/ik/src/
├── Client/
│   ├── IKServiceClient.lua          # client half of the service, at the realm root
│   └── Rig/
│       └── IKRigClient.lua          # client half of the Rig binder
├── Server/
│   ├── IKService.lua                # services sit at the realm root
│   └── Rig/
│       └── IKRig.lua                # server half, in a folder with the same name
├── Shared/
│   ├── IKDataService.lua            # shared entry point
│   ├── IKUtils.lua                  # package-wide utils
│   ├── IKUtils.spec.lua             # spec beside the module it tests
│   ├── Arm/
│   │   ├── ArmIKBase.lua
│   │   └── ArmIKBase.story.lua      # story beside what it shows
│   ├── Grip/                        # concept folder: a base and its variants
│   │   ├── IKGripBase.lua
│   │   ├── IKGripUtils.lua
│   │   ├── IKLeftGrip.lua
│   │   └── IKRightGrip.lua
│   ├── Interfaces/                  # role folder: one kind of module
│   │   └── IKRigInterface.lua
│   └── Rig/
│       ├── IKRigBase.lua            # shared base of the Rig binder
│       └── IKRigUtils.lua
└── jest.config.lua                  # present because the package has specs
```

The rest of this page explains each of these conventions.

## Package names

New packages are kebab-case, and the folder and npm name match: `src/rogue-properties/` is
`@quenty/rogue-properties`. Older packages are written as one lowercase word (`servicebag`,
`valueobject`). Leave those as they are, because renaming a published package breaks every
consumer.

## When to add subfolders

The goal is that someone can look at a package's folder tree and understand how it works before
opening a file. `ik` does this well: `Arm/`, `Grip/`, `Rig/`, `Torso/` and `Resources/` are the
parts of the IK system, so the tree reads like an outline of it.

A folder earns its place when it makes that outline clearer, because a concept has enough pieces
that grouping them says something. A folder that only hides a file or two makes the outline harder
to read. Small packages like `maid` and `valueobject` have no subfolders at all, and that's right
for them.

## What stays at the realm root

The modules a reader opens first stay at the top of the realm folder:

- The package's services: `AccessService`, `AccessServiceClient`, `GameConfigDataService`
- Binder registration: `RagdollBindersServer`, `RagdollBindersClient`
- The package's central class or type, and its constants: `PlayerMock`, `RoguePropertyConstants`

Everything else goes into a folder.

## Two kinds of folders

**Concept folders** are named for a noun in the package's domain, usually singular: `Rig/`,
`Player/`, `Setting/`, `Grip/`, `Cache/`, `Definition/`, `Replication/`. A concept folder holds the
class and everything built around it: its base, utils, constants and Rx utils.

```
ik/src/Shared/Grip/
  IKGripBase.lua
  IKGripUtils.lua
  IKLeftGrip.lua
  IKRightGrip.lua
```

**Role folders** hold one kind of module, and their names are plural or a fixed term:

| Folder | Holds |
| --- | --- |
| `Cmdr/` (or `Commands/`) | The package's Cmdr commands: `*CmdrService`, `*CmdrServiceClient`, and shared `*CmdrUtils` |
| `Interfaces/` | `TieDefinition` interfaces (`*Interface`) |
| `Binders/` | Binder classes, until each one is big enough for its own folder (see "Binders" below) |
| `Implementations/` | Concrete implementations of a base or interface defined one level up |
| `Mocks/` | Test doubles that ship with the package (`DataStoreMock`) |

Concept folders are the usual choice. A role folder fits when the modules share a *kind* more than
a concept, like a package's Cmdr commands or its set of interfaces.

## Mirror folders across realms

A concept split across realms uses the **same folder name in each realm**. The shared base sits in
`Shared/`, and the server and client halves sit in the matching folders:

```
ik/src/
  Shared/Rig/IKRigBase.lua
  Shared/Rig/IKRigUtils.lua
  Server/Rig/IKRig.lua
  Client/Rig/IKRigClient.lua
  Client/Rig/IKRigAimerLocalPlayer.lua
```

The same goes for role folders: `Server/Cmdr/DataStoreCmdrService.lua`,
`Client/Cmdr/DataStoreCmdrServiceClient.lua`, `Shared/Cmdr/DataStoreCmdrUtils.lua`. Someone who
finds one half can find the others by switching realms.

## Binders

A binder `X` is named the same way in each realm:

| File | Realm | What it is |
| --- | --- | --- |
| `XBase` | `Shared/` | Shared base class for the server and client halves |
| `X` | `Server/` | The server binder class |
| `XClient` | `Client/` | The client binder class |
| `XInterface` | `Shared/` | Its `TieDefinition`, when other code calls it through a tie |
| `XData` | `Shared/` | Its `AdorneeData` attribute schema, when it's configured by attributes |
| `XConstants`, `XUtils` | `Shared/` | As needed |

Only `X` is required. The others appear as the binder needs them.

**Binders start in a `Binders/` folder.** While each binder is one or two files per realm, they
share a `Binders/` folder in each realm. Here's `cooldown`:

```
src/cooldown/src/
├── Client/
│   ├── CooldownServiceClient.lua
│   └── Binders/
│       └── CooldownClient.lua
├── Server/
│   ├── CooldownService.lua
│   └── Binders/
│       └── Cooldown.lua
└── Shared/
    ├── CooldownConstants.lua
    └── Binders/
        ├── CooldownBase.lua
        └── CooldownShared.lua
```

**A binder that gets complicated moves into its own folder.** Once it has its own interface, data,
constants or helpers, it's a concept: give it a folder named after it, mirrored across realms. The
`Binders/` folder goes away when nothing is left in it. Here's `motor6d` (trimmed), where
`Motor6DStack` and `Motor6DStackHumanoid` are each split out:

```
src/motor6d/src/
├── Client/
│   ├── Motor6DServiceClient.lua
│   ├── Humanoid/
│   │   └── Motor6DStackHumanoidClient.lua
│   └── Stack/
│       └── Motor6DStackClient.lua
├── Server/
│   ├── Motor6DService.lua
│   ├── Humanoid/
│   │   └── Motor6DStackHumanoid.lua
│   └── Stack/
│       └── Motor6DStack.lua
└── Shared/
    ├── Humanoid/
    │   ├── Motor6DStackHumanoidBase.lua
    │   └── Motor6DStackHumanoidInterface.lua
    └── Stack/
        ├── Motor6DStackBase.lua
        └── Motor6DStackInterface.lua
```

An `XData` or `XConstants` file goes in the same `Shared/` folder, beside `XBase` and
`XInterface`.

Binder registration (`<Package>BindersServer`, `<Package>BindersClient`) stays at the realm root
either way.

## Nesting

A second level of folders appears only when a concept has sub-kinds that are each a group of
modules:

```
tie/src/Shared/Members/
  TieMemberDefinition.lua
  TieMemberInterface.lua
  Methods/      TieMethodDefinition, TieMethodImplementation, ...
  Properties/   TiePropertyDefinition, TiePropertyImplementation, ...
  Signals/      TieSignalDefinition, TieSignalImplementation, ...
```

The parent folder keeps what is common to all the sub-kinds (`TieMemberDefinition` is the base of
each `Tie*Definition`). `access/Shared/Implementations/Facts/` and
`rogue-properties/Shared/Modifiers/Implementations/` follow the same shape. Two levels is the limit
in practice. A package that seems to need a third is usually two packages.

## Files inside folders

- **Module names stay fully prefixed** even inside a folder: `Shared/Grip/IKGripUtils.lua`, not
  `Shared/Grip/Utils.lua`. Names must be unique across the dependency tree, and the folder isn't
  part of the name.
- **Specs, stories and `*TestUtils` sit beside the module they cover**, in the same subfolder.
- **PascalCase** for classes and tables of functions. **camelCase** for a module that returns a
  single function, named after it (`promiseChild.lua`, `debounce.lua`).
- Folder names are PascalCase.

## Reorganizing

The test for a reorganization is the same as for the original layout: after the change, does the
tree still explain how the package works? A concept scattered across the realm root, or a folder
whose name doesn't say what's inside, are the usual signs it doesn't.

When one realm's half of a concept sits in a differently named folder from the other halves,
renaming it to match lets readers find the halves by switching realms.

Moves are easiest to review as pure moves, with no renames or edits mixed in, so the diff shows
exactly what moved.
