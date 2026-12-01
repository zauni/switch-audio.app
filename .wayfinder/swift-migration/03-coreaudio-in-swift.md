---
title: CoreAudio from Swift — APIs for the parity features
labels: [wayfinder:research]
status: closed
assignee:
blocked_by: []
---

## Question

What are the exact CoreAudio APIs and Swift idioms (macOS 15+, Swift 6) for each parity operation? Is there a well-maintained Swift wrapper (e.g. SimplyCoreAudio or similar) worth using instead of raw `AudioObject*` calls?

Operations:
- list devices with name, input/output direction, and transport type (to detect built-in)
- get/set the default input and default output device
- read/set mute on an input device. Which scope/element is needed, and does the MacBook built-in mic support it? The current Rust code is in `src-tauri/src/audio_helper.rs`.
- observe default-input changes and mute changes (`AudioObjectAddPropertyListenerBlock` vs the C callback). On which queue do callbacks arrive, and how do they fit Swift 6 strict concurrency?

Record any pitfall the Rust code worked around.

## Resolution

Call the **raw `AudioObject*` APIs** from one small Swift file of about 150 lines. Don't use a wrapper: SimplyCoreAudio is archived and CAAudioHardware is pre-1.0 with a single maintainer, so it's useful only as a reference.
- **Devices:** `kAudioHardwarePropertyDevices`. For each device, read `kAudioObjectPropertyName`, the direction from `kAudioDevicePropertyStreamConfiguration` for each scope, and `kAudioDevicePropertyTransportType` (built-in is `'bltn'`).
- **Defaults:** `kAudioHardwarePropertyDefaultInputDevice` and `kAudioHardwarePropertyDefaultOutputDevice` on the system object.
- **Mute:** `kAudioDevicePropertyMute` with input scope and the main element. Check `AudioObjectHasProperty` and `IsPropertySettable` first, because not every driver provides it.
- **Listeners:** `AudioObjectAddPropertyListenerBlock` on `.main`, with the handler wrapped in `MainActor.assumeIsolated`. Keep a reference to the exact block so it can be removed later. Re-read the property inside the handler instead of trusting the callback's arguments.

Rust pitfalls the port must not copy:
- Startup aborts when the default input has no mute property.
- A failed mute read is shown as "unmuted".
- A device with both input and output is listed only as input.
- Only changes to the default input are observed, not the default output.
- The 100 ms polling thread is unnecessary once callbacks run on `.main`.

Unverified: whether the MacBook's built-in mic supports `kAudioDevicePropertyMute`. Nothing was tested on hardware.

Findings: [research/coreaudio-in-swift.md](research/coreaudio-in-swift.md)
