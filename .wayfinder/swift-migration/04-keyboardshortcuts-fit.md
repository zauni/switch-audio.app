---
title: KeyboardShortcuts package — fit for two fixed global hotkeys
labels: [wayfinder:research]
status: closed
assignee:
blocked_by: []
---

## Question

Does sindresorhus/KeyboardShortcuts support two **fixed default** global hotkeys (⌘⇧N Switch, ⌘⇧M Mute) with no recorder UI, on macOS 15+, in a non-sandboxed `LSUIElement` app, under Swift 6?

Also check:
- current version and maintenance status
- whether it needs Accessibility/Input Monitoring permission
- how a hotkey's key equivalent can be shown on the matching `NSMenuItem` or `MenuBarExtra` item
- whether user-customised shortcuts persist in UserDefaults in a way that overrides our defaults

## Resolution

Use **KeyboardShortcuts 3.1.0** with **hard-coded** shortcuts (`KeyboardShortcuts.events(for: Shortcut(.n, modifiers: [.command, .shift]))`), not `Name(initial:)`, which stores the default in UserDefaults. No Accessibility or Input Monitoring permission is needed because it uses Carbon underneath. The menu item key equivalents are set by hand (one line each). Its manifest needs **Swift tools 6.2, which means Xcode 26 or later**.

Swallowing ⌘⇧N (Finder New Folder) is the same as the Tauri global shortcut today, so it counts as parity and needs no decision. Still to check on a real device: the hotkeys fire while the menu is open, and a failed registration is silent.

Findings: [research/keyboardshortcuts-fit.md](research/keyboardshortcuts-fit.md)
