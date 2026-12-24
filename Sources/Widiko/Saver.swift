import Foundation

/// Writes a file a moment after the last change, so dragging or typing does not write it a hundred times.
/// When that fails, on a full disk for example, it tries again until it works.
final class Saver {
    private let file: URL
    private let delay: TimeInterval
    /// Also writes while the changes go on, instead of only when they stop.
    private let keepsPace: Bool
    private let data: () throws -> Data
    private let onProblem: (Error) -> Void
    private var pending: DispatchWorkItem?
    private var hasFailed = false
    static let patience: TimeInterval = 5

    init(_ file: URL, delay: TimeInterval = 0.5, keepsPace: Bool = false, data: @escaping () throws -> Data, onProblem: @escaping (Error) -> Void = { _ in }) {
        (self.file, self.delay, self.keepsPace, self.data, self.onProblem) = (file, delay, keepsPace, data, onProblem)
    }

    /// Keeps a file that could not be read next to the new one: "settings-damaged-….json". False when that did not work;
    /// then it is still the only one, and has to stay as it is.
    @discardableResult static func keepCopy(of file: URL, _ reason: String = "damaged") -> Bool {
        let name = "\(file.deletingPathExtension().lastPathComponent)-\(reason)-\(Int(Date().timeIntervalSince1970)).json", copy = file.deletingLastPathComponent().appendingPathComponent(name)
        return (try? FileManager.default.copyItem(at: file, to: copy)) != nil || FileManager.default.fileExists(atPath: copy.path)
    }

    var isWaiting: Bool { pending != nil }

    func soon() { if !(keepsPace && isWaiting && !hasFailed) { wait(delay) } }

    private func wait(_ seconds: TimeInterval) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.now() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Only when something waits, such as when the app quits.
    func finish() { if isWaiting { now() } }

    func now() {
        pending?.cancel()
        pending = nil
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data().write(to: file, options: .atomic)
            hasFailed = false
        } catch {
            wait(Self.patience)
            // Told once, not every few seconds.
            if !hasFailed { onProblem(error) }
            hasFailed = true
        }
    }
}
