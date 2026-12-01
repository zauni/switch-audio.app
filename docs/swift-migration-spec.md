# Swift migration spec

Replace the Tauri/React/Rust app with a native Swift macOS menu bar app. Vocabulary follows [GLOSSARY.md](../GLOSSARY.md): Headset, Built-in Device, Device Pair, Current Input, Other, Switch, Mute, Status Item.

## 1. Scope

**Feature parity** with today's app, **plus** this polish list and nothing else:

1. A beep (`NSSound.beep()`) whenever Switch or Mute can't happen or fails.
2. An "Other" icon for a Current Input that is neither the Headset nor Built-in.
3. Robustness fixes that come free with the port: built-in devices are detected without relying on names, the app doesn't abort when a device has no mute control, and a device can be both input and output.

**Out of scope:**
- showing the current output or a mixed-pair state
- README roadmap items: Bluetooth Pro X 2, settings UI, battery, level meter, connection type, bigger icons, a new app icon
- multi-language support (strings stay German)
- App Sandbox, notarisation and distribution
- macOS older than 15

## 2. Platform and tooling

- **Requirements:** macOS **15+**, **Xcode 26+** (needed by KeyboardShortcuts' Swift tools 6.2), Swift 6 language mode.
- **Project:** a plain **Xcode project** from the macOS App template, committed. It has one app target (`SwitchAudio`), one unit-test target (`SwitchAudioTests`) and a shared scheme `SwitchAudio`, and uses buildable (folder-synchronised) groups.
- **Bundle id:** `com.mzaunseder.switch-audio`.
- **Build settings:**
  - `INFOPLIST_KEY_LSUIElement = YES` (no Dock icon)
  - `ENABLE_HARDENED_RUNTIME = YES`
  - automatic signing with the owner's Apple Development team
  - **no** App Sandbox entitlement
- **Dependency:** [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) **3.1.0**, added as a SwiftPM package through Xcode. There are no other dependencies.
- **CLI:**
  ```
  xcodebuild -scheme SwitchAudio -destination 'platform=macOS' build
  xcodebuild -scheme SwitchAudio -destination 'platform=macOS' test
  ```
  `swift build` and `swift test` don't apply to this setup.

## 3. Modules

```
AppDelegate (composition root)
 ├─ StatusMenu      AppKit NSStatusItem + NSMenu; render(AudioState); menu actions → AudioSwitcher
 ├─ Hotkeys         KeyboardShortcuts ⇧⌘N / ⇧⌘M → AudioSwitcher
 └─ AudioSwitcher   core: Switch + Mute decisions, current state
     └─ AudioHardware (protocol, the seam)
          ├─ CoreAudioHardware   real adapter, raw AudioObject* calls (one file, about 150 lines)
          └─ FakeAudioHardware   in-memory adapter, test target only
```

Everything is `@MainActor`. There are no actors, no `async` code and no background threads.

### 3.1 AudioHardware (the seam)

```swift
enum Direction { case input, output }

struct AudioDevice: Equatable {
  let id: AudioDeviceID
  let name: String
  let isBuiltIn: Bool      // transport type == kAudioDeviceTransportTypeBuiltIn
  let hasInput: Bool       // StreamConfiguration, input scope, > 0 channels
  let hasOutput: Bool      // StreamConfiguration, output scope, > 0 channels
}

@MainActor protocol AudioHardware {
  func devices() -> [AudioDevice]
  func defaultInput() -> AudioDevice?
  func setDefault(_ id: AudioDeviceID, for: Direction) throws
  func isMuted(_ id: AudioDeviceID) -> Bool?        // nil = device has no settable mute control
  func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws
  func onChange(_ handler: @escaping @MainActor () -> Void)
}
```

`onChange` is a single coarse "something changed, re-read" signal. It fires when the default input changes or when the Current Input's mute changes. The real adapter moves its mute listener to the new Current Input itself; callers never see listeners.

### 3.2 AudioSwitcher (the core)

```swift
enum InputKind { case headset, builtIn, other }

struct AudioState: Equatable {
  let inputName: String?    // nil if there is no default input
  let kind: InputKind
  let muted: Bool?          // nil = no mute control
}

@MainActor final class AudioSwitcher {
  init(hardware: AudioHardware, beep: @escaping () -> Void = { NSSound.beep() })
  private(set) var state: AudioState
  var onStateChange: ((AudioState) -> Void)?
  func switchPair()
  func toggleMute()
}
```

**Classification:**
- **Headset:** `name == "PRO X 2 LIGHTSPEED"`.
- **Built-in:** `isBuiltIn`.
- **Other:** anything else.

**Device Pairs:**
- **Headset pair:** the input is the Headset device with `hasInput`, and the output is the Headset device with `hasOutput`. These may be the same id.
- **Built-in pair:** the input is the first device that is `isBuiltIn && hasInput`, and the output is the first that is `isBuiltIn && hasOutput`.

**Switch:**
- If the Current Input is the Headset, the target is the Built-in pair. Otherwise (Built-in or Other) the target is the Headset pair.
- If either half of the target pair is missing, nothing changes and it beeps.
- Otherwise it sets the default input, then the default output.
- If either call throws, it logs the error (`os.Logger`, subsystem = bundle id) and beeps.

**toggleMute:**
- If `state.muted == nil`, it beeps and does nothing else.
- Otherwise it calls `setMuted(current, !muted)`. If that throws, it logs and beeps.

**State refresh:** on init and on every `hardware.onChange`, it re-reads the state, then calls `onStateChange` if the state changed. Its own actions don't update the state directly; the CoreAudio listener round-trip does that.

### 3.3 StatusMenu (AppKit)

`render(_ state: AudioState)` is the **only** method that touches the status item or the menu. `AppDelegate` sets `switcher.onStateChange = statusMenu.render` and calls `render` once at start-up.

**Status Item icon** (template, 18×18 pt, tooltip "Switch Audio"):

| kind | not muted / nil | muted |
|---|---|---|
| headset | `headset` | `headset-muted` |
| builtIn | `laptop` | `laptop-muted` |
| other | SF Symbol `mic` | SF Symbol `mic.slash` |

**Menu** (`autoenablesItems = false`), in order:

| Item | Title | Image | Key equiv. | Action |
|---|---|---|---|---|
| Switch | `Audio-Gerät wechseln` | `switch` | ⇧⌘N | `switchPair()` |
| Mute | `Stummschalten` when unmuted, `Aktivieren` when muted | `mic-muted` when unmuted, `mic` when muted | ⇧⌘M | `toggleMute()`; disabled when `muted == nil` |
| — | separator | | | |
| Info | `Aktuelles Gerät: <inputName>` (disabled) | | | |
| Quit | `Beenden` | | ⌘Q | `NSApp.terminate` |

### 3.4 Hotkeys

```swift
let switchShortcut = KeyboardShortcuts.Shortcut(.n, modifiers: [.command, .shift])
let muteShortcut   = KeyboardShortcuts.Shortcut(.m, modifiers: [.command, .shift])
// Task { for await e in KeyboardShortcuts.events(for: switchShortcut) where e == .keyUp { switcher.switchPair() } }
```

- Use **hard-coded `Shortcut`s with `events(for:)`**. **Never** use `Name(initial:)`: that route stores the shortcut in UserDefaults, and the stored value then overrides the code.
- No Accessibility or Input Monitoring permission is needed, because the package uses Carbon `RegisterEventHotKey`.
- Known and accepted: while the app runs, it swallows ⇧⌘N (Finder New Folder), exactly as the Tauri app does today. Registration failures are silent.

## 4. CoreAudio notes (for CoreAudioHardware)

All calls use `AudioObjectPropertyAddress(mSelector:mScope:mElement:)` with `kAudioObjectPropertyElementMain`; `…ElementMaster` is deprecated. The system object is `AudioObjectID(kAudioObjectSystemObject)`.

| Need | Object | Selector | Scope | Type |
|---|---|---|---|---|
| device ids | system | `kAudioHardwarePropertyDevices` | global | `[AudioDeviceID]`: read the size first, then divide by the element size |
| name | device | `kAudioObjectPropertyName` | global | `CFString`: read into `Unmanaged<CFString>?`, then `takeRetainedValue()` |
| has input / output | device | `kAudioDevicePropertyStreamConfiguration` | input / output | `AudioBufferList`: allocate the byte size, sum `mNumberChannels` via `UnsafeMutableAudioBufferListPointer` |
| built-in | device | `kAudioDevicePropertyTransportType` | global | `UInt32` == `kAudioDeviceTransportTypeBuiltIn` |
| default in / out | system | `kAudioHardwarePropertyDefaultInputDevice` / `…DefaultOutputDevice` | global | `AudioDeviceID` (get and set) |
| mute | device | `kAudioDevicePropertyMute` | **input** | `UInt32` (1 = muted) |

- **Mute support:** mute exists only if the driver publishes it. Check `AudioObjectHasProperty` **and** `AudioObjectIsPropertySettable` before reading. If either fails, `isMuted` returns `nil`. Don't fall back to channel mute, volume 0 or `ProcessInputMute`.
- **Not system output:** don't touch `kAudioHardwarePropertyDefaultSystemOutputDevice`.
- **Listeners:**
  - Use `AudioObjectAddPropertyListenerBlock(objectID, &addr, .main, block)`, with the handler body inside `MainActor.assumeIsolated { … }`.
  - **Store the block value** and pass the same value to `AudioObjectRemovePropertyListenerBlock`. A closure written inline creates a new block each time, so removal silently fails.
  - The handler re-reads state instead of trusting the callback's arguments (they can include addresses you didn't register for), and it tolerates one late call after removal.
