@testable import SwitchAudio

/// In-memory `HeadsetBattery`. Set `level`, then `fireChange()` to simulate a reading.
@MainActor final class FakeHeadsetBattery: HeadsetBattery {
  var level: Int?
  private(set) var refreshCount = 0
  private var handlers: [@MainActor () -> Void] = []

  init(level: Int? = nil) { self.level = level }

  func refresh() { refreshCount += 1 }

  func onChange(_ handler: @escaping @MainActor () -> Void) { handlers.append(handler) }

  func fireChange() { handlers.forEach { $0() } }
}
