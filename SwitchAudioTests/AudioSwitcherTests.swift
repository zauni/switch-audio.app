import Testing

@testable import SwitchAudio

@MainActor struct AudioSwitcherTests {
  let allDevices: [AudioDevice] = [.headset, .builtInMic, .builtInSpeakers, .airPods]
  let beeps = BeepCounter()

  @Test func switchFromHeadsetGoesToBuiltInPair() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.headset.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.switchPair()

    #expect(hardware.defaultInputID == AudioDevice.builtInMic.id)
    #expect(hardware.defaultOutputID == AudioDevice.builtInSpeakers.id)
    #expect(beeps.count == 0)
  }

  @Test func switchFromBuiltInGoesToHeadsetPair() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.builtInMic.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.switchPair()

    #expect(hardware.defaultInputID == AudioDevice.headset.id)
    #expect(hardware.defaultOutputID == AudioDevice.headset.id)
    #expect(beeps.count == 0)
  }

  @Test func switchFromOtherGoesToHeadsetPair() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.airPods.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.switchPair()

    #expect(hardware.defaultInputID == AudioDevice.headset.id)
    #expect(hardware.defaultOutputID == AudioDevice.headset.id)
    #expect(beeps.count == 0)
  }

  @Test func switchWithoutHeadsetChangesNothingAndBeeps() {
    let hardware = FakeAudioHardware(
      devices: [.builtInMic, .builtInSpeakers], input: AudioDevice.builtInMic.id,
      output: AudioDevice.builtInSpeakers.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.switchPair()

    #expect(hardware.defaultInputID == AudioDevice.builtInMic.id)
    #expect(hardware.defaultOutputID == AudioDevice.builtInSpeakers.id)
    #expect(beeps.count == 1)
  }

  @Test func toggleMuteFlipsMuteOnCurrentInput() {
    let hardware = FakeAudioHardware(
      devices: allDevices, input: AudioDevice.headset.id,
      mutes: [AudioDevice.headset.id: false, AudioDevice.builtInMic.id: false])
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.toggleMute()

    #expect(hardware.mutes[AudioDevice.headset.id] == true)
    #expect(hardware.mutes[AudioDevice.builtInMic.id] == false)
    #expect(beeps.count == 0)
  }

  @Test func toggleMuteWithoutMuteControlChangesNothingAndBeeps() {
    let hardware = FakeAudioHardware(
      devices: allDevices, input: AudioDevice.airPods.id, mutes: [AudioDevice.headset.id: false])
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)

    switcher.toggleMute()

    #expect(hardware.mutes == [AudioDevice.headset.id: false])
    #expect(switcher.state.muted == nil)
    #expect(beeps.count == 1)
  }

  @Test func externalChangeIsReportedToOnStateChange() {
    let hardware = FakeAudioHardware(
      devices: allDevices, input: AudioDevice.headset.id, mutes: [AudioDevice.builtInMic.id: true])
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(), beep: beeps.beep)
    var received: [AudioState] = []
    switcher.onStateChange = { received.append($0) }

    hardware.defaultInputID = AudioDevice.builtInMic.id
    hardware.fireChange()

    let expected = AudioState(
      inputName: "MacBook Pro-Mikrofon", kind: .builtIn, muted: true, batteryLevel: nil)
    #expect(received == [expected])
    #expect(switcher.state == expected)
  }

  // MARK: Battery Level

  @Test func batteryLevelShowsUpInState() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.builtInMic.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(level: 57), beep: beeps.beep)

    #expect(switcher.state.batteryLevel == 57)
  }

  @Test func unknownBatteryLevelIsNil() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.headset.id)
    let switcher = AudioSwitcher(hardware: hardware, battery: FakeHeadsetBattery(level: nil), beep: beeps.beep)

    #expect(switcher.state.batteryLevel == nil)
  }

  @Test func batteryChangeIsReportedToOnStateChange() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.headset.id)
    let battery = FakeHeadsetBattery(level: 57)
    let switcher = AudioSwitcher(hardware: hardware, battery: battery, beep: beeps.beep)
    var received: [AudioState] = []
    switcher.onStateChange = { received.append($0) }

    battery.level = 56
    battery.fireChange()

    #expect(received.map(\.batteryLevel) == [56])
    #expect(switcher.state.batteryLevel == 56)
  }

  @Test func refreshBatteryAsksTheBattery() {
    let hardware = FakeAudioHardware(devices: allDevices, input: AudioDevice.headset.id)
    let battery = FakeHeadsetBattery()
    let switcher = AudioSwitcher(hardware: hardware, battery: battery, beep: beeps.beep)

    switcher.refreshBattery()

    #expect(battery.refreshCount == 1)
  }
}

@MainActor final class BeepCounter {
  private(set) var count = 0
  func beep() { count += 1 }
}
