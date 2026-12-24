import Foundation

/// What only tests may change from outside: another folder, another wallpaper, another Velieko. The app people download does not
/// listen to any of it. `swift build -c release -Xswiftc -DMEASURE` makes a fast build that does, to measure with.
enum Hook {
    @inline(__always) static func value(_ name: String) -> String? {
        #if DEBUG || MEASURE
        return ProcessInfo.processInfo.environment[name]
        #else
        return nil
        #endif
    }

    #if DEBUG
    static let isTest = ["--self-test", "--break-test", "--snapshot", "--mouse-test", "--settings-test", "--screens-test", "--plan-test", "--stress-test", "--rest-test", "--music-test", "--front-test"].contains(where: CommandLine.arguments.contains)
    #endif
}
