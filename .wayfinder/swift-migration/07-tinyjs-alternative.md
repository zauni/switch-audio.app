---
title: tinyjs as a TypeScript alternative to Swift — how hard is CoreAudio via its FFI?
labels: [wayfinder:research]
status: closed
assignee:
blocked_by: []
---

## Question

The owner is mainly a TypeScript developer. Could tinyjs (https://tinyjs.app/llms.txt) build this menu bar app with strict parity instead of native Swift, and still meet the goal of removing the multi-language plumbing?

Focus on its **FFI**: how much trouble is it to call CoreAudio? The calls needed are:
- `AudioObjectGetPropertyData` / `SetPropertyData` with `AudioObjectPropertyAddress` structs and out-pointers
- `AudioObjectAddPropertyListenerBlock` or the C-callback listener, with callbacks arriving on another thread

Also cover:
- status item and menu support (template icons, dynamic items, key equivalents)
- global hotkeys
- bundling, signing and hardened runtime as an `.app`
- maturity and maintenance
- testing

Compare effort and risk against the Swift route (see the closed CoreAudio from Swift ticket).

## Resolution

**Stay with Swift.** tinyjs (txiki.js backend, about 6 MB apps, MIT licence) fits the menu bar, hotkeys and signing well. Its FFI is the problem:
- **Plain calls:** medium difficulty. `Get/SetPropertyData` and the structs work, but every signature and offset is typed by hand, and a mistake crashes the app instead of failing to compile.
- **Listeners:** not possible. Callbacks run JS on CoreAudio's thread, which leads to crashes, and the backend never processes the main dispatch queue, so listener blocks don't help. That leaves about 300 ms polling (stale values, icon lag) or a native helper, which brings back the plumbing this migration removes.
- **Maturity:** 5 months old, v0.78, essentially one maintainer, and it has already replaced its FFI API once.
- **Code size:** about 230–280 lines either way, so no saving.

Checked from source only; nothing was run on a Mac.

Findings: [research/tinyjs-alternative.md](research/tinyjs-alternative.md)
