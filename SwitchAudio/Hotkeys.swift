import KeyboardShortcuts

/// Global hotkeys ⇧⌘N (Switch) and ⇧⌘M (Mute).
///
/// Uses hard-coded shortcuts with `events(for:)`. Never `Name(initial:)`: that stores the shortcut
/// in UserDefaults, and the stored value then overrides the code. Registration failures are silent.
@MainActor final class Hotkeys {
  static let switchShortcut = KeyboardShortcuts.Shortcut(.n, modifiers: [.command, .shift])
  static let muteShortcut = KeyboardShortcuts.Shortcut(.m, modifiers: [.command, .shift])

  /// While `true`, presses are ignored. Set while the Status Item menu is open: its items carry the
  /// same key equivalents, and KeyboardShortcuts also sees the keys then, so each press would fire
  /// twice (and Mute would cancel itself out).
  ///
  /// A press counts only if its key-down arrived while not paused. The menu item fires on key-down
  /// and closes the menu, which unpauses us before the key-up arrives; that key-up must not fire.
  var isPaused = false

  /// The listening tasks run for the app's lifetime; the hotkeys stay registered while they run.
  private var tasks: [Task<Void, Never>] = []

  init(switcher: AudioSwitcher) {
    tasks = [
      listen(to: Self.switchShortcut) { switcher.switchPair() },
      listen(to: Self.muteShortcut) { switcher.toggleMute() },
    ]
  }

  private func listen(
    to shortcut: KeyboardShortcuts.Shortcut, action: @escaping @MainActor () -> Void
  ) -> Task<Void, Never> {
    Task { [weak self] in
      var pressStartedUnpaused = false
      for await event in KeyboardShortcuts.events(for: shortcut) {
        guard let self else { return }
        switch event {
        case .keyDown:
          pressStartedUnpaused = !self.isPaused
        case .keyUp:
          if pressStartedUnpaused && !self.isPaused { action() }
          pressStartedUnpaused = false
        }
      }
    }
  }
}
