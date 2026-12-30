import SwiftUI

// A step in the design of a widget that someone likes: keep it, try anything, and come back to it with one click. Undo does that
// as well, but only one step at a time, and not after a restart. In a file of its own, so it never changes the widgets themselves.

final class SavedSteps: ObservableObject {
    static let shared = SavedSteps()

    struct Step: Codable, Equatable {
        var widget: Widget
        var date: Date
    }

    @Published private(set) var all: [UUID: Step] = [:]
    /// Part of the file could not be read: then nothing may be thrown away that it may need.
    private(set) var isDamaged = false
    private let file: URL
    private lazy var saver = Saver(file) { [unowned self] in
        try JSONEncoder().encode(Dictionary(uniqueKeysWithValues: all.map { ($0.key.uuidString, $0.value) }))
    } onProblem: { Store.shared.message = L("Your widgets could not be saved: %@", $0.localizedDescription) }

    init(folder: URL = AppInfo.support) {
        file = folder.appendingPathComponent("steps.json")
        guard let data = try? Data(contentsOf: file) else { return }
        let skipped = Document.skipped
        if let found = try? JSONDecoder().decode([String: Lenient<Step>].self, from: data) {
            for (key, step) in found { if let id = UUID(uuidString: key), let step = step.value { all[id] = step } }
        } else { isDamaged = true }
        if Document.skipped > skipped { isDamaged = true }
        if isDamaged, Saver.keepCopy(of: file) { saver.soon() }
    }

    var widgets: [Widget] { all.values.map(\.widget) }

    func keep(_ widget: Widget, _ date: Date = Date()) {
        all[widget.id] = Step(widget: widget, date: date)
        saver.soon()
    }

    /// The widget as it was kept, in the place where it is now.
    func kept(of widget: Widget) -> Widget? {
        guard var old = all[widget.id]?.widget else { return nil }
        (old.id, old.centerX, old.centerY, old.screen, old.visible, old.isBehind, old.isLifted, old.stack, old.folder, old.isLocked) = (widget.id, widget.centerX, widget.centerY, widget.screen, widget.visible, widget.isBehind, widget.isLifted, widget.stack, widget.folder, widget.isLocked)
        // It may be on a smaller screen now.
        old.scale = min(old.scale, max(old.scaleRange.upperBound, widget.scale))
        return old
    }

    /// Forgets the steps of widgets that were removed in an earlier session.
    func prune(keeping widgets: [Widget]) {
        let ids = Set(widgets.map(\.id)), new = all.filter { ids.contains($0.key) }
        guard new.count != all.count else { return }
        all = new
        saver.soon()
    }

    func saveNow() { saver.finish() }
}

extension Editor {
    /// The one widget that is being worked on, for ⌘S.
    var canKeepStep: Bool { tab == .widgets && front == nil && !isClock && !isPlanning && !isChoosing && !isReplacing && chosenWidgets.count == 1 }

    func keepStep(_ id: UUID? = nil) {
        guard let widget = store.widget(id ?? widgetID) else { return NSSound.beep() }
        SavedSteps.shared.keep(widget)
    }

    /// Also a step to undo, so nothing is lost by going back.
    func backToStep(_ id: UUID) {
        guard let widget = store.widget(id), let old = SavedSteps.shared.kept(of: widget) else { return }
        store.changeWidget(id) { $0 = old }
        if let elementID, !old.elements.contains(where: { $0.id == elementID }) { self.elementID = nil }
    }
}

/// Keep this step, and back to the one that was kept.
struct StepButtons: View {
    let widget: Widget
    /// Below each other, where there is no room for both in a row.
    var isNarrow = false
    @ObservedObject private var steps = SavedSteps.shared

    var body: some View {
        let old = steps.kept(of: widget), isSame = old == widget
        let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if let old, !isSame {
                Button { Editor.shared.backToStep(widget.id) } label: { Label(L("Back to saved step"), systemImage: "arrow.counterclockwise").fixedSize().frame(maxWidth: .infinity) }
                    .help(L("“%@” as you saved it: %@", old.name, Self.time(steps.all[widget.id]?.date ?? Date())))
            }
            Button { Editor.shared.keepStep(widget.id) } label: { Label(isSame ? L("Step saved") : L("Save this step"), systemImage: isSame ? "checkmark" : "bookmark").fixedSize().frame(maxWidth: .infinity) }
                .disabled(isSame).help(L("Then try anything, such as Surprise me: one click brings you back to this step. ⌘S"))
        }
        .lineLimit(1).font(.system(size: 12)).controlSize(.large)
    }

    static func time(_ date: Date) -> String { DateFormatter.localizedString(from: date, dateStyle: Calendar.current.isDateInToday(date) ? .none : .medium, timeStyle: .short) }
}
