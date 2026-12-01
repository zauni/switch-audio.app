# CoreAudio from Swift: APIs for the parity features

Research for `.wayfinder/swift-migration/03-coreaudio-in-swift.md`. Target: macOS 15+, Swift 6 strict concurrency, strict parity with `src-tauri/src/audio_helper.rs` and `src-tauri/src/lib.rs`.

**Sources.** The primary source is the macOS 15.5 SDK CoreAudio headers, read from a public mirror of the SDK: [AudioHardware.h][AH], [AudioHardwareBase.h][AHB], [AudioHardwareDeprecated.h][AHD] and AudioToolbox [AudioHardwareService.h][AHS]. Line numbers below refer to those files. The matching Apple docs pages are linked where they exist, but they are thinner than the header comments. For wrapper maintenance I used the GitHub API (repo metadata and releases) and read the wrapper sources.

Claims marked **[unverified]** could not be checked against hardware, because this research ran on Linux. Confirm them on the target MacBook.

---

## TL;DR

- **Wrapper vs raw:** write raw `AudioObject*` calls in one small file of roughly 150 lines. Do not use SimplyCoreAudio: it was [archived on 2024-03-23][SCA], targets Swift 4/5 and has no Swift 6 work. The only maintained alternative is [sbooth/CAAudioHardware][CAAH]. It is active (release 0.9.0 on 2026-11-19), Swift 6 (`swift-tools-version: 6.0`), MIT, and has a well-designed `PropertyObservation`, `observeOnMainActor` and `AsyncThrowingStream` API. But it is pre-1.0, has 23 stars, one maintainer and a transitive dependency (`CoreAudioExtensions`). This app uses five selectors, so that dependency is not worth it. Copy its listener pattern instead (see §4).
- Use `AudioObjectAddPropertyListenerBlock` with `queue: .main`, and run the handler body inside `MainActor.assumeIsolated`. Keep the exact block value you registered, because removal needs that same block.
- Mute uses `kAudioDevicePropertyMute`, scope `kAudioObjectPropertyScopeInput`, element `kAudioObjectPropertyElementMain`, the same as the Rust code. Check `AudioObjectHasProperty` and `AudioObjectIsPropertySettable` before using it.

---

## 0. Primitive calls (all operations use these)

| Purpose | Call | Header |
|---|---|---|
| does property exist | `AudioObjectHasProperty(id, &addr) -> Bool` | [AH] l.211 |
| can set | `AudioObjectIsPropertySettable(id, &addr, &isSettable: DarwinBoolean)` | [AH] l.224 |
| size | `AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)` | [AH] |
| read | `AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value)` | [AH] |
| write | `AudioObjectSetPropertyData(id, &addr, 0, nil, size, &value)` | [AH] |

An address is `AudioObjectPropertyAddress(mSelector:mScope:mElement:)`. `kAudioObjectPropertyElementMain` means "the main element or the entire scope" ([AHB] l.195). `kAudioObjectPropertyElementMaster` is deprecated since macOS 12 ([AHB] l.208). The Rust code mixes `kAudioObjectPropertyElementMain` and the literal `0`, which are the same value. Use the named constant everywhere.

Swift pitfall: when reading a `CFString` property, read into `Unmanaged<CFString>?` and call `takeRetainedValue()`. The header says the caller releases it ([AHB] l.280). Passing `&cfStringVar` directly triggers Swift's "forming UnsafeMutableRawPointer to a variable of type CFString" warning or undefined behavior.

## 1. List devices: name, direction, transport type

| Field | Object, selector, scope, element | Type |
|---|---|---|
| all device IDs | system object (`AudioObjectID(kAudioObjectSystemObject)`), `kAudioHardwarePropertyDevices` ('dev#', [AH] l.471/608), global, main | `[AudioDeviceID]`; get the size first and divide by `MemoryLayout<AudioDeviceID>.size` |
| name | device, `kAudioObjectPropertyName` ('lnam', [AHB] l.280), global, main | `CFString` |
| has input / has output | device, `kAudioDevicePropertyStreamConfiguration` ('slay', [AH] l.966), scope input or output, main | `AudioBufferList` (variable size: allocate the byte size, then sum `mNumberChannels` via `UnsafeMutableAudioBufferListPointer`) |
| transport | device, `kAudioDevicePropertyTransportType` ('tran', [AHB] l.658), global, main | `UInt32`; compare to `kAudioDeviceTransportTypeBuiltIn` ('bltn', [AHB] l.565/610) |
| stable ID (optional) | device, `kAudioDevicePropertyDeviceUID` ('uid ', [AHB] l.734) | `CFString` |

