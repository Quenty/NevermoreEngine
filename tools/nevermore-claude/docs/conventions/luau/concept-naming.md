---
title: Naming Concepts
sidebar_position: 2
---
<!-- Copied from docs/conventions/luau/concept-naming.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Naming concepts

The [naming conventions](index.md#naming-conventions) cover the mechanics: suffixes, casing and
method prefixes. This page is about the harder part, choosing names that tell a reader which idea a
piece of code belongs to.

## Name modules by concept

Name modules so related ones read as a group. In `ik`, the rig is `IKRigBase`, `IKRig`,
`IKRigClient`, `IKRigInterface`, `IKRigUtils` and `IKRigAimerLocalPlayer`. The resource system is
`IKResource` and `IKResourceUtils`. The arm is `ArmIKBase` and `ArmIKUtils`.

The exact word order matters less than the result. When you see one of these names, in a file list
or in the middle of some code, you can tell which concept it belongs to. That pays off in a few
ways:

- **You see what belongs together.** File lists, requires and search results cluster by concept
  without you opening anything.
- **A concept can be removed cleanly.** Because the resource system is all `IKResource*`, you can
  find every piece of it and everything that uses it. Replacing it, with Rx for example, touches
  those files and leaves the rest of `ik` alone.
- **A new idea gets its own name.** When a feature introduces a new concept, a name of its own
  (`AccessFact*`, `AccessPolicy*`) keeps it from blurring into an existing one.

This takes judgement rather than a rule applied letter by letter. When naming something new, ask
whether a reader will know which concept it belongs to.

## Import modules under their own name

A module returns the thing its file is named for, and every require binds it to a local of the
same name:

```lua
local IKRigUtils = require("IKRigUtils") -- correct
local RigUtils = require("IKRigUtils") -- wrong: hides which concept this comes from
```

With the full name everywhere, any line that uses `IKRigUtils` tells you the concept and where it
comes from, and a search for the name finds every use. Across Nevermore's 5,800+ requires, the only
aliases are in one vendored library.

## Name collections for what they hold

A collection's name says what it holds, what it's for, and its shape. End it in `Set`, `List` or
`Map`, or use `By<Key>` for a map, like `_layersByFactName`.

Compare `_creatorRoleIds` with `_allowedCreatorRoleIdSet`. The first doesn't say whether it's a list
or a set, or what the ids are for. The second answers all three, so the code that uses it reads
correctly:

```lua
if self._allowedCreatorRoleIdSet[roleId] then
```

## Put units in names

A number's name carries its unit when it has one: `DEFAULT_TIMEOUT_SECONDS`, `fadeTimeSeconds`,
`maxDistanceStuds`. A bare `timeout` leaves the reader to guess between seconds and milliseconds.

## Name services as services

A new ServiceBag service is named `<Thing>Service` / `<Thing>ServiceClient` by default. Use another
suffix only when you're adding to a pattern that already exists, such as a `*Provider` registry like
`BinderProvider` or `TemplateProvider`, or the provider classes a package already defines. Don't
invent a new kind of Provider or Manager for a one-off.
