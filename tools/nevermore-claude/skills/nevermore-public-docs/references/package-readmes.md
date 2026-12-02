# Package READMEs

A package's `README.md` is its landing page on npm and GitHub. Its job is small: get someone
browsing there a little bit sold on the package, enough that they click through to the docs. The
docs site does the rest. So a README isn't the API reference, which the docs site builds from
docstrings, and it isn't a design document, which is what a package's `docs/` folder is for.

A short README is better than a long one, and even the bare template is better than a wall of text.
Every extra paragraph or example is something a browsing reader has to get through, and most of them
stop well before the end.

## The template

Every package README starts from the same template, which `nevermore init package` generates: the
title, the badges, the one-line description from `package.json`, the "View docs" link, and the
install command. That frame stays the same across packages, so a reader who has seen one Nevermore
README knows where everything is in the next. What a package adds goes after it, starting with a
`## Usage` section.

## Selling the package

The first thing a new reader needs is a reason to care, in terms of what they're trying to do,
before anything about how the package works. The one-line description and the opening of
`## Usage` do this job.

Compare two ways to open the `metricutils` usage section:

> A `MetricUnit` knows what it measures. Arithmetic checks dimensions, and any unit reads back with
> `:In`.

> Show a speed as 36 km/h to one player and 22 mph to another, in their own language, convert studs
> to real-world units, and read "1h30m" from a text box, without writing any of the conversion math.

The first explains the mechanism, which only matters to someone who's already decided to use it. The
second says what a game developer gets, so they can tell in one sentence whether this is the package
they were looking for. The mechanism then shows up naturally in the examples.

## Usage examples

Code examples carry most of a good README. A couple of short blocks showing the most compelling
thing the package does, with the results written in as comments, tell a reader more than paragraphs
describing it:

```lua
local speed = MetricUnit.kilometers(36) / MetricUnit.hours(1)
speed:In("milePerHour") --> 22.369
```

Each block shows one thing a reader would want to do, introduced by a sentence that says what that
is. The examples are a taste, not a tour. `metricutils` shows the risk: its examples are each good,
but there are seven of them, covering speed and energy, studs, temperatures and time, formatting,
translation, parsing and custom unit systems. Together they read like an API walkthrough, and the
page stops reading well. Two or three of the strongest would sell it better, and the docs link is
right there for the rest.

Even a very short README benefits from one example. `maid` gets the length right, but a reader
still has to open the API docs to see what using it looks like, when three lines would show them:

```lua
local maid = Maid.new()
maid:GiveTask(part.Touched:Connect(onTouched))
maid:DoCleaning() -- disconnects it
```

## Features

A short `## Features` list answers the question a reader comparing packages is really asking: why
this one over the others? `maid`'s list does this well. "Supports Roblox deferred event mode",
"Handles reentrance correctly" and "Can give tasks or promises" are exactly the points that matter
to someone weighing it against other cleanup libraries, and none of them needs to name those
libraries to make the case. Features that any comparable package would also have don't earn a
bullet.

A package with its own `docs/` folder links it under a "Working on this package" heading.

## What stays out

A README that's grown sections like "Vocabulary", "How X is decided" or "What you can't do" has
started explaining the design and the full API. That material reads better where it belongs: the
class docstrings, where it shows up next to the API it describes, or the package's `docs/` folder.
Detailed setup walkthroughs fit the main docs site. What stays in the README is enough to decide and
enough to start.

:::note Onboarding READMEs
The docs site has no per-package guide pages yet, so a few READMEs, such as `datastore`'s and
`servicebag`'s, double as the onboarding tutorial for a core concept. Until those have somewhere
else to live, keep their walkthrough content rather than trimming it to a pitch.
:::

The [scanning advice in Writing docs](../../../docs/conventions/writing-docs.md) applies to READMEs too.