What the Rust code does: coreaudio-rs [`macos_helpers.rs`][CARS] reads the name via `kAudioDevicePropertyDeviceNameCFString`. That is a deprecated alias for `kAudioObjectPropertyName` ([AHD] l.674). It decides direction via `get_audio_device_supports_scope`, which uses StreamConfiguration with a wildcard element and checks for any buffer with channels > 0.

**Parity pitfall:** `create_device` tests the **input scope only**. A device with both input and output channels is reported as `Input` and never as `Output`. Strict parity means "has input channels ⇒ input, else output". If one device ID can carry both directions, the frontend lookup by `deviceType == "output"` cannot find it. Keep that behavior and note it, or deliberately emit two entries.

**Transport type:** the Rust app does not use transport type today. `src/audio-helper.ts` matches the hard-coded names `"MacBook Pro-Mikrofon"`, `"MacBook Pro-Lautsprecher"` and `"PRO X 2 LIGHTSPEED"`. Name matching depends on the system language. `transportType == kAudioDeviceTransportTypeBuiltIn` is the robust way to find the built-in mic and speakers. Other values include USB ('usb '), Bluetooth ('blue'), Aggregate ('grup') and Virtual ('virt') ([AHB] l.562-613).

## 2. Get/set default input and output

- Selectors: `kAudioHardwarePropertyDefaultInputDevice` ('dIn ', [AH] l.474/609) and `kAudioHardwarePropertyDefaultOutputDevice` ([AH] l.476), on the system object, global scope, main element. The value is an `AudioDeviceID` (`UInt32`).
- Get with `AudioObjectGetPropertyData`. Set with `AudioObjectSetPropertyData` and size `MemoryLayout<AudioDeviceID>.size`. This is exactly what `set_current_device` and `get_default_device_id` do in Rust.
- Don't confuse output with `kAudioHardwarePropertyDefaultSystemOutputDevice`, which is used for alert sounds ([AH] l.478). The Rust code doesn't touch it, so parity means leaving it alone.
- Optional: check `kAudioDevicePropertyDeviceCanBeDefaultDevice` ('dflt', [AHB] l.741) before setting. Not needed for parity.

Docs: [kAudioHardwarePropertyDefaultInputDevice][D-DIN], [AudioObjectSetPropertyData][D-SET].

## 3. Read and set mute on the input device

- Address: `kAudioDevicePropertyMute` ('mute', [AH] l.1064/1299), `kAudioObjectPropertyScopeInput`, `kAudioObjectPropertyElementMain`. The value is `UInt32` (1 = muted). The header says it is "implemented by an AudioControl object that is a subclass of AudioMuteControl" ([AH] l.1064-1067). In other words, it **only exists if the driver publishes a mute control**. That is not guaranteed for every device.
- Element: the main element controls the whole scope ([AHB] l.195). Some devices publish mute only on per-channel elements (1…n) and not on main. Per-channel mute is not part of parity. If the main element is missing, the device "has no mute".
- **Does the MacBook built-in mic support it?** **[unverified]** The Rust app mutes "MacBook Pro-Mikrofon" with main element and input scope. The README describes muting as a working feature, which suggests the built-in mic exposes it on the user's machine. Apple documents no per-model guarantee. Probe it with `AudioObjectHasProperty` and `AudioObjectIsPropertySettable` and log the result on first run.
- Fallbacks if the property is missing. None of these is in the Rust code, so they are not parity:
  1. Per-channel `kAudioDevicePropertyMute` on elements 1…`channelCount`.
  2. `kAudioDevicePropertyVolumeScalar` ('volm', [AH] l.1292) set to 0 and later restored. This changes the user's input level, so it is risky.
  3. `kAudioHardwarePropertyProcessInputMute` ('pmin', [AH] l.547/625). This mutes input **for this process only**, so it is useless for a system-wide mute toggle. Don't use it.
  - AudioToolbox `AudioHardwareService` has only `VirtualMainVolume` and `VirtualMainBalance` and no virtual mute ([AHS] l.49-74), so it offers no mute fallback.