- **What to listen to:**
  - (a) the system object, `DefaultInputDevice`
  - (b) `Mute` (input scope) on the **current default input only**, re-targeted whenever (a) fires
  - Default output is **not** observed.
  - If the current input has no mute property, skip (b). Don't fail.
- **Rust behaviour the port must not copy:**
  - aborting start-up when the input has no mute property
  - showing a failed mute read as "unmuted"
  - listing a device that has both directions as input only
  - the mpsc channel and 100 ms polling thread
  - matching built-in devices by localised name

Source notes: `.wayfinder/swift-migration/research/coreaudio-in-swift.md`, which is in git history after the map is deleted.

## 5. Unit tests (`SwitchAudioTests`)

All tests go through `AudioSwitcher` with `FakeAudioHardware` and a counting `beep` closure.

1. Headset is current → `switchPair()` → the default input and output are the Built-in pair.
2. Built-in is current → `switchPair()` → the default input and output are the Headset pair.
3. Other is current → `switchPair()` → the Headset pair.
4. The Headset is missing and Built-in is current → `switchPair()` → no change, and the beep count is 1.
5. `toggleMute()` flips mute on the Current Input.
6. The Current Input has no mute control → `toggleMute()` makes no change, `state.muted == nil`, and the beep count is 1.
7. The fake fires `onChange` after an external change → `onStateChange` receives the new state.

