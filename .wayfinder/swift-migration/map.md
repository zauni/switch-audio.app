---
title: Migrate switch-audio to native Swift
labels: [wayfinder:map]
status: closed
---

## Destination

A decision-complete spec for a native Swift macOS app that replaces the Tauri/React/Rust app with **feature parity plus a short polish list** (beep when Switch/Mute can't happen or fails; "Other" Current Input icon). Nothing else beyond parity. Every choice is locked, so building it is ordinary implementation work in later sessions.

## Notes

- **Domain**: macOS menu bar utility over CoreAudio. Vocabulary is in [GLOSSARY.md](../../GLOSSARY.md). Use those terms: Headset, Built-in Device, Device Pair, Current Input, Switch, Mute, Status Item.
- **Tracker**: local markdown (GitHub is not reachable from the sandbox). One file per ticket in this folder. Frontmatter fields: `title`, `labels` (`wayfinder:<type>`), `status` (open/closed), `assignee` (the claim), `blocked_by` (ticket filenames). Frontier = `status: open`, every `blocked_by` closed, no `assignee`. Research findings go in `research/<name>.md` instead of `research/*` branches, because `.git` is read-only in the sandbox.
- **Why Swift**: remove the TS↔Rust↔CoreAudio plumbing and use macOS native APIs directly. React is dead weight with no window. Learning Swift is a bonus, so prefer idiomatic, mainstream Swift over clever choices.
- **Locked in charting**:
  - Same repo, same bundle id `com.mzaunseder.switch-audio`. Tauri/React/Rust is deleted at cutover.
  - Minimum version is **macOS 15+**.
  - Built-in Device is identified as "built-in", not by its localised name. The Headset is still identified by name.
  - Menu strings stay German and hardcoded, exactly as today.
  - The `KeyboardShortcuts` package (sindresorhus) is OK for global hotkeys. SwiftPM dependencies in general are fine when they replace real code.
  - A small testable core: switch/mute logic behind a protocol over CoreAudio, with a few unit tests.
  - Existing PNG icons move as-is into the Xcode asset catalog as template images (parity; redrawing is out of scope).
  - Apple Development signing, hardened runtime, **no** App Sandbox, personal use only.
- **Parity checklist** (today's behaviour):
  - Status Item icon (template): headset/laptop × muted/unmuted.
  - Menu: "Audio-Gerät wechseln" (⌘⇧N), "Stummschalten"/"Aktivieren" (⌘⇧M, icon flips), disabled "Aktuelles Gerät: <name>", separator, "Beenden".
  - Global hotkeys ⌘⇧N (Switch) and ⌘⇧M (Mute).
  - Live updates when the Current Input changes or its mute changes (from any source). The mute observation follows the Current Input.
  - No window, no Dock icon.

## Decisions so far

- [Write the migration spec — assemble the decisions into one hand-off document](08-write-the-spec.md): **destination reached**: [docs/swift-migration-spec.md](../../docs/swift-migration-spec.md) + [ADR 0001](../../docs/adr/0001-native-swift.md); ⇧⌘M without mute control beeps; double-fire fallback = pause hotkeys while menu open.
- [Repo layout and cutover — where the Swift app lives and when Tauri goes](06-repo-layout-cutover.md): Xcode project at root; built on `swift-migration` branch, Tauri deleted in its last commit; gate = 7 unit tests + manual parity checklist; PNGs → asset catalog.
- [App architecture — modules, seams and the testable core](05-app-architecture.md): AppDelegate + StatusMenu + Hotkeys over an `AudioSwitcher` core behind an `AudioHardware` protocol (real + fake); coarse `onChange`; all `@MainActor`; beep + log on failure; 7 unit tests.
- [Status Item framework — SwiftUI MenuBarExtra or AppKit NSStatusItem?](01-status-item-framework.md): AppKit `NSStatusItem` + `NSMenu`; MenuBarExtra didn't render menu-item icons (parity break).
- [KeyboardShortcuts package — fit for two fixed global hotkeys](04-keyboardshortcuts-fit.md): yes, v3.1.0 with hard-coded shortcuts (not `Name(initial:)`); no permissions; needs Xcode 26+.
- [Project tooling — how is the Swift app built?](02-project-tooling.md): plain committed Xcode project (app + test target, shared scheme), built/tested via `xcodebuild`; SwiftPM-only and XcodeGen/Tuist rejected.
- [CoreAudio from Swift — APIs for the parity features](03-coreaudio-in-swift.md): raw `AudioObject*` in one ~150-line file, no wrapper; listener blocks on `.main` + `MainActor.assumeIsolated`; guard mute with `HasProperty`.
- [tinyjs as a TypeScript alternative to Swift — how hard is CoreAudio via its FFI?](07-tinyjs-alternative.md): no, stay Swift; FFI can't safely receive CoreAudio listener callbacks (polling or a native helper needed), pre-1.0 single-maintainer runtime.

## Not yet specified


## Out of scope

- Showing the current output device or a mixed-pair state (input and output from different pairs). Needs a new concept, not polish (raised in [App architecture](05-app-architecture.md)).
- README todos and long-term goals: Bluetooth Pro X 2 support, settings UI, battery status, voice-level meter, connection-type display, bigger/warning icons. Beyond parity and the agreed polish list; a separate effort later.
- Multi-language support (strings stay German).
- App Sandbox, notarisation, App Store or any distribution beyond personal use.
- Support for macOS older than 15.