Pitfalls in the Rust code:
- `is_muted` swallows every error and returns `false`. A device without mute shows as "unmuted", and toggling then fails with `Err`. For parity, keep "unsupported ⇒ shown unmuted, toggle errors". Better is to hide or disable the mute item.
- The data-size check (`data_size == 0` ⇒ error) is effectively a `HasProperty` check. Use `AudioObjectHasProperty` in Swift.
- `lib.rs` `setup` calls `mute_listener.register()?`. If the **startup default input has no mute property**, the listener fails to register and the whole app setup aborts. The Swift port should check `HasProperty` and skip the mute listener instead of failing.

## 4. Observe default-input and mute changes

### Block vs C callback

| | `AudioObjectAddPropertyListener` (C proc, used by Rust) | `AudioObjectAddPropertyListenerBlock` (use this) |
|---|---|---|
| signature | `(AudioObjectID, UInt32, UnsafePointer<AudioObjectPropertyAddress>, UnsafeMutableRawPointer?) -> OSStatus` ([AH] l.139) | `(UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void` ([AH] l.162) |
| context | `void*` client data (Rust passes the raw `self` pointer) | captured by the closure |
| thread | the HAL notification thread or run loop. `kAudioHardwarePropertyRunLoop` docs: since 10.6 it is "the process's run loop (as defined by CFRunLoopGetMain())", and setting NULL gives a HAL-owned thread ([AHD] l.193-202). The property is deprecated, so don't rely on it. | **the dispatch queue you pass**. Calls are asynchronous, except IO-context properties (IsRunning, ProcessorOverload), which are synchronous. A `nil` queue means the block is invoked directly on a HAL thread ([AH] l.382-389). |
| removal key | (object, address, proc, clientData) | (object, address, **same queue**, **same block**) ([AH] l.403-421) |
| retention | none: the client data must outlive the registration. Rust keeps it alive with `Box` plus state. | the HAL `Block_copy`s the block and retains the queue until removal ([AH] l.387-393) |

Swift 6 cannot express the C proc's `void*` context safely without `Unmanaged`, so use the block API.

### Header facts that matter

- A listener can fire with **several addresses, including ones you did not register for** ([AH] l.120-126 and l.149-154). Don't trust the payload. Re-read the property you care about, as the Rust callbacks already do.
- `kAudioObjectPropertyControlList` changes invalidate cached control IDs ([AHB] l.700). Irrelevant here, because the app works on device IDs.

### Swift 6 idiom (the pattern CAAudioHardware uses, written inline)

```swift
@MainActor final class PropertyListener {
    private let objectID: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock   // keep the SAME block value for removal

    init?(_ objectID: AudioObjectID, _ address: AudioObjectPropertyAddress,
          onChange: @escaping @MainActor () -> Void) {
        self.objectID = objectID; self.address = address
        block = { _, _ in MainActor.assumeIsolated { onChange() } }  // queue is .main, so this holds
        guard AudioObjectAddPropertyListenerBlock(objectID, &self.address, .main, block) == noErr else { return nil }
    }
    func remove() { AudioObjectRemovePropertyListenerBlock(objectID, &address, .main, block) }
}
```

- **Removal pitfall:** a Swift closure passed inline is bridged to a **new** block object on every call, so removal with an inline closure silently fails. Store the block as `AudioObjectPropertyListenerBlock` and pass that stored value to both calls. CAAudioHardware's [`PropertyObservation.swift`][CAAH-PO] does the same: it stores `block` and `queue` and removes in `invalidate()` and `deinit`.
- `queue: .main` together with `MainActor.assumeIsolated` is the simplest correct bridge. The main queue is the MainActor's executor, so `assumeIsolated` holds, and the menu bar UI is MainActor anyway. CAAudioHardware's `observeOnMainActor` uses the same approach.
- AsyncStream alternative: register on a private serial queue and `continuation.yield(...)` (the continuation is `Sendable`). Call `remove()` in `continuation.onTermination`. CAAudioHardware's `values(of:)` follows this pattern ([CAAH-AO] l.117-160). It only pays off if a non-UI consumer exists. For parity, plain MainActor callbacks are enough.
- `deinit` of a `@MainActor` class is nonisolated unless you use isolated deinit (SE-0371, Swift 6.2). Call `remove()` explicitly when re-targeting. CoreAudio calls are thread-safe, so a nonisolated `deinit` that captures the stored `block` also works.
- **Late delivery [inference]:** delivery is asynchronous, so a block queued just before `remove()` can still run once afterwards. The handler should re-read the current default input and not assume the device it was registered for.

