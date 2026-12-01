import AppKit
import CoreAudio
import os

enum InputKind { case headset, builtIn, other }

struct AudioState: Equatable {
  let inputName: String?  // nil if there is no default input
  let kind: InputKind
  let muted: Bool?  // nil = no mute control
}

/// The testable core: decides what Switch and Mute do, and holds the current state.
@MainActor final class AudioSwitcher {
  static let headsetName = "PRO X 2 LIGHTSPEED"

  private let hardware: AudioHardware
  private let beep: () -> Void
  private(set) var state: AudioState
  /// Called after `state` changed. Actions don't set the state directly; the hardware's
  /// change signal (the CoreAudio listener round-trip) does.
  var onStateChange: ((AudioState) -> Void)?

  init(hardware: AudioHardware, beep: @escaping () -> Void = { NSSound.beep() }) {
    self.hardware = hardware
    self.beep = beep
    self.state = Self.readState(from: hardware)
    hardware.onChange { [weak self] in self?.refresh() }
  }

  private func refresh() {
    let newState = Self.readState(from: hardware)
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

  private static func readState(from hardware: AudioHardware) -> AudioState {
    guard let input = hardware.defaultInput() else {
      return AudioState(inputName: nil, kind: .other, muted: nil)
    }
    return AudioState(inputName: input.name, kind: kind(of: input), muted: hardware.isMuted(input.id))
  }

  private static func kind(of device: AudioDevice) -> InputKind {
    if device.name == headsetName { return .headset }
    if device.isBuiltIn { return .builtIn }
    return .other
  }
}
