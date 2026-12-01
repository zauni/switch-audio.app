// PROTOTYPE — throwaway. Variant B: SwiftUI MenuBarExtra.
// Run from the repo root:  swift .wayfinder/swift-migration/prototypes/status-item/PROTOTYPE-swiftui.swift
// Fake state only (no CoreAudio). Every 10 s an "external" mute toggle simulates a CoreAudio listener.
import SwiftUI

let assets = URL(fileURLWithPath: "src-tauri/assets")

func icon(_ name: String) -> NSImage {
  let img = NSImage(contentsOf: assets.appendingPathComponent("\(name).png"))!
  img.size = NSSize(width: 18, height: 18)
  img.isTemplate = true
  return img
}

@Observable final class AudioState {
  var onHeadset = true { didSet { print("[change] onHeadset=\(onHeadset) muted=\(muted)") } }
  var muted = false { didSet { print("[change] onHeadset=\(onHeadset) muted=\(muted)") } }

  var deviceName: String { onHeadset ? "PRO X 2 LIGHTSPEED" : "MacBook Pro-Mikrofon" }
  var iconName: String { (onHeadset ? "headset" : "laptop") + (muted ? "-muted" : "") }

  init() {
    Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.muted.toggle() }
  }
}

let state = AudioState()

// Declarative: the menu and icon re-render automatically when `state` changes.
struct StatusItemDemo: App {
  init() { NSApplication.shared.setActivationPolicy(.accessory) } // = LSUIElement

  var body: some Scene {
    MenuBarExtra {
      Button { state.onHeadset.toggle() } label: {
        Label { Text("Audio-Gerät wechseln") } icon: { Image(nsImage: icon("switch")) }
      }
      .keyboardShortcut("n", modifiers: [.command, .shift])

      Button { state.muted.toggle() } label: {
        Label { Text(state.muted ? "Aktivieren" : "Stummschalten") } icon: {
          Image(nsImage: icon(state.muted ? "mic" : "mic-muted"))
        }
      }
      .keyboardShortcut("m", modifiers: [.command, .shift])

      Divider()
      Text("Aktuelles Gerät: \(state.deviceName)")
      Button("Beenden") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
    } label: {
      Image(nsImage: icon(state.iconName))
    }
  }
}

StatusItemDemo.main()