There are no UI tests.

## 6. Repo layout and cutover

- **Layout:** at the repo root, `SwitchAudio.xcodeproj`, `SwitchAudio/` (sources and `Assets.xcassets`) and `SwitchAudioTests/`.
- **Branch:** all the work happens on a **`swift-migration`** branch. Tauri stays untouched until the branch's **final commit**. `main` keeps the working Tauri app until the merge. Don't run both apps at once, because they share the bundle id and the hotkeys.
- **Assets:**
  - `src-tauri/assets/{headset,headset-muted,laptop,laptop-muted,mic,mic-muted,switch}.png` become image sets in `Assets.xcassets` with **Render As: Template**.
  - `src-tauri/icons/icon.png` becomes a single-size 1024 px `AppIcon`.
- **Cutover gate:** both must pass before the final commit.
  1. `xcodebuild … test` is green (all 7 tests).
  2. The **manual parity checklist** passes on the owner's Mac with the Headset connected:
     - [ ] No Dock icon and no window
     - [ ] Headset unmuted and muted icons are correct and tinted correctly in light and dark mode
     - [ ] Built-in unmuted and muted icons are correct, **and muting the built-in mic works** (unverified so far)
     - [ ] Other (e.g. AirPods as input): the `mic` / `mic.slash` icon shows, and Switch goes to the Headset
     - [ ] Switch from the menu and with ⇧⌘N moves input and output together, both ways
     - [ ] Mute from the menu and with ⇧⌘M; the label and icon flip (Stummschalten/Aktivieren)
     - [ ] ⇧⌘N and ⇧⌘M work with the menu **closed** and **open**. With it open, each fires **once**, not twice; see §7
     - [ ] Muting from the headset's own button or from System Settings updates the icon live
     - [ ] Changing the input in System Settings updates the icon and "Aktuelles Gerät" live
     - [ ] With the Headset unplugged, Switch beeps and changes nothing
     - [ ] "Aktuelles Gerät: …" shows the current input name
     - [ ] Beenden quits
- **Final commit** (the cutover):
  - Delete `src/`, `src-tauri/`, `public/`, `dist/`, `node_modules/`, `index.html`, `package.json`, `bun.lock`, `tsconfig.json`, `tsconfig.node.json`, `vite.config.ts` and `.vscode/`.
  - Replace `.gitignore` with a standard Xcode one: `xcuserdata/`, `DerivedData/`, `.build/`, `*.xcuserstate`, `.DS_Store`.
  - In the README, keep the description, the todos, the long-term goals and the research notes. Add a **Build** section (Xcode 26+, macOS 15+, the two `xcodebuild` commands). Remove the done todos "Remove window" and "Remove unused stuff".
- **After the merge:** keep `GLOSSARY.md` and this spec. Delete `.wayfinder/swift-migration/`.

## 7. Known risks to check during the build

- **Built-in mic mute:** whether the MacBook built-in mic publishes `kAudioDevicePropertyMute` is unverified. If it doesn't, the mute item is disabled for Built-in. That is correct behaviour under §3.2, but it would be a visible regression from today.
- **Double fire with the menu open:** the menu items carry ⇧⌘N / ⇧⌘M as key equivalents, and KeyboardShortcuts also handles keys while a menu is open. If one press fires twice, Mute would cancel itself out. **Decided fallback:** keep the key equivalents on the menu items for display, and pause the KeyboardShortcuts listeners from `menuWillOpen` until `menuDidClose` (`NSMenuDelegate` on StatusMenu).
- **Silent hotkey failure:** if another app already holds ⇧⌘N or ⇧⌘M, KeyboardShortcuts drops the registration silently.
