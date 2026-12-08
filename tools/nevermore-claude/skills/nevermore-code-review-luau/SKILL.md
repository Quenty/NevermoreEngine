---
name: nevermore-code-review-luau
description: "Checklist to run alongside a regular code review of Luau in any Nevermore-style codebase (packages, games or plugins). Use together with the general review whenever you review a pull request, branch or diff that touches Luau, including specs."
---

# Nevermore review checklist

This adds to a regular code review. Run the general review as usual, then go through this list for
the parts of the diff it applies to.

- Judge new and changed code against the conventions, not against whatever an older file nearby
  does.
- Give each finding its file and line, the convention it breaks, and the fix, for example
  "`GetPlayers` returns an Observable, so it should be `ObservePlayers`". Fold findings into the main
  review's report.
- Skip formatting, require order and anything else stylua or selene enforce.
- Don't ask for renames of existing public API as a style fix. A rename breaks every consumer, so it
  belongs in its own change.

The explanations behind each item live in the `nevermore-code-style-luau`,
`nevermore-unit-test-luau` and `nevermore-strict-typing-luau` skills. Load them when a finding needs
one.

## Tests

- [ ] A bug fix comes with a unit test that fails without the fix and passes with it, even for a
  one-line fix.
- [ ] New behavior has specs.
- [ ] Specs don't wait on frames or poll.
- [ ] Everything a test builds is owned by a maid, through the `setup()` controller.
- [ ] `setup()` is the only local function, its result is named `controller`, and there are no
  module-level variables in the spec.
- [ ] Rejections are consumed, and awaits use `PromiseTestUtils` rather than hand-rolled helpers.
- [ ] Production code isn't changed only to make a test pass.
- [ ] Setup duplicated across specs has moved to a `<Package>TestUtils`.
- [ ] Specs have no narrating comments.

## Structure and naming

- [ ] Names follow the conventions: module suffixes, method prefixes, member casing, collections
  named for their shape, and units on numbers.
- [ ] A new module's name shows which concept it belongs to, and requires aren't aliased.
- [ ] A new service is named `*Service`, unless it joins an existing pattern like `*Provider`.
- [ ] Files are in the right realm folder and subfolder.
- [ ] New files follow the standard order, with public methods before private ones. An existing file
  in the old interleaved order isn't a finding.
- [ ] Helpers are private members of their module (`Class._doThing(_self: Class)`,
  `MyUtils._doThing()`), not top-level `local function`s, unless there's a reason.

## Reuse and state

- [ ] Nothing creates a third standard: hand-written code that the codebase already does somewhere
  uses the existing function, or its names and shape.
- [ ] No local helper duplicates a library, and no workaround stands in for a fix the library
  needs.
- [ ] Events aren't wired by hand where an `Rx*Utils` observable would do.
- [ ] Rx conversions are finished: no subscription reads `.Value`, calls `binder:Get(...)` or polls
  a property that could be observed, and no `.Value =` sits inside a `Subscribe` where `Mount`
  would do.
- [ ] Promises and other tasks the code starts are given to a maid.
- [ ] No mutable module-level state, including in specs.
- [ ] `pcall` only wraps engine API calls.

## Typing

- [ ] New files are `--!strict`, and `:: any` only appears at the allowed boundaries.

## Docs and comments

- [ ] New public API has a short docstring, and private code isn't over-documented.
- [ ] No justification, referential, history or rule comments, and no multi-line `--` comment runs
  inside code unless each line guards against a real trap.

## Change hygiene

- [ ] No public API is renamed or removed as a side effect.
- [ ] Commits are conventional, and the PR description is 1-3 plain sentences.
