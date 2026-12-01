---
title: Project tooling — how is the Swift app built?
labels: [wayfinder:research]
status: closed
assignee:
blocked_by: []
---

## Question

Which project setup is both beginner-friendly and what professional macOS Swift developers actually use for a small menu bar app?

Candidates: a plain Xcode project (`.xcodeproj` committed), SwiftPM-only plus a bundling script, or a generator (XcodeGen / Tuist).

Constraints:
- The app must be built and tested from the CLI (`xcodebuild` / `swift build` / `swift test`) because agents do the build.
- It must handle signing (Apple Development), hardened runtime, `LSUIElement`, the asset catalog, the bundle id `com.mzaunseder.switch-audio`, and a SwiftPM dependency (`KeyboardShortcuts`).
- It needs a unit-test target.
- How much merge pain does a committed `.xcodeproj` cause for a solo dev?

## Resolution

Use a **plain Xcode project** created from the macOS App template and committed to the repo. It has one app target, one unit-test target and a shared scheme, uses buildable folders, and adds KeyboardShortcuts as a SwiftPM package dependency. Requires Xcode 26 or later (see the KeyboardShortcuts ticket). LSUIElement, hardened runtime, signing, the bundle id and the asset catalog are all set through standard build settings. Agents build and test with `xcodebuild -scheme SwitchAudio -destination 'platform=macOS' build|test`, not `swift build`.

Rejected:
- **SwiftPM-only:** it can't produce an `.app` bundle, and KeyboardShortcuts' resource bundle crashes or breaks code signing outside an Xcode-built app.
- **XcodeGen/Tuist:** an extra tool and a generate step, for merge problems a solo developer doesn't have.

Not fetched: Apple docs on buildable folders and on the JSON `.xcproj` format (developer.apple.com was blocked by the firewall). Those two claims come from search excerpts.

Findings: [research/project-tooling.md](research/project-tooling.md)
