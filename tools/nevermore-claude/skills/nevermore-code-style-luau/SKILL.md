---
name: nevermore-code-style-luau
description: "Code style for any Nevermore-style Luau codebase (packages, games or plugins): file structure, folder layout, naming, reuse over reinvention, Rx, and docs and comments. Use whenever you write or edit .lua/.luau code, write a docstring or comment, or are asked to check style or naming."
---

# Nevermore code style

Most of Nevermore's style is **structure and naming**. Formatting isn't your job: stylua
(`npm run format`) owns whitespace, quotes, call parentheses and require order, and selene owns
lint. Typing has its own skill, `nevermore-strict-typing-luau`, reviewing has
`nevermore-code-review-luau`, and docs pages and READMEs have `nevermore-public-docs`.

These conventions apply to Nevermore's packages and to games and plugins built on it. Where the
guides say "package", read it as a game's module tree too.

## Read the guides

The conventions are written up as guides, which ship with this plugin. Before writing code, read
[Luau conventions](../../docs/conventions/luau/index.md): file and class structure, naming, method
prefixes and the coding conventions every file follows. Then read the guide for what you're doing:

| Guide | Read it when |
| --- | --- |
| [Folder and file layout](../../docs/conventions/luau/folder-and-file-layout.md) | Adding files or folders, or organizing binders |
| [Naming concepts](../../docs/conventions/luau/concept-naming.md) | Naming a new module, collection, constant or service |
| [Avoiding concept proliferation](../../docs/conventions/luau/avoiding-concept-proliferation.md) | Writing a helper, handling events, caching or storing state, or anything the codebase may already do |
| [Docs and comments](../../docs/conventions/luau/docs-and-comments.md) | Writing a docstring or a comment |
| [references/rx.md](references/rx.md) | Converting code to Rx, or touching code that mixes Rx with event handlers or `.Value` reads |
