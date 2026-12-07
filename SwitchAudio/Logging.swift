import os

extension Logger {
  static let audio = Logger(subsystem: "com.mzaunseder.switch-audio", category: "audio")
  static let battery = Logger(subsystem: "com.mzaunseder.switch-audio", category: "battery")
}
