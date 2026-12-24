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
}
