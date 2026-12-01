# Does sindresorhus/KeyboardShortcuts fit?

Question: two fixed global hotkeys (Cmd+Shift+N switch device, Cmd+Shift+M toggle mute) in a non-sandboxed, LSUIElement, macOS 15+, Swift 6 menu bar app. Is [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) the right tool, or plain Carbon `RegisterEventHotKey`?

Sources: the repo at tag `3.1.0` (commit `772133d`, 2026-09-12), read directly. Links below point at `main`.

## Version and maintenance

- Current release **3.1.0** (2026-09-12). Recent tags: 3.0.0 (2026-06-14), 3.0.1 (2026-06-17), 3.1.0. Recent commits: "Improve macOS 27 compatibility" (2026-09-02) and fixes for menu-open behaviour. It is actively maintained. ([tags](https://github.com/sindresorhus/KeyboardShortcuts/tags), [readme "Version"](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/readme.md#version))
- `Package.swift` uses `swift-tools-version:6.2`, platform `.macOS(.v10_15)`, and builds the target with `.defaultIsolation(MainActor.self)` plus the `NonisolatedNonsendingByDefault` and `InferIsolatedConformances` upcoming features. So it is built as Swift 6 strict-concurrency code with MainActor isolation by default. Our project needs a **Swift 6.2+ toolchain (Xcode 26+)** to resolve the package. ([Package.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Package.swift))
- Used in production in the author's own apps (Dato, Jiffy, Plash, Lungo). ([readme](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/readme.md))

## Fixed shortcuts with no recorder UI: yes, two ways

1. **Hard-coded `Shortcut`, no UserDefaults at all.** The readme's "Hard-coded keyboard shortcuts" section shows how:
   ```swift
   let shortcut = KeyboardShortcuts.Shortcut(.n, modifiers: [.command, .shift])
   Task { for await e in KeyboardShortcuts.events(for: shortcut) where e == .keyUp { … } }
   ```
   `events(for: Shortcut)` registers the Carbon hotkey directly ([KeyboardShortcuts.swift `events(for shortcut:)`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/KeyboardShortcuts.swift)). Nothing is persisted. The docs say "prefer user-customizable shortcuts", which is advice, not a technical limit.
2. **`Name` with `initial:`**, e.g. `Self("switchDevice", initial: .init(.n, modifiers: [.command, .shift]))`, then `onKeyUp(for:)`. No Recorder is needed. ([readme "Initial keyboard shortcuts"](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/readme.md#initial-keyboard-shortcuts))

## UserDefaults persistence: the `initial:` route can override "defaults"

- Names are stored under the key `KeyboardShortcuts_<name>` as a JSON string. ([KeyboardShortcuts.swift `userDefaultsPrefix`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/KeyboardShortcuts.swift))
- `Name.init(_:initial:)` calls `setInitialShortcutIfNeeded`, which **writes the initial shortcut into UserDefaults only if the key is absent** ([Name.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/Name.swift)). After that, the stored value wins. If we later change the default in code, existing installs keep the old one. A stored `false` means the shortcut is disabled (`setShortcut(nil, for:)` on a name that has an initial shortcut writes `false`). A stray `defaults write` can also change or disable it.
- The hard-coded `events(for: Shortcut)` route does not touch UserDefaults, so it avoids all of this.

## Permissions: none

- Readme FAQ: "Does this package cause any permission dialogs? **No.**" It works in a sandbox and is Mac App Store compatible. ([readme FAQ](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/readme.md#does-this-package-cause-any-permission-dialogs))
- That is because it uses Carbon `RegisterEventHotKey` + `InstallEventHandler` on `GetEventDispatcherTarget()`, not a CGEventTap. ([HotKey.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/HotKey.swift)) Neither Accessibility nor Input Monitoring is needed.
- The macOS 15 Option-only restriction applies only to sandboxed apps ([Recorder.swift note](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/Recorder.swift), [Apple forum](https://developer.apple.com/forums/thread/763878?answerId=804374022#804374022)). Cmd+Shift is not affected either way.

## Showing the key equivalent in menus

- **NSMenuItem:** `menuItem.setShortcut(for: .name)` sets `keyEquivalent` and `keyEquivalentModifierMask` and keeps them updated when the shortcut changes. It **takes a `Name`, not a `Shortcut`**, so you need the `initial:` route. For a hard-coded `Shortcut`, set it by hand with the public `shortcut.nsMenuItemKeyEquivalent` and `shortcut.modifiers`, or just write `keyEquivalent = "n"; keyEquivalentModifierMask = [.command, .shift]`. ([NSMenuItem++.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/NSMenuItem%2B%2B.swift), [Shortcut.swift `nsMenuItemKeyEquivalent`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/Shortcut.swift))
- **SwiftUI MenuBarExtra:** `shortcut.toSwiftUI` returns a `SwiftUI.KeyboardShortcut?` for `.keyboardShortcut(...)` on a `Button` ([Shortcut.swift `toSwiftUI`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/Shortcut.swift)). For fixed keys, `.keyboardShortcut("n", modifiers: [.command, .shift])` does the same with no library. Note that this registers a *local* key equivalent as well. While the menu is open, a press can then fire both the menu item and the global hotkey. See the next point.
- **Menu-open behaviour:** while an `NSMenu` is tracking, `HotKeyCenter` switches to `.menuOpen` mode and handles raw key events instead of Carbon hotkeys. This fixes the buffered-events problem for menu bar apps ([HotKey.swift `Mode`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/HotKey.swift), [issue #1](https://github.com/sindresorhus/KeyboardShortcuts/issues/1)). The doc comment on `setShortcut(for:)` still says you must disable hotkeys yourself in `menuWillOpen`. Given the `.menuOpen` code, that comment looks out of date. Not verified on a device. Test whether a key equivalent on the menu item and the global hotkey both fire while the menu is open.

## Cmd+Shift+N conflicts and swallowing

- Cmd+Shift+N is Finder's "New Folder" (and "new incognito/private window" in browsers). Cmd+Shift+M is less common but used, e.g. in some chat apps.
- With Carbon hotkeys, the registering app gets the event and the frontmost app does not. The library's handler returns `noErr` for its own hotkey IDs ([HotKey.swift `handleHotKeyEvent`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/HotKey.swift)). **So yes, while our app runs, Finder's New Folder via keyboard stops working**, and so do browsers' Cmd+Shift+N. This comes from the Carbon mechanism, not from the library. Plain `RegisterEventHotKey` behaves the same way. (Swallowing is documented Carbon behaviour and was not re-tested here.)
- The library's conflict detection (`ConflictPolicy`: menu item / system shortcut / disallowed) runs **only in the Recorder** ([ConflictPolicy.swift](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/ConflictPolicy.swift)). With fixed shortcuts you get no warning. If registration fails (for example, another app already holds the combo), `onRegistrationFailed` drops the hotkey **silently**, with no public callback ([KeyboardShortcuts.swift `registerIfNeeded`](https://github.com/sindresorhus/KeyboardShortcuts/blob/main/Sources/KeyboardShortcuts/KeyboardShortcuts.swift)).

## Compared with Carbon `RegisterEventHotKey` and no dependency

What the library wraps for our case is about 40 lines: `InstallEventHandler(GetEventDispatcherTarget(), …, kEventHotKeyPressed)` plus two `RegisterEventHotKey` calls with fixed key codes (`kVK_ANSI_N`, `kVK_ANSI_M`, `cmdKey | shiftKey`), and a switch on `EventHotKeyID.id`. Same permissions (none), same swallowing, same Carbon dependency.

| | KeyboardShortcuts 3.1.0 | Raw Carbon |
|---|---|---|
| Permissions | none | none |
| Lines in our code | ~10 | ~40 (C callback + `@convention(c)` + MainActor hop) |
| Swift 6 concurrency | handled (MainActor default) | we write the C-callback-to-MainActor hop |
| Works while our menu is open | yes (`.menuOpen` raw-key mode) | no; events buffer until the menu closes, unless we add handling |
| Registration failure visible | no (silent) | yes (`OSStatus`) |
| Menu key-equivalent helper | `setShortcut(for: Name)`, `toSwiftUI` | write `keyEquivalent` by hand (one line) |
| Toolchain constraint | Swift tools 6.2 / Xcode 26+ | none |
| Future user remapping | Recorder is ready | build it ourselves |

## Recommendation

**Use KeyboardShortcuts 3.1.0 with hard-coded shortcuts via `KeyboardShortcuts.events(for: Shortcut)`, not `Name(initial:)`.** It costs no permissions, handles Swift 6 isolation and the menu-open case that menu bar apps hit, is actively maintained, and avoids UserDefaults state overriding code defaults. Set the menu item's key equivalent by hand (`"n"`, `[.command, .shift]`) or via `shortcut.toSwiftUI`. If user remapping comes later, switch to `Name` + `Recorder`.

Pick raw Carbon instead only if you want zero dependencies or need to see registration failures. Our needs are about 40 lines, and losing the menu-open handling matters little if the hotkeys don't need to work while our own menu is open.

Either way, Cmd+Shift+N **will take Finder's New Folder and browsers' private window away** while the app runs. This is a product decision, not a library choice. Consider Cmd+Opt+Shift or Ctrl+Opt variants if that matters.
