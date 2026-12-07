import AppKit
import IOKit.hid
import os

/// A frame the LIGHTSPEED receiver sends on its Centurion interface (usage page `0xFFA0`, report
/// ID `0x51`). Pure parsing, so it can be tested with captured bytes.
enum CenturionFrame: Equatable {
  /// Reply to the battery request: `51 0B 00 03 10 00 06 00 04 0A <level> <level> <charge>`.
  case batteryLevel(Int)
  /// Pushed by the receiver when the Headset is switched on or off: `51 05 00 03 00 00 <0|1>`.
  case headsetConnected(Bool)

  /// `nil` for every other frame: acknowledgements (`51 03 …`) and any foreign traffic.
  static func parse(_ bytes: [UInt8]) -> CenturionFrame? {
    guard bytes.count > 6, bytes[0] == 0x51 else { return nil }
    if bytes.count > 10, bytes[8] == 0x04, bytes[9] == 0x0A, bytes[10] <= 100 {
      return .batteryLevel(Int(bytes[10]))
    }
    if bytes[1] == 0x05, bytes[2] == 0x00, bytes[3] == 0x03, bytes[4] == 0x00, bytes[5] == 0x00,
      bytes[6] <= 1
    {
      return .headsetConnected(bytes[6] == 1)
    }
    return nil
  }
}

/// The real `HeadsetBattery` adapter: talks to the PRO X 2's LIGHTSPEED receiver over IOKit HID.
///
/// Opens only the receiver's interface that has a `0xFFA0` collection (that collection is not the
/// interface's primary one, so it must be matched with `DeviceUsagePage`). That interface carries
/// no keyboard or mouse collection, so macOS asks for no Input Monitoring permission. It is opened
/// non-exclusively, so G HUB could still use it.
///
/// Sends a fixed battery request (no Centurion feature lookup). If a firmware update moves the
/// feature, no reply arrives and the level becomes unknown, with a log entry.
///
/// Lives for the app's lifetime: the IOKit callbacks hold an unretained pointer to it.
@MainActor final class LightspeedBattery: HeadsetBattery {
  private static let batteryRequest: [UInt8] = [0x51, 0x08, 0x00, 0x03, 0x1A, 0x00, 0x03, 0x00, 0x04, 0x0A]
  private static let reportID: UInt8 = 0x51
  private static let reportSize = 64
  private static let replyTimeout: TimeInterval = 2
  private static let pollInterval: TimeInterval = 5 * 60

  private(set) var level: Int? {
    didSet { if level != oldValue { handlers.forEach { $0() } } }
  }

  private var handlers: [@MainActor () -> Void] = []
  private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
  private var receiver: IOHIDDevice?
  /// Set by the Headset-off event; the periodic poll skips its request while it is set.
  private var headsetOff = false
  private var replyTimer: Timer?
  private var pollTimer: Timer?
  private var wakeObserver: NSObjectProtocol?

