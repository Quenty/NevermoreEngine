---
title: Writing Docs
sidebar_position: 5
---
<!-- Copied from docs/conventions/writing-docs.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Writing docs

Most people read a docs page by scanning it: headings, the first line of a paragraph, code blocks,
anything that stands out. A page written as an even wall of prose makes them read everything to find
the one thing they needed, and makes it easy to miss the one thing they shouldn't. This page covers
the tools that help a reader scan. For where a new page goes and how the docs are organized, see the
documentation index in `docs/_AI_INDEX.md`.

## Callouts

Docusaurus renders admonition blocks as boxed callouts, and they're the strongest scanning signal a
page has:

```md
:::tip New to Nevermore?
Start with the [Intro](https://github.com/Quenty/NevermoreEngine/blob/main/docs/conventions/intro.md) for an overview and [Install](https://github.com/Quenty/NevermoreEngine/blob/main/docs/conventions/install.md) for setting up the CLI.
:::
```

A callout is for information that matters to the reader but would interrupt the page if it sat in
the main text. The main text carries the explanation; the callout catches someone at the moment it
applies. The type tells the reader how much attention to give it:

| Callout | Use it for | Example from these docs |
| --- | --- | --- |
| `:::tip Heading` | A shortcut, a prerequisite, or a better path the reader might not know about | "New to Nevermore?" at the top of the deploy guide, pointing to Intro and Install first |
| `:::note Heading` | Context worth knowing that sits beside the topic rather than in it | "Back-compat aliases" in the CLI reference: the old command names still work |
| `:::info Heading` | Background that explains why something is the way it is | The custom Rojo and luau-lsp builds the toolchain uses |
| `:::caution Heading` | Something surprising that's intentional, so the reader doesn't "fix" it | The Server folder being cloned into `ReplicatedStorage` in Studio |
| `:::warning Heading` | Something that will break or behave badly if ignored | Services can't yield in `:Init()` |
| `:::danger Heading` | Data loss or something irreversible | Rarely needed |

Give callouts a title, as in `:::tip New to Nevermore?`. The title is what a scanning reader actually
reads: it tells them whether this box is about their situation, so they can stop or move on without
reading the body. A bare `:::tip` makes them read it to find out, which is exactly what scanning is
trying to avoid.

Callouts lose their pull when there are many of them. A section with one stands out; a section where
every other paragraph is boxed reads like a wall again, just a louder one. If most of what a section
says seems to deserve a callout, the section's main text probably needs reorganizing instead. A
callout also works best short: a sentence or a few. A callout that needs several paragraphs or its
own code examples is usually a section in disguise.

## Other ways to help a reader scan

- **Headings that say what's in the section**, so the sidebar table of contents works as a summary.
  "Merging with an existing place" says more than "Advanced".
- **A first sentence that carries the point** of its paragraph, so skimming the first lines of each
  paragraph gives the gist.
- **Tables for parallel information**, such as options, flags or types side by side, rather than a
  paragraph per item.
- **Code blocks for anything the reader will type or copy**, including commands and file names in
  context.
- **Bold lead-ins on list items** when each item is a distinct idea, so a reader can find the one
  they want down the left edge.
