---
title: Docs and Comments
sidebar_position: 4
---
<!-- Copied from docs/conventions/luau/docs-and-comments.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Docs and comments

Nevermore code carries very few comments. Most functions have none, and a file of a few hundred
lines might have a handful. That's deliberate: a reader trusts code, because code is what runs, but
a comment is only as true as the last time someone remembered to update it. So the code is written
to explain itself, through names, structure, types and tests, and comments are kept for the few
things code can't say.

## What lives where

Each kind of knowledge has a place where it stays true:

| Knowledge | Where it lives |
| --- | --- |
| What the code does | The code: names and structure |
| How it must behave, and what must never happen | Unit tests, `assert`s and types, which fail when the rule is broken |
| How the code got here, and why it was built this way | Git history and the PR description |
| Design intent for a whole package | The package's `docs/` folder, for the rare package that needs one |
| What a public API is for | A moonwave docstring |
| A trap the code can't make obvious | A one-line comment |

That's why history, rules and policies don't go in comments. A comment saying "always call this
before `Init`" or "keep in sync with Foo" can't stop anyone. An `assert`, a type, or a test that
fails can, so that's where the rule goes. A comment saying "previously this used X" or "added after
the crash in Y" is history, and git already holds it, attached to the change that made it true.

## Public API

Public classes, methods and types get a moonwave `--[=[ ]=]` docstring, which becomes the API
reference on the docs site. A good one is short: what the thing is for, and anything the name and
types don't already tell the caller. Restating the signature in prose adds length without
information.

Docstrings render through the same Docusaurus as the docs pages, so callouts work in them too, and
they help in the same way: a reader skimming an API page notices the box. They suit information the
caller needs at a particular moment rather than in the summary, such as something to avoid, a
behavior that surprises, or a better alternative:

```lua
--[=[
	Cleans up all tasks and removes them as entries from the Maid.

	:::tip Safe to call recursively
	DoCleaning() may be recursively invoked. This allows you to ensure that tasks or other tasks
	are cleaned up. Each task will be executed once.
	:::
]=]
```

As on docs pages, the heading after the type (`:::tip Heading`) says what the box is about before
anyone reads it. `:::tip` suits a shortcut or a better path, `:::note` context beside the topic,
`:::caution` something surprising but intentional, and `:::warning` something that breaks if it's
ignored. [Writing docs](../writing-docs.md#callouts)
covers them in more detail. One per docstring is
usually plenty; a docstring that's mostly callouts is better as a plain description.

Moonwave publishes every `--[=[` block, so private code uses `--` or `--[[ ]]` when it needs a
comment at all. (On a local function, a `--[=[` block also fails `lint:moonwave`.)

## The comments that do belong

The test for an explanatory comment is whether deleting it would plausibly lead the next person to
break something. Engine quirks, workarounds, and orderings that look wrong but aren't pass that
test. Most other comments don't, and the reader is better off without them.

Often the comment can become code instead:

| Instead of a comment like | Code can say it |
| --- | --- |
| `-- Highest priority first` | A name: `contributionsByPriorityDescending` |
| `-- must not be nil here` | An `assert` |
| `-- only ever true or nil` | A type |

A comment that does belong usually fits on one line. Needing several lines of `--` is a sign the
comment has drifted into justifying a design rather than warning about a trap. Comments like
"Without this, …", "Rather than X, because …" or "This catches the case where …" defend a decision
the code has already made. The code exists because it exists. When these are trimmed down to the
trap they guard against, there often turns out to be none, and the whole comment can go.

Comments that point elsewhere, like `-- see _resolveCameraState` or `-- same as above`, ask the
reader to go and find the meaning. A name that says how the pieces connect does that job in place.

## Labels and markers

Some comments aren't explanations at all. Tool directives like `--!strict` and
`-- selene: allow(...)` are part of how the code is checked. Short labels that group lines, such as
`-- External` and `-- Internal` above the `GetService` calls in a service's `Init`, are structure.
When a label like that is already a convention in the surrounding code, following it keeps the code
consistent. It stays a label, a word or two, rather than a sentence.

Types are another case. When the type checker can't cope with the real type and a value has to be
`any`, a trailing comment records what it actually holds, so the next reader knows and the `any`
can be tightened later:

```lua
_contentStack: any, -- ContentStack.ContentStack
```

See [when to use `:: any` casts](index.md#when-to-use--any-casts) for when that's acceptable.

A `-- TODO:` marks work genuinely left for later. It's worth a moment's thought first: often the
work can simply be done now, or it belongs in the PR description, where someone will actually see
it.

Commented-out code is neither a label nor a marker. Git keeps the old version, so it can be deleted.

## Package design docs

A package's own `docs/` folder holds design intent that can't live in code, and most packages have
none. `src/clienttranslator/docs/` is the reference example of one done well.