  init() {
    IOHIDManagerSetDeviceMatching(
      manager,
      [
        kIOHIDVendorIDKey: 0x046D,
        kIOHIDProductIDKey: 0x0AF7,
        kIOHIDDeviceUsagePageKey: 0xFFA0,
      ] as CFDictionary)
    let context = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(manager, receiverMatched, context)
    IOHIDManagerRegisterDeviceRemovalCallback(manager, receiverRemoved, context)
    IOHIDManagerRegisterInputReportCallback(manager, reportReceived, context)
    // Common modes, so replies still arrive while the Status Item menu is open (event tracking).
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    if result != kIOReturnSuccess {
      Logger.battery.error("Opening the LIGHTSPEED receiver failed: \(result)")
    }

    let poll = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, !self.headsetOff else { return }
        self.requestLevel()
      }
    }
    RunLoop.main.add(poll, forMode: .common)
    pollTimer = poll

    wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.headsetOff = false
        self?.requestLevel()
      }
    }
  }

  // MARK: HeadsetBattery

  func refresh() { requestLevel() }

  func onChange(_ handler: @escaping @MainActor () -> Void) { handlers.append(handler) }

  // MARK: Receiver

  fileprivate func attach(_ device: IOHIDDevice) {
    receiver = device
    headsetOff = false
    requestLevel()
  }

  fileprivate func detach(_ device: IOHIDDevice) {
    guard receiver === device else { return }
    receiver = nil
    cancelReplyTimer()
    level = nil
  }

  fileprivate func handle(_ bytes: [UInt8]) {
    switch CenturionFrame.parse(bytes) {
    case .batteryLevel(let percent):
      cancelReplyTimer()
      headsetOff = false
      level = percent
    case .headsetConnected(true):
      headsetOff = false
      requestLevel()
    case .headsetConnected(false):
      headsetOff = true
      cancelReplyTimer()
      level = nil
    case nil:
      break
    }
  }

  private func requestLevel() {
    guard let receiver else { return }
    var packet = [UInt8](repeating: 0, count: Self.reportSize)
    packet.replaceSubrange(0..<Self.batteryRequest.count, with: Self.batteryRequest)
    let result = IOHIDDeviceSetReport(
      receiver, kIOHIDReportTypeOutput, CFIndex(Self.reportID), packet, packet.count)
    guard result == kIOReturnSuccess else {
      Logger.battery.error("Sending the battery request failed: \(result)")
      level = nil
      return
    }
    guard replyTimer == nil else { return }  // a request is already waiting for its reply
    let timer = Timer(timeInterval: Self.replyTimeout, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.replyTimedOut() }
    }
    RunLoop.main.add(timer, forMode: .common)
    replyTimer = timer
  }

  private func replyTimedOut() {
    replyTimer = nil
    Logger.battery.notice("No battery reply within \(Self.replyTimeout) s")
    level = nil
  }

  private func cancelReplyTimer() {
    replyTimer?.invalidate()
    replyTimer = nil
  }

  /// Nonisolated so the C callbacks can resolve their context before hopping onto the main actor.
  fileprivate nonisolated static func from(_ context: UnsafeMutableRawPointer) -> LightspeedBattery {
    Unmanaged<LightspeedBattery>.fromOpaque(context).takeUnretainedValue()
  }
}

// IOKit C callbacks. The manager is scheduled on the main run loop, so they run on the main thread
// and `MainActor.assumeIsolated` runs its closure synchronously, right here. The compiler can't see
// that, so the non-Sendable `IOHIDDevice` is marked `nonisolated(unsafe)`: nothing else touches it.

private func receiverMatched(
  _ context: UnsafeMutableRawPointer?, _ result: IOReturn, _ sender: UnsafeMutableRawPointer?,
  _ device: IOHIDDevice
) {
  guard let context else { return }
  let battery = LightspeedBattery.from(context)
  nonisolated(unsafe) let device = device
  MainActor.assumeIsolated { battery.attach(device) }
}

private func receiverRemoved(
  _ context: UnsafeMutableRawPointer?, _ result: IOReturn, _ sender: UnsafeMutableRawPointer?,
  _ device: IOHIDDevice
) {
  guard let context else { return }
  let battery = LightspeedBattery.from(context)
  nonisolated(unsafe) let device = device
  MainActor.assumeIsolated { battery.detach(device) }
}

private func reportReceived(
  _ context: UnsafeMutableRawPointer?, _ result: IOReturn, _ sender: UnsafeMutableRawPointer?,
  _ type: IOHIDReportType, _ reportID: UInt32, _ report: UnsafeMutablePointer<UInt8>,
  _ length: CFIndex
) {
  guard let context, result == kIOReturnSuccess else { return }
  let battery = LightspeedBattery.from(context)
  let bytes = Array(UnsafeBufferPointer(start: report, count: length))
  MainActor.assumeIsolated { battery.handle(bytes) }
}
