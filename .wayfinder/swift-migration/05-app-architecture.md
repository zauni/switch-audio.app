---
title: App architecture — modules, seams and the testable core
labels: [wayfinder:grilling]
status: closed
assignee: zauni
blocked_by: [01-status-item-framework.md, 03-coreaudio-in-swift.md, 04-keyboardshortcuts-fit.md]
---

## Question

What are the app's modules and their interfaces? Specifically:
- the protocol over CoreAudio (the seam the tests fake)
- where the Switch decision and the Mute toggle live
- how state flows from CoreAudio listeners to the Status Item
- how hotkeys and menu actions call into the core

Also:
- How do CoreAudio listener callbacks reach the Status Item under Swift 6? The CoreAudio research points to blocks on `.main` plus `MainActor.assumeIsolated`; confirm that or pick an alternative.
- What does the app do when the Current Input has no mute control? Today the app aborts on startup.
- Should a change to the default output also refresh the menu? Today only input changes are observed.

Which unit tests prove the Switch decision? Consult the `codebase-design` skill.

## Resolution

**Modules**
```
AppDelegate (composition root)
 ├─ StatusMenu      AppKit; render(AudioState) → icon + menu; menu actions → AudioSwitcher
 ├─ Hotkeys         KeyboardShortcuts ⇧⌘N/⇧⌘M → AudioSwitcher
 └─ AudioSwitcher   core, @MainActor: Switch + Mute decisions, current state
     └─ AudioHardware (protocol = the seam)
          ├─ CoreAudioHardware   real (raw AudioObject*)
          └─ FakeAudioHardware   in-memory, for unit tests
```

**The AudioHardware seam**
```swift
protocol AudioHardware {
  func devices() -> [AudioDevice]                   // id, name, isBuiltIn, hasInput, hasOutput
  func defaultInput() -> AudioDevice?
  func setDefault(_ id: AudioDeviceID, for: Direction) throws
  func isMuted(_ id: AudioDeviceID) -> Bool?        // nil = no mute control
  func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws
  func onChange(_ handler: @escaping @MainActor () -> Void)
}
```
`onChange` is one coarse "something changed" signal. The real adapter moves its mute listener to the new Current Input internally.

**The AudioSwitcher interface**: `state: AudioState` (Current Input name, kind Headset/Built-in/Other, `muted: Bool?`), plus `switchPair()`, `toggleMute()` and `onStateChange`. `onStateChange` is the only place StatusMenu re-renders.

**Behaviour**
- **Other:** when the Current Input is Other, Switch goes to the Headset. The icon is SF Symbol `mic` / `mic.slash` (template).
- **Target pair missing:** Switch does nothing and plays `NSSound.beep()`.
- **No mute control:** the mute item is disabled, the icon shows the unmuted variant, and ⇧⌘M does nothing.
- **Default output changes made outside the app:** ignored.
- **Errors** from `setDefault` or `setMuted`: `os.Logger` plus a beep. A beep always means "that didn't work".
- **Concurrency:** everything is `@MainActor`. CoreAudio listener blocks run on `.main` and are wrapped in `MainActor.assumeIsolated`. No actors, no async.

**Unit tests** (through AudioSwitcher with FakeAudioHardware)
1. Headset → Switch → Built-in pair
2. Built-in → Switch → Headset pair
3. Other → Switch → Headset
4. Headset missing → Switch → no change, plus a beep (beep injected or observable)
5. `toggleMute` flips mute on the Current Input
6. No mute control → `toggleMute` does nothing, and `state.muted == nil`
7. The fake fires `onChange` → `onStateChange` is called with the new state

There are no UI tests; StatusMenu is checked by running the app.

**Scope change:** the destination is now parity **plus** a short polish list: the beep cue, the Other icon, and error feedback. Showing the current output or a mixed-pair state is out of scope.
