import AppKit

// No storyboard: create the delegate by hand. `NSApplication.delegate` is weak, so keep it here.
let delegate = AppDelegate()
let app = NSApplication.shared
app.delegate = delegate
app.run()
