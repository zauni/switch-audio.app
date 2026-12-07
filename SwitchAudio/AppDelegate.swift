import AppKit

/// Composition root: wires the core to CoreAudio, the Status Item and the hotkeys.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  private var switcher: AudioSwitcher?
  private var statusMenu: StatusMenu?
  private var hotkeys: Hotkeys?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // The unit tests use this app as their host. Don't touch CoreAudio or grab hotkeys then.
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

    let switcher = AudioSwitcher(hardware: CoreAudioHardware(), battery: LightspeedBattery())
    let statusMenu = StatusMenu(switcher: switcher)
    switcher.onStateChange = { [weak statusMenu] in statusMenu?.render($0) }
    statusMenu.render(switcher.state)

    // The menu items handle ⇧⌘N / ⇧⌘M themselves while the menu is open.
    let hotkeys = Hotkeys(switcher: switcher)
    statusMenu.onMenuOpenChange = { [weak hotkeys] isOpen in hotkeys?.isPaused = isOpen }

    self.switcher = switcher
    self.statusMenu = statusMenu
    self.hotkeys = hotkeys
  }
}