### Parity wiring (from `lib.rs`)

1. One listener on the system object for `kAudioHardwarePropertyDefaultInputDevice` (global, main). Default **output** changes are **not** observed today.
2. One mute listener on the **current default input only**: `kAudioDevicePropertyMute`, input scope, main element. Commit `c36eb7d` changed this from "all input devices" to "current only".
3. When the default input changes: remove the old mute listener, add a new one on the new device, then emit "input-device-changed" with the new device state. A mute change emits the device's full state, including `isMuted`.

### Rust workarounds and pitfalls the Swift port removes

- The `mpsc` channel plus a 100 ms `recv_timeout` polling thread exists only to move events from the HAL callback thread into Tauri. `queue: .main` replaces it.
- `Box`ing the listeners and storing them in `Mutex` state keeps the raw `self` client-data pointer stable. Unregistering in `Drop` guards against use-after-free. The block API removes this whole class of bug.
- `.unwrap()` on `send` inside an `extern "C-unwind"` callback can panic across FFI. Swift has no equivalent of this.
- Commit `81752d8` replaced polling with a listener, and `c36eb7d` limited mute listening to the current device. Keep both behaviors.

## 5. Wrapper survey

| Library | Status | Swift 6 | Verdict |
|---|---|---|---|
| [rnine/SimplyCoreAudio][SCA] | **archived 2024-03-23**, last push 2024-02-25 | no (README lists Swift 4.0+/Xcode 12) | don't use |
| rnine/AMCoreAudio | predecessor of SimplyCoreAudio; the GitHub API returned no metadata | no | don't use |
| [sbooth/CAAudioHardware][CAAH] | active (pushed 2026-11-24; 0.8.0 2026-11-12, 0.9.0 2026-11-19), MIT, 23★ | yes: tools 6.0, `@Sendable` and `@MainActor` handler types, `@unchecked Sendable` objects, `AsyncThrowingStream` | well designed but pre-1.0 with a single maintainer and an extra dependency. Use it as a **reference, not a dependency**. |

Recommendation: write raw calls in one `CoreAudio.swift`. The app needs about 7 selectors, `HasProperty`, `IsPropertySettable`, and two listener sites, all covered by the header facts above.

---

[AH]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/CoreAudio.framework/Versions/A/Headers/AudioHardware.h
[AHB]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/CoreAudio.framework/Versions/A/Headers/AudioHardwareBase.h
[AHD]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/CoreAudio.framework/Versions/A/Headers/AudioHardwareDeprecated.h
[AHS]: https://github.com/alexey-lysiuk/macos-sdk/blob/main/MacOSX15.5.sdk/System/Library/Frameworks/AudioToolbox.framework/Versions/A/Headers/AudioHardwareService.h
[D-DIN]: https://developer.apple.com/documentation/coreaudio/kaudiohardwarepropertydefaultinputdevice
[D-SET]: https://developer.apple.com/documentation/coreaudio/audioobjectsetpropertydata(_:_:_:_:_:_:)
[SCA]: https://github.com/rnine/SimplyCoreAudio
[CAAH]: https://github.com/sbooth/CAAudioHardware
[CAAH-PO]: https://github.com/sbooth/CAAudioHardware/blob/main/Sources/CAAudioHardware/PropertyObservation.swift
[CAAH-AO]: https://github.com/sbooth/CAAudioHardware/blob/main/Sources/CAAudioHardware/AudioObject.swift
[CARS]: https://github.com/RustAudio/coreaudio-rs/blob/master/src/audio_unit/macos_helpers.rs

Apple docs for the listener API: [AudioObjectAddPropertyListenerBlock](https://developer.apple.com/documentation/coreaudio/audioobjectaddpropertylistenerblock(_:_:_:_:)), [AudioObjectRemovePropertyListenerBlock](https://developer.apple.com/documentation/coreaudio/audioobjectremovepropertylistenerblock(_:_:_:_:)), [kAudioDevicePropertyMute](https://developer.apple.com/documentation/coreaudio/kaudiodevicepropertymute), [kAudioDeviceTransportTypeBuiltIn](https://developer.apple.com/documentation/coreaudio/kaudiodevicetransporttypebuiltin).
