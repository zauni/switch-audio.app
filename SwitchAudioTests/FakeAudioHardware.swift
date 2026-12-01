import CoreAudio

@testable import SwitchAudio

/// In-memory `AudioHardware`. Mute state is only tracked for devices listed in `mutable`.
@MainActor final class FakeAudioHardware: AudioHardware {
  struct Failure: Error {}

  var all: [AudioDevice]
  var defaultInputID: AudioDeviceID?
  var defaultOutputID: AudioDeviceID?
  var mutes: [AudioDeviceID: Bool]
  private var handlers: [@MainActor () -> Void] = []

  init(
    devices: [AudioDevice], input: AudioDeviceID?, output: AudioDeviceID? = nil,
    mutes: [AudioDeviceID: Bool] = [:]
  ) {
    self.all = devices
    self.defaultInputID = input
    self.defaultOutputID = output
    self.mutes = mutes
  }

  func devices() -> [AudioDevice] { all }

  func defaultInput() -> AudioDevice? { all.first { $0.id == defaultInputID } }

  func setDefault(_ id: AudioDeviceID, for direction: Direction) throws {
    guard all.contains(where: { $0.id == id }) else { throw Failure() }
    switch direction {
    case .input: defaultInputID = id
    case .output: defaultOutputID = id
    }
  }

  func isMuted(_ id: AudioDeviceID) -> Bool? { mutes[id] }

  func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws {
    guard mutes[id] != nil else { throw Failure() }
    mutes[id] = muted
  }

  func onChange(_ handler: @escaping @MainActor () -> Void) { handlers.append(handler) }

  /// Simulates the CoreAudio listener round-trip.
  func fireChange() { handlers.forEach { $0() } }
}

extension AudioDevice {
  static let headset = AudioDevice(
    id: 10, name: "PRO X 2 LIGHTSPEED", isBuiltIn: false, hasInput: true, hasOutput: true)
  static let builtInMic = AudioDevice(
    id: 20, name: "MacBook Pro-Mikrofon", isBuiltIn: true, hasInput: true, hasOutput: false)
  static let builtInSpeakers = AudioDevice(
    id: 21, name: "MacBook Pro-Lautsprecher", isBuiltIn: true, hasInput: false, hasOutput: true)
  static let airPods = AudioDevice(
    id: 30, name: "AirPods", isBuiltIn: false, hasInput: true, hasOutput: true)
}
