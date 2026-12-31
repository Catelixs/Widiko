// Where Widiko starts.
import AppKit

// Before anything asks which fonts there are.
Fonts.register()

#if DEBUG
// A test without a folder of its own gets one, so it never writes in the real widgets and notes.
var ownFolder: URL?
if Hook.isTest, Hook.value("WIDIKO_HOME") == nil {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Widiko-Test-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    setenv("WIDIKO_HOME", folder.path, 1)
    ownFolder = folder
}
if CommandLine.arguments.contains("--self-test") {
    let isGood = SelfTest.run()
    if let ownFolder { try? FileManager.default.removeItem(at: ownFolder) }
    exit(isGood ? 0 : 1)
}
if CommandLine.arguments.contains("--break-test") { exit(BreakTest.run() ? 0 : 1) }
if CommandLine.arguments.contains("--mouse-test") { MouseTest.useOwnWallpaper() }
#endif

// A backup that was chosen takes its place before anything is read, and never below another Widiko that still runs.
if Hook.value("WIDIKO_HOME") != nil || NSRunningApplication.runningApplications(withBundleIdentifier: AppInfo.bundleID).allSatisfy({ $0 == .current }) { Backup.finish() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
