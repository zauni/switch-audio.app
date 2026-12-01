import CoreAudio

enum Direction { case input, output }

struct AudioDevice: Equatable {
  let id: AudioDeviceID
  let name: String
  let isBuiltIn: Bool  // transport type == kAudioDeviceTransportTypeBuiltIn
  let hasInput: Bool  // StreamConfiguration, input scope, > 0 channels
  let hasOutput: Bool  // StreamConfiguration, output scope, > 0 channels
}

/// The seam between the core and CoreAudio. `CoreAudioHardware` is the real adapter,
/// `FakeAudioHardware` (test target) the in-memory one.
@MainActor protocol AudioHardware {
  func devices() -> [AudioDevice]
  func defaultInput() -> AudioDevice?
  func setDefault(_ id: AudioDeviceID, for direction: Direction) throws
  /// `nil` = the device has no settable mute control.
  func isMuted(_ id: AudioDeviceID) -> Bool?
  func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws
  /// One coarse "something changed, re-read" signal: fires when the default input changes
  /// or when the Current Input's mute changes.
  func onChange(_ handler: @escaping @MainActor () -> Void)
}
