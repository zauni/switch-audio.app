import AppKit
import CoreAudio
import os

enum InputKind { case headset, builtIn, other }

struct AudioState: Equatable {
  let inputName: String?  // nil if there is no default input
  let kind: InputKind
  let muted: Bool?  // nil = no mute control
  let batteryLevel: Int?  // the Headset's, in percent; nil = unknown
}

/// The testable core: decides what Switch and Mute do, and holds the current state
/// (Current Input, its mute, and the Headset's Battery Level).
@MainActor final class AudioSwitcher {
  static let headsetName = "PRO X 2 LIGHTSPEED"

  private let hardware: AudioHardware
  private let battery: HeadsetBattery
  private let beep: () -> Void
  private(set) var state: AudioState
  /// Called after `state` changed. Actions don't set the state directly; the hardware's
  /// change signal (the CoreAudio listener round-trip) does.
  var onStateChange: ((AudioState) -> Void)?

  init(
    hardware: AudioHardware, battery: HeadsetBattery, beep: @escaping () -> Void = { NSSound.beep() }
  ) {
    self.hardware = hardware
    self.battery = battery
    self.beep = beep
    self.state = Self.readState(from: hardware, battery: battery)
    hardware.onChange { [weak self] in self?.refresh() }
    battery.onChange { [weak self] in self?.refresh() }
  }

  /// Asks the Headset for a fresh Battery Level (called when the menu opens). The new level
  /// arrives later through the battery's change signal.
  func refreshBattery() {
    battery.refresh()
  }

  private func refresh() {
    let newState = Self.readState(from: hardware, battery: battery)
    guard newState != state else { return }
    state = newState
    onStateChange?(newState)
  }

  /// Makes the other Device Pair the default for input and output.
  func switchPair() {
    let currentKind = hardware.defaultInput().map { Self.kind(of: $0) }
    let targetKind: InputKind = currentKind == .headset ? .builtIn : .headset
    let devices = hardware.devices().filter { Self.kind(of: $0) == targetKind }
    guard let input = devices.first(where: \.hasInput),
      let output = devices.first(where: \.hasOutput)
    else {
      beep()
      return
    }
    do {
      try hardware.setDefault(input.id, for: .input)
      try hardware.setDefault(output.id, for: .output)
    } catch {
      fail("Switch failed: \(error)")
    }
  }

  /// Toggles the mute of the Current Input device itself.
  func toggleMute() {
    // Read device and mute together, so a not-yet-delivered input change can't mix them up.
    guard let input = hardware.defaultInput(), let muted = hardware.isMuted(input.id) else {
      beep()
      return
    }
    do {
      try hardware.setMuted(input.id, !muted)
    } catch {
      fail("Mute failed: \(error)")
    }
  }

  private func fail(_ message: String) {
    Logger.audio.error("\(message, privacy: .public)")
    beep()
  }

  private static func readState(from hardware: AudioHardware, battery: HeadsetBattery) -> AudioState {
    guard let input = hardware.defaultInput() else {
      return AudioState(inputName: nil, kind: .other, muted: nil, batteryLevel: battery.level)
    }
    return AudioState(
      inputName: input.name, kind: kind(of: input), muted: hardware.isMuted(input.id),
      batteryLevel: battery.level)
  }

  private static func kind(of device: AudioDevice) -> InputKind {
    if device.name == headsetName { return .headset }
    if device.isBuiltIn { return .builtIn }
    return .other
  }
}
