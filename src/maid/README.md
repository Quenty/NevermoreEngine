## Maid
<div align="center">
  <a href="http://quenty.github.io/NevermoreEngine/">
    <img src="https://github.com/Quenty/NevermoreEngine/actions/workflows/docs.yml/badge.svg" alt="Documentation status" />
  </a>
  <a href="https://discord.gg/mhtGUS8">
    <img src="https://img.shields.io/discord/385151591524597761?color=5865F2&label=discord&logo=discord&logoColor=white" alt="Discord" />
  </a>
  <a href="https://github.com/Quenty/NevermoreEngine/actions">
    <img src="https://github.com/Quenty/NevermoreEngine/actions/workflows/build.yml/badge.svg" alt="Build and release status" />
  </a>
</div>
Easily cleanup event listeners and objects in Roblox

<div align="center"><a href="https://quenty.github.io/NevermoreEngine/api/Maid">View docs →</a></div>

## Installation
```
npm install @quenty/maid --save
```

## Features

* Supports Roblox deferred event mode
* Handles reentrance correctly
* Can give tasks or promises
* Supports promise library

## Promise cleanup

Use `maid:GivePromise(sharedPromise)` to listen to a shared promise for the
lifetime of a maid. If the promise is still pending, this returns a wrapper.
Cleaning the maid rejects the wrapper and leaves the original promise running
for its other consumers.

Use `maid:GiveTask(promise)` when the maid owns the pending promise. Cleanup
calls `Destroy()` on that promise, so any cleanup registered with its `Finally`
handler runs.
