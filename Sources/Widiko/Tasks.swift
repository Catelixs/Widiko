import SwiftUI

// A list of things to do, kept by Widiko itself. The line below it, to add one, also belongs to the reminders of the Mac.

/// What happens to a task that is ticked off.
enum DoneStyle: String, Codable, CaseIterable {
    case bottom, stays, leaves

    var title: String {
        switch self {
        case .bottom: return L("Go to the bottom")
        case .stays: return L("Stay in their place")
        case .leaves: return L("Disappear")
        }
    }
}

struct TaskItem: Codable, Hashable, Identifiable {
    var id = UUID()
    var text: String
    var isDone = false

    init(_ text: String, isDone: Bool = false) { (self.text, self.isDone) = (text, isDone) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decode(String.self, forKey: .text).short(Self.longest)
        id = c.value(.id, id); isDone = c.value(.isDone, isDone)
    }

    static let most = 300, longest = 300

    /// What someone typed or pasted: every line is one.
    static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).short(longest) }.filter { !$0.isEmpty }
    }

    static func ordered(_ all: [TaskItem], _ style: DoneStyle) -> [TaskItem] { style == .bottom ? all.filter { !$0.isDone } + all.filter(\.isDone) : all }

    static var sample: [TaskItem] { [L("Buy groceries"), L("Water the plants"), L("Call the garage"), L("Plan the weekend")].enumerated().map { TaskItem($1, isDone: $0 == 1) } }
}

extension Live {
    func tasks(_ id: UUID) -> [TaskItem] { contents.tasks[id.uuidString] ?? [] }

    /// The last one that was added; nil when there was nothing to add or no room.
    @discardableResult func addTasks(_ text: String, _ id: UUID) -> UUID? {
        let new = TaskItem.lines(text).prefix(max(0, TaskItem.most - tasks(id).count)).map { TaskItem($0) }
        guard !new.isEmpty else { return nil }
        changeTasks(id) { $0 += new }
        return new.last?.id
    }

    func toggleTask(_ task: UUID, _ id: UUID, _ style: DoneStyle) {
        changeTasks(id) { all in if let index = all.firstIndex(where: { $0.id == task }) { all[index].isDone.toggle() } }
        guard style == .leaves, tasks(id).contains(where: { $0.id == task && $0.isDone }) else { return }
        // Still in sight for a moment, so a click by accident can be taken back.
        later { [weak self] in self?.changeTasks(id) { $0.removeAll { $0.id == task && $0.isDone } } }
    }

    func rename(_ task: UUID, _ text: String, _ id: UUID) {
        guard let text = TaskItem.lines(text).first else { return }
        changeTasks(id) { all in if let index = all.firstIndex(where: { $0.id == task }) { all[index].text = text } }
    }

    /// Past the next one that looks the same: ticked off or not.
    func moveTask(_ task: UUID, by step: Int, _ id: UUID, _ style: DoneStyle) {
        changeTasks(id) { all in
            guard let from = all.firstIndex(where: { $0.id == task }) else { return }
            let range = step < 0 ? Array((0..<from).reversed()) : Array((from + 1)..<all.count)
            guard let to = range.first(where: { style != .bottom || all[$0].isDone == all[from].isDone }) else { return }
            all.insert(all.remove(at: from), at: to)
        }
    }

    func removeTask(_ task: UUID, _ id: UUID) { changeTasks(id) { $0.removeAll { $0.id == task } } }
    func removeDone(_ id: UUID) { changeTasks(id) { $0.removeAll(where: \.isDone) } }
}

extension Element {
    func tickSymbol(_ done: Bool) -> String { done ? tick : tick.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: "checkmark.", with: "") }
    /// Has a line to type in, on the desktop itself.
    var takesKeys: Bool { kind == .note || canAdd && (kind == .todo || kind == .agenda && reminders) }
}

/// Lines below each other, with one to add something. On the desktop they scroll when there are too many.
struct TickList<Item: Identifiable, Line: View>: View {
    let items: [Item]
    let row: Double
    let live: Bool
    /// Has to be seen: it was just added.
    let newest: Item.ID?
    let adder: AddLine?
    @ViewBuilder let line: (Item) -> Line

