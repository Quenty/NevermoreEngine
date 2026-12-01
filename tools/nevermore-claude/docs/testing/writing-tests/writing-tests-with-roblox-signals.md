---
title: Writing Tests with Roblox Signals
sidebar_position: 2
---
<!-- Copied from docs/testing/writing-tests/writing-tests-with-roblox-signals.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Writing tests with Roblox signals

A test place runs a non-running DataModel on the server, so only some of the frame machinery is
alive. Knowing which decides what a spec can assert:

| API | Headless behavior |
| --- | --- |
| `RunService.Heartbeat` | Fires (~60/s). The only usable frame signal. |
| `RunService.Stepped` | Never fires, so `:Wait()` on it hangs and `:Once()` never resolves. |
| `RunService.RenderStepped` | Can be read, but connecting throws `RenderStepped event can only be used from local scripts`. |
| `RunService:BindToRenderStep` | Binds without erroring and then never invokes the callback — the silent one. |
| `BindableEvent.Event` | A real `RBXScriptSignal` you can `:Fire()` on demand. |
| `Humanoid:ChangeState` | Inert. The humanoid state machine never steps, so `StateChanged`, `Running`, `Jumping`, `Seated` and `Died` stay silent no matter how the rig is built. |
| Property and flag writes | `GetPropertyChangedSignal` and signals like `Humanoid.StateEnabledChanged` run their handlers before the next line, so a spec can write and assert inline without waiting a frame. |

That last row is the useful lever: anything taking a signal or an event — `StepUtils.bindToSignal`,
`StepUtils.onceAtEvent` — is best tested by firing a `BindableEvent` rather than waiting on frames,
which keeps the test synchronous and exact instead of timing-dependent. Reserve frame waiting for
code that reaches a step signal internally. Where a helper is hard-wired to `Stepped` or
`BindToRenderStep` its invocation simply cannot be asserted here; cover the parts that are real
(argument validation, the connect/cancel contract) and leave the rest to integration testing rather
than adding an environment branch to make it observable.
