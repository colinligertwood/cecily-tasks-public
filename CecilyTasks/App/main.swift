import AppKit

/// The Mac app starts as an AppKit app, with `AppDelegate` as its delegate, kept for as long as
/// the app runs.
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
_ = NSApplicationMain(CommandLine.argc, CommandLine.unsafeArgv)
