import AppKit

/// The Status Item and its menu. `render(_:)` is the only method that changes what they show.
@MainActor final class StatusMenu: NSObject {
  private let switcher: AudioSwitcher
  private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let switchItem = NSMenuItem(
    title: "Audio-Gerät wechseln", action: #selector(StatusMenu.switchPair), keyEquivalent: "n")
  private let muteItem = NSMenuItem(title: "", action: #selector(StatusMenu.toggleMute), keyEquivalent: "m")
  private let infoItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

  init(switcher: AudioSwitcher) {
    self.switcher = switcher
    super.init()

    switchItem.keyEquivalentModifierMask = [.command, .shift]
    switchItem.image = Self.icon("switch")
    switchItem.target = self
    muteItem.keyEquivalentModifierMask = [.command, .shift]
    muteItem.target = self
    infoItem.isEnabled = false
    let quitItem = NSMenuItem(
      title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.items = [switchItem, muteItem, .separator(), infoItem, quitItem]
    menu.delegate = self
    statusItem.menu = menu
    statusItem.button?.toolTip = "Switch Audio"
  }

  /// Called with `true` when the menu opens and `false` when it closes.
  var onMenuOpenChange: ((Bool) -> Void)?

  func render(_ state: AudioState) {
    let muted = state.muted == true
    statusItem.button?.image = Self.statusIcon(kind: state.kind, muted: muted)
    muteItem.title = muted ? "Aktivieren" : "Stummschalten"
    muteItem.image = Self.icon(muted ? "mic" : "mic-muted")
    muteItem.isEnabled = state.muted != nil
    infoItem.title = "Aktuelles Gerät: \(state.inputName ?? "")"
  }

  @objc private func switchPair() { switcher.switchPair() }
  @objc private func toggleMute() { switcher.toggleMute() }

  private static func statusIcon(kind: InputKind, muted: Bool) -> NSImage? {
    switch kind {
    case .headset: icon(muted ? "headset-muted" : "headset")
    case .builtIn: icon(muted ? "laptop-muted" : "laptop")
    case .other:
      NSImage(systemSymbolName: muted ? "mic.slash" : "mic", accessibilityDescription: nil)
    }
  }

  /// An asset catalog image (template rendering) at the 18×18 pt menu bar size.
  private static func icon(_ name: String) -> NSImage? {
    guard let image = NSImage(named: name)?.copy() as? NSImage else { return nil }
    image.size = NSSize(width: 18, height: 18)
    image.isTemplate = true
    return image
  }
}

extension StatusMenu: NSMenuDelegate {
  func menuWillOpen(_ menu: NSMenu) { onMenuOpenChange?(true) }
  func menuDidClose(_ menu: NSMenu) { onMenuOpenChange?(false) }
}