    var body: some View {
        GeometryReader { space in
            let room = max(row, space.size.height - (adder == nil ? 0 : row)), isLong = Double(items.count) * row > room + 0.5
            VStack(alignment: .leading, spacing: 0) {
                if live, isLong {
                    ScrollViewReader { reader in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 0) { ForEach(items) { item in line(item).frame(height: row).id(item.id) } }.padding(.horizontal, 3)
                        }
                        // Whole lines only; the edge of a circle is not cut off.
                        .frame(height: max(1, (room / row + 0.01).rounded(.down)) * row).padding(.horizontal, -3)
                        .onAppear { if let newest { reader.scrollTo(newest, anchor: .bottom) } }
                        .onChange(of: newest) { new in if let new { DispatchQueue.main.async { reader.scrollTo(new, anchor: .bottom) } } }
                    }
                } else {
                    ForEach(items.prefix(max(1, Int(room / row + 0.01)))) { item in line(item).frame(height: row) }
                }
                if let adder { adder.frame(height: row) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct AddLine: View {
    let title: String
    /// As wide as what the other lines begin with, in letters.
    var start = 1.1
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let live: Bool
    /// Tells what could not be added: those words stay.
    let add: (String) -> String
    @Local private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let size = element.fontSize * k
        HStack(spacing: size * 0.55) {
            Button { if text.isEmpty { isTyping = true } else { enter() } } label: {
                Image(systemName: "plus").font(.system(size: size * 0.85, weight: .semibold)).foregroundColor(color2).frame(width: size * start, height: size * 1.1).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(title)
            ZStack(alignment: .leading) {
                if text.isEmpty { Text(title).opacity(0.5).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
                if live { TextField("", text: $text).textFieldStyle(.plain).focused($isTyping).onSubmit(enter).accessibilityLabel(title) }
            }
            .font(Fonts.font(element, k)).foregroundColor(color).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The next one can be typed right away.
    private func enter() {
        text = add(text)
        DispatchQueue.main.async { isTyping = true }
    }
}

struct TasksView: View {
    @ObservedObject var live: Live
    let element: Element
    let color: Color, color2: Color
    let k: Double
    let stage: Stage
    @Local private var newest: UUID?
    @Local private var changing: UUID?
    @Local private var text = ""
    @FocusState private var isChanging: Bool

    var body: some View {
        let all = TaskItem.ordered(stage == .sample ? TaskItem.sample : live.tasks(element.id), element.doneStyle), size = element.fontSize * k, id = element.id
        let shown = stage == .sample && element.doneStyle == .leaves ? all.filter { !$0.isDone } : all
        ZStack(alignment: .topLeading) {
            TickList(items: shown, row: size * 1.75 * element.rowSpace, live: stage == .desktop, newest: newest, adder: element.canAdd ? AddLine(title: L("Add a task"), element: element, color: color, color2: color2, k: k, live: stage == .desktop) { words in
                let left = TaskItem.lines(words).dropFirst(max(0, TaskItem.most - live.tasks(id).count))
                if !left.isEmpty { NSSound.beep() }
                if let new = live.addTasks(words, id) { newest = new }
                return left.joined(separator: "\n")
            } : nil) { line($0, size) }
            if shown.isEmpty, !element.canAdd { Text(L("Nothing to do")).font(Fonts.font(element, k)).foregroundColor(color.opacity(0.65)) }
        }
        .onChange(of: isChanging) { on in if !on { finish() } }
        // Ticked off just before Widiko stopped, or before this was chosen.
        .task(id: element.doneStyle) { if stage == .desktop, element.doneStyle == .leaves { live.removeDone(id) } }
    }

    private func finish() {
        guard let changing else { return }
        live.rename(changing, text, element.id)
        self.changing = nil
    }

    private func line(_ task: TaskItem, _ size: Double) -> some View {
        HStack(spacing: size * 0.55) {
            Button { live.toggleTask(task.id, element.id, element.doneStyle) } label: {
                HStack(spacing: size * 0.55) {
                    Image(systemName: element.tickSymbol(task.isDone)).font(.system(size: size * 1.05)).foregroundColor(task.isDone ? color2 : color.opacity(0.5)).frame(width: size * 1.1)
                    if changing != task.id {
                        Text(task.text).font(Fonts.font(element, k)).foregroundColor(color).strikethrough(task.isDone).opacity(task.isDone ? 0.5 : 1).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(task.text).accessibilityLabel(L("Tick off “%@”", task.text)).accessibilityAddTraits(task.isDone ? .isSelected : [])
            if changing == task.id {
                TextField("", text: $text).textFieldStyle(.plain).font(Fonts.font(element, k)).foregroundColor(color).focused($isChanging).onSubmit(finish).accessibilityLabel(L("Change"))
            }
        }
        .contextMenu {
            Button(L("Change")) { (text, changing) = (task.text, task.id); DispatchQueue.main.async { isChanging = true } }
            Button(L("Move up")) { live.moveTask(task.id, by: -1, element.id, element.doneStyle) }
            Button(L("Move down")) { live.moveTask(task.id, by: 1, element.id, element.doneStyle) }
            Divider()
            Button(L("Remove")) { live.removeTask(task.id, element.id) }
            if live.tasks(element.id).contains(where: \.isDone) { Button(L("Remove finished tasks")) { live.removeDone(element.id) } }
        }
    }
}
