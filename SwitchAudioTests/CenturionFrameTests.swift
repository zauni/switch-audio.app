import Testing

@testable import SwitchAudio

/// Frames captured from the owner's PRO X 2 LIGHTSPEED receiver (wayfinder ticket
/// "Battery read check"), padded to the 64-byte report size.
struct CenturionFrameTests {
  private func frame(_ bytes: [UInt8]) -> [UInt8] {
    bytes + [UInt8](repeating: 0, count: 64 - bytes.count)
  }

  @Test func batteryReplyGivesTheLevel() {
    let reply = frame([0x51, 0x0B, 0x00, 0x03, 0x10, 0x00, 0x06, 0x00, 0x04, 0x0A, 0x39, 0x39, 0x00])
    #expect(CenturionFrame.parse(reply) == .batteryLevel(57))
  }

  @Test func headsetOnEvent() {
    #expect(CenturionFrame.parse(frame([0x51, 0x05, 0x00, 0x03, 0x00, 0x00, 0x01])) == .headsetConnected(true))
  }

  @Test func headsetOffEvent() {
    #expect(CenturionFrame.parse(frame([0x51, 0x05, 0x00, 0x03, 0x00, 0x00, 0x00])) == .headsetConnected(false))
  }

  @Test func acknowledgementIsIgnored() {
    #expect(CenturionFrame.parse(frame([0x51, 0x03, 0x00, 0x03, 0x1A, 0x00])) == nil)
  }

  @Test func unrelatedFrameIsIgnored() {
    #expect(CenturionFrame.parse(frame([0x11, 0xFF, 0x04, 0x0A, 0x39])) == nil)
    #expect(CenturionFrame.parse([0x51, 0x05]) == nil)
  }
}
