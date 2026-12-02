---
title: Testing
sidebar_position: 6
---

# Testing

So you want to unit test your project. Roblox testing has a reputation for being painful — Nevermore removes
most of the reasons why:

- **Tests run in a real place, from your terminal.** `nevermore test` builds the package's test place and
  executes it in Studio locally or headlessly via Open Cloud. No manual Studio sessions, no hand-wired runners.
- **You write ordinary Jest.** Familiar `describe`/`it`/`expect`, strictly typed, with specs living next to
  the code they test.
- **Player I/O is already intercepted.** [PlayerMock](/api/PlayerMock) stands in for real players at the
  lowest level of the stack, so server logic, remoting round-trips, and client UI all run headless through
  production code paths — no connected client, no stubbing in your tests.
- **CI is included.** `nevermore batch test` detects changed packages, runs them in the cloud, and posts
  results to your PR.

## Writing tests

- **[Writing Tests](writing-tests/index.md)** — The shape of a spec, cleaning up after a test, observables, and rejections that fail a run.
- **[Writing PlayerMock Tests](writing-tests/writing-player-mock-tests.md)** — Using PlayerMock for players, including server and client bags in one place.
- **[Writing Tests with Roblox Signals](writing-tests/writing-tests-with-roblox-signals.md)** — Which engine signals and behaviors work in a headless test place.
- **[Writing Tests in an Untested Package or Game](writing-tests/writing-tests-in-an-untested-package-or-game.md)** — The deploy config, Rojo project, script template and Jest config a package needs before its first spec.
- **[Writing Integration Tests](writing-tests/writing-integration-tests.md)** — Full-game integration tests, base place merging, and the deploy pipeline.

## Running tests

- **[Running Tests](running-tests/index.md)** — `nevermore test` and `nevermore batch test`, credentials, and running headless on Linux.
- **[Running Tests in CI/CD](running-tests/running-tests-in-ci-cd.md)** — Failure annotations, how CI is designed, and tests on PRs from forks.
