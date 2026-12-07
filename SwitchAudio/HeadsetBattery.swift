/// The seam between the core and the Headset's battery. `LightspeedBattery` is the real adapter,
/// `FakeHeadsetBattery` (test target) the in-memory one.
///
/// The adapter decides on its own when to ask the Headset (start, receiver plugged in, Headset
/// switched on, wake, a periodic poll); the core only reads `level`.
@MainActor protocol HeadsetBattery {
  /// The Battery Level in percent, `nil` = unknown (Bluetooth, Headset off, receiver unplugged,
  /// no reply).
  var level: Int? { get }
  /// Ask the Headset for its level now (used when the menu opens).
  func refresh()
  /// One coarse "the level changed, re-read" signal.
  func onChange(_ handler: @escaping @MainActor () -> Void)
}
