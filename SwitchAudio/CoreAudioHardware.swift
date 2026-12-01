import CoreAudio
import os

/// The real `AudioHardware` adapter: raw `AudioObject*` calls, no wrapper.
///
/// Listens to the system's default input and to the mute of the **current** default input only.
/// The mute listener is moved to the new device whenever the default input changes.
@MainActor final class CoreAudioHardware: AudioHardware {
  struct OSStatusError: Error, CustomStringConvertible {
    let operation: String
    let status: OSStatus
    var description: String { "\(operation) failed with OSStatus \(status)" }
  }

  private static let system = AudioObjectID(kAudioObjectSystemObject)
  private static let defaultInputAddress = address(kAudioHardwarePropertyDefaultInputDevice)
  private static let muteAddress = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)

  private var handlers: [@MainActor () -> Void] = []
  private var defaultInputListener: PropertyListener?
  private var muteListener: PropertyListener?

  init() {
    defaultInputListener = PropertyListener(Self.system, Self.defaultInputAddress) { [weak self] in
      self?.retargetMuteListener()
      self?.notify()
    }
    retargetMuteListener()
  }

  // MARK: AudioHardware

  func devices() -> [AudioDevice] {
    var addr = Self.address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(Self.system, &addr, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(Self.system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.compactMap { device($0) }
  }

  func defaultInput() -> AudioDevice? {
    currentDefaultInputID().flatMap { device($0) }
  }

  func setDefault(_ id: AudioDeviceID, for direction: Direction) throws {
    var addr = Self.address(
      direction == .input
        ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
    var value = id
    let status = AudioObjectSetPropertyData(
      Self.system, &addr, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &value)
    guard status == noErr else { throw OSStatusError(operation: "set default \(direction)", status: status) }
  }

  func isMuted(_ id: AudioDeviceID) -> Bool? {
    guard hasSettableMute(id) else { return nil }
    var addr = Self.muteAddress
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
    return value != 0
  }

  func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws {
    var addr = Self.muteAddress
    var value: UInt32 = muted ? 1 : 0
    let status = AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    guard status == noErr else { throw OSStatusError(operation: "set mute", status: status) }
  }

  func onChange(_ handler: @escaping @MainActor () -> Void) {
    handlers.append(handler)
  }

  // MARK: Listening

  private func notify() {
    handlers.forEach { $0() }
  }

  /// Moves the mute listener to the current default input. Skips it if that device has no mute.
  private func retargetMuteListener() {
    muteListener?.remove()
    muteListener = nil
    guard let id = currentDefaultInputID(), hasSettableMute(id) else { return }
    muteListener = PropertyListener(id, Self.muteAddress) { [weak self] in self?.notify() }
  }

  // MARK: Reading devices

  private func currentDefaultInputID() -> AudioDeviceID? {
    var addr = Self.defaultInputAddress
    var id = AudioDeviceID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(Self.system, &addr, 0, nil, &size, &id) == noErr,
      id != kAudioObjectUnknown
    else { return nil }
    return id
  }

  private func device(_ id: AudioDeviceID) -> AudioDevice? {
    guard let name = name(of: id) else { return nil }
    return AudioDevice(
      id: id,
      name: name,
      isBuiltIn: transportType(of: id) == kAudioDeviceTransportTypeBuiltIn,
      hasInput: channelCount(of: id, scope: kAudioObjectPropertyScopeInput) > 0,
      hasOutput: channelCount(of: id, scope: kAudioObjectPropertyScopeOutput) > 0)
  }

  private func name(of id: AudioDeviceID) -> String? {
    var addr = Self.address(kAudioObjectPropertyName)
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr,
      let name
    else { return nil }
    return name.takeRetainedValue() as String
  }

  private func transportType(of id: AudioDeviceID) -> UInt32? {
    var addr = Self.address(kAudioDevicePropertyTransportType)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
    return value
  }

  private func channelCount(of id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
    var addr = Self.address(kAudioDevicePropertyStreamConfiguration, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(
      byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
  }

  /// Mute exists only if the driver publishes it on the main element of the input scope.
  private func hasSettableMute(_ id: AudioDeviceID) -> Bool {
    var addr = Self.muteAddress
    guard AudioObjectHasProperty(id, &addr) else { return false }
    var settable: DarwinBoolean = false
    return AudioObjectIsPropertySettable(id, &addr, &settable) == noErr && settable.boolValue
  }

  private static func address(
    _ selector: AudioObjectPropertySelector,
    _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }
}

/// One CoreAudio property listener delivered on the main queue.
///
/// Keeps the exact block value it registered: removal needs that same block, and a closure
/// written inline would be bridged to a new block each time, so removal would silently fail.
/// The handler must re-read state, because a late call can still arrive after `remove()`.
@MainActor private final class PropertyListener {
  private let objectID: AudioObjectID
  private var address: AudioObjectPropertyAddress
  private let block: AudioObjectPropertyListenerBlock

  init?(_ objectID: AudioObjectID, _ address: AudioObjectPropertyAddress, onChange: @escaping @MainActor () -> Void) {
    self.objectID = objectID
    self.address = address
    self.block = { _, _ in MainActor.assumeIsolated { onChange() } }
    guard AudioObjectAddPropertyListenerBlock(objectID, &self.address, .main, block) == noErr else {
      Logger.audio.error("Could not add listener for \(address.mSelector) on \(objectID)")
      return nil
    }
  }

  func remove() {
    AudioObjectRemovePropertyListenerBlock(objectID, &address, .main, block)
  }
}
