# Finishing Rx conversions

Converting code to Rx usually starts small. One event handler becomes an observable, often to reach
an operator like `Rx.throttleTime`, and the code around it stays the way it was. That leaves a
function that's half reactive and half imperative, and a mix is harder to read than either style on
its own.

This page covers what a mix looks like, how to finish the conversion, and where Rx should stop. For
an introduction to Rx itself, see [Rx in the core patterns](https://github.com/Quenty/NevermoreEngine/blob/main/docs/architecture/patterns.md#rx-observables).

## Why a mix is worse than either style

In imperative code, a reader follows events: this handler fires, it reads some state, it writes
some state. In Rx code, a reader follows data: these inputs combine into this output. Each style is
easy to follow on its own terms. A mix asks the reader to do both at once, and to work out which
parts of the state are pushed through the stream and which are pulled from somewhere else on the
side.

The pulls are where bugs hide. A subscription that reads `someValue.Value`, or asks
`binder:Get(instance)`, sees whatever that state happened to be when the stream last fired. It
doesn't notice when the state changes in between, so the code either polls, reacting late, or misses
the change entirely. Cleanup splits the same way, with some of it on maids and some of it on
subscriptions.

## What a half-converted function looks like

This is idle detection after its per-frame loop was switched to `Rx.throttleTime`:

```lua
function IdleServiceClient._handleAliveHumanoidChanged(self: IdleServiceClient): ()
	local humanoid = self._humanoidTracker.AliveHumanoid.Value
	if not humanoid then
		self._maid._humanoidMaid = nil
		return
	end

	local maid = Maid.new()
	local lastMove = os.clock()

	local function update()
		self._humanoidIdle.Value = os.clock() - lastMove >= STANDING_TIME_REQUIRED
	end

	maid:GiveTask(self._enabled.Changed:Connect(function()
		lastMove = os.clock()
	end))

	maid:GiveTask(Rx.fromSignal(RunService.Stepped)
		:Pipe({
			Rx.throttleTime(UPDATE_RATE, { leading = true, trailing = false }),
		})
		:Subscribe(function()
			local rootPart = humanoid.RootPart
			if self._ragdollBinder:Get(humanoid) then
				lastMove = os.clock()
			elseif rootPart and rootPart.AssemblyLinearVelocity.Magnitude > MOVE_DISTANCE_REQUIRED then
				lastMove = os.clock()
			end
			update()
		end))

	self._maid._humanoidMaid = maid
end
```

The throttle is Rx, and everything around it isn't:

- The humanoid is read with `.Value`, and the whole function reruns from a `Changed` handler that
  swaps a named maid by hand.
- `_enabled` is a `.Changed:Connect`.
- Every tick polls `self._ragdollBinder:Get(humanoid)`, although the binder can be observed.
- A mutable `lastMove` local carries state between callbacks.
- The result is written with `self._humanoidIdle.Value =` inside the subscription.

## Finishing the conversion

Finishing means following the data in both directions from the part that's already Rx.

**Upstream, every input is observed rather than read.** Each piece of state the subscription reads
becomes an input to the stream:

| Instead of reading | Observe |
| --- | --- |
| `valueObject.Value` | `valueObject:Observe()`, or `valueObject:ObserveBrio()` for something with a lifetime |
| `binder:Get(instance)` | `binder:Observe(instance)` |
| `instance.Property` | `RxInstanceUtils.observeProperty(instance, "Property")` |
| A signal plus a `.Changed:Connect` | `Rx.fromSignal(signal)`, or the object's own `Observe*` method |
| A set of players, children or tagged instances | `RxPlayerUtils`, `RxInstanceUtils` or `RxBinderUtils` brios |

**In the middle, state is derived rather than stored.** A mutable local that callbacks write to is
state the stream should compute instead. `Rx.combineLatest` joins the inputs, and `Rx.switchMap`
turns them into the current answer, restarting whenever an input changes. Timing that used to be
"remember when, then check later" becomes an observable that emits later.

**Downstream, the output is mounted rather than assigned.** `valueObject:Mount(observable)` keeps
a `ValueObject` in sync with a stream and returns a cleanup task, which replaces both the
`.Value =` assignment and the subscription that made it.

**Lifetimes come from brios rather than named maids.** "Do this while there's a humanoid" is
`AliveHumanoid:Observe()` with `Rx.switchMap`, or `ObserveBrio` with `RxBrioUtils.switchMapBrio`.
The previous humanoid's work is torn down automatically when the next one arrives, so there's no
`self._maid._humanoidMaid` to swap.

Finished, the same idle detection is one stream:

```lua
function IdleServiceClient._observeHumanoidIdle(self: IdleServiceClient, humanoid: Humanoid): Observable.Observable<boolean>
	return Rx.combineLatest({
		enabled = self._enabled:Observe(),
		isRagdolled = self._ragdollBinder:Observe(humanoid):Pipe({
			Rx.map(function(ragdoll)
				return ragdoll ~= nil
			end),
		}),
		isMoving = Rx.fromSignal(RunService.Stepped):Pipe({
			Rx.throttleTime(UPDATE_RATE, { leading = true, trailing = false }),
			Rx.map(function()
				local rootPart = humanoid.RootPart
				return rootPart ~= nil and rootPart.AssemblyLinearVelocity.Magnitude > MOVE_DISTANCE_REQUIRED
			end),
			Rx.distinct(),
		}),
	}):Pipe({
		Rx.switchMap(function(state)
			if state.isRagdolled or state.isMoving then
				return Rx.of(false)
			end
			return Rx.of(true):Pipe({
				Rx.delay(STANDING_TIME_REQUIRED),
				Rx.startWith({ false }),
			})
		end),
	})
end
```

And in `Init`, the output is mounted once, for whichever humanoid is alive:

```lua
self._maid:GiveTask(self._humanoidIdle:Mount(self._humanoidTracker.AliveHumanoid:Observe():Pipe({
	Rx.switchMap(function(humanoid)
		if not humanoid then
			return Rx.of(false)
		end
		return self:_observeHumanoidIdle(humanoid)
	end),
})))
```

Every input is visible in one `combineLatest`, the idle rule is in one `switchMap`, and there's no
state outside the stream. Toggling `_enabled` re-emits the combined state, which restarts the
standing timer, the same behavior the old `lastMove = os.clock()` reset gave.

## Where Rx stops

Finishing a conversion doesn't mean every line becomes an operator.

- **Sources with no observable equivalent are fine.** Velocity has no change signal, so sampling it
  on a throttled `Stepped` is the right source. The rule is about reading state that *can* be
  observed.
- **Plain computation stays plain.** The body of an `Rx.map` that works out a number, or a pure
  `*Utils` function it calls, doesn't need to be reactive.
- **The edge is a single subscription or mount.** Somewhere the stream has to touch the engine or a
  UI, and one `Subscribe` or `Mount` at that edge is the intended end of the chain.
- **A public API keeps its shape.** If callers use `GetIsIdle()`, that method can read the mounted
  `ValueObject`. Converting the internals doesn't require converting every caller in the same
  change.

A conversion is finished when, inside the reactive part, nothing reads state that could have been
observed, nothing writes state that could have been derived, and no maid is swapped by hand to
follow something's lifetime.
