// PROTOTYPE — throwaway. Variant A: AppKit NSStatusItem + NSMenu.
// Run from the repo root:  swift .wayfinder/swift-migration/prototypes/status-item/PROTOTYPE-appkit.swift
// Fake state only (no CoreAudio). Every 10 s an "external" mute toggle simulates a CoreAudio listener.
import AppKit

let assets = URL(fileURLWithPath: "src-tauri/assets")

func icon(_ name: String) -> NSImage {
  let img = NSImage(contentsOf: assets.appendingPathComponent("\(name).png"))!
  img.size = NSSize(width: 18, height: 18)
  img.isTemplate = true
  return img
}

final class StatusController: NSObject {
  let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let muteItem = NSMenuItem(title: "", action: #selector(toggleMute), keyEquivalent: "m")
  let deviceItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  var onHeadset = true
  var muted = false

  override init() {
    super.init()
    let switchItem = NSMenuItem(title: "Audio-Gerät wechseln", action: #selector(switchDevice), keyEquivalent: "n")
    switchItem.keyEquivalentModifierMask = [.command, .shift]
    switchItem.image = icon("switch")
    switchItem.target = self
    muteItem.keyEquivalentModifierMask = [.command, .shift]
    muteItem.target = self
    deviceItem.isEnabled = false

    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.items = [
      switchItem, muteItem, .separator(), deviceItem,
      NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
    ]
    statusItem.menu = menu
    render("start")

    Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
      self?.muted.toggle()
      self?.render("external mute change")
    }
  }

  @objc func switchDevice() { onHeadset.toggle(); render("switch") }
  @objc func toggleMute() { muted.toggle(); render("mute") }

  // Imperative: every state change must call render().
  func render(_ reason: String) {
    let base = onHeadset ? "headset" : "laptop"
    statusItem.button?.image = icon(muted ? "\(base)-muted" : base)
    muteItem.title = muted ? "Aktivieren" : "Stummschalten"
    muteItem.image = icon(muted ? "mic" : "mic-muted")
    deviceItem.title = "Aktuelles Gerät: \(onHeadset ? "PRO X 2 LIGHTSPEED" : "MacBook Pro-Mikrofon")"
    print("[\(reason)] onHeadset=\(onHeadset) muted=\(muted)")
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // = LSUIElement: no Dock icon
let controller = StatusController()
app.run()
