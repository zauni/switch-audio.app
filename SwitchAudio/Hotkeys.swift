import KeyboardShortcuts

/// Global hotkeys ⇧⌘N (Switch) and ⇧⌘M (Mute).
///
/// Uses hard-coded shortcuts with `events(for:)`. Never `Name(initial:)`: that stores the shortcut
/// in UserDefaults, and the stored value then overrides the code. Registration failures are silent.
@MainActor final class Hotkeys {
  static let switchShortcut = KeyboardShortcuts.Shortcut(.n, modifiers: [.command, .shift])
  static let muteShortcut = KeyboardShortcuts.Shortcut(.m, modifiers: [.command, .shift])

  /// The listening tasks run for the app's lifetime; the hotkeys stay registered while they run.
  private let tasks: [Task<Void, Never>]

  init(switcher: AudioSwitcher) {
    tasks = [
      Self.listen(to: Self.switchShortcut) { switcher.switchPair() },
      Self.listen(to: Self.muteShortcut) { switcher.toggleMute() },
    ]
  }

  private static func listen(
    to shortcut: KeyboardShortcuts.Shortcut, action: @escaping @MainActor () -> Void
  ) -> Task<Void, Never> {
    Task {
      for await event in KeyboardShortcuts.events(for: shortcut) where event == .keyUp {
        action()
      }
    }
  }
}
