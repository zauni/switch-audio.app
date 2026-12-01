# 1. Rewrite the app in native Swift with AppKit

Date: 2026-12-01 · Status: accepted

## Context

The app was built with Tauri 2: a TypeScript/React frontend that only drives the tray menu (it has no visible window), and a Rust backend that calls CoreAudio through FFI. Every feature crossed three languages. CoreAudio change notifications needed a Rust channel plus a 100 ms polling thread to reach the frontend. The owner is mainly a TypeScript developer. Learning Swift is welcome but secondary.

## Decision

Rewrite the app as a native Swift app (macOS 15+, Xcode project, Swift 6). It uses AppKit `NSStatusItem` + `NSMenu` for the menu bar, raw `AudioObject*` CoreAudio calls, and KeyboardShortcuts for the global hotkeys. Full details are in [the Swift migration spec](../swift-migration-spec.md).

## Alternatives rejected

- **Keep Tauri:** the multi-language plumbing is exactly the friction being removed.
- **tinyjs (TypeScript on txiki.js):**
  - Its FFI can't safely receive CoreAudio listener callbacks. They arrive on a foreign thread, and the backend never processes the main dispatch queue, so live updates would need polling or a native helper.
  - The runtime is pre-1.0 with a single maintainer.
  - It wouldn't save any code over Swift.
- **SwiftUI `MenuBarExtra`:** in a prototype on the owner's Mac it did not render icons inside menu items, which is a parity break. AppKit supports every menu feature directly.

## Consequences

- One language and native APIs. The compiler checks the CoreAudio calls, and change notifications arrive on the main queue with no polling.
- The owner has to learn Swift, AppKit and Xcode.
- Builds require macOS, Xcode 26+ and a macOS 15+ deployment target.
- Going back to a web-tech stack would be another full rewrite.
