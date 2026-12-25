import SwiftUI

/// The first time: someone chooses at once how to begin. Only when the first widgets are there, two cards tell how to go on.
final class Tour: ObservableObject {
    static let shared = Tour()

    /// A place in the window the tour points at.
    enum Spot: Hashable { case preview }

    enum Step: CaseIterable {
        case welcome, change, close

        var spot: Spot? { self == .change ? .preview : nil }
        var icon: String {
            switch self {
            case .welcome: return "square.grid.2x2.fill"
            case .change: return "slider.horizontal.3"
            case .close: return "menubar.arrow.up.rectangle"
            }
        }
        var title: String {
            switch self {
            case .welcome: return L("Welcome to Widiko")
            case .change: return L("This is your desktop")
            case .close: return L("Close it, and your widgets stay")
            }
        }
        var text: String {
            switch self {
            case .welcome where Store.shared.document.widgets.isEmpty: return L("Put clocks, photos, the weather and much more on your desktop, exactly the way you like it. How do you want to begin?")
            case .welcome: return L("Put clocks, photos, the weather and much more on your desktop, exactly the way you like it.")
            case .change: return L("Drag a widget to its place. With the white dot you make it larger, with the blue one you turn it. Click it, and on the right you change its look.")
            case .close where !AppSettings.shared.values.showsMenuIcon: return L("Your widgets stay when you close this window. Want to change something? Open Widiko again from Applications or with Spotlight.")
            case .close: return L("Open Widiko again with the squares at the top right of your screen, in the menu bar. Everything is saved automatically.")
            }
        }
    }

    @Published private(set) var step: Step?
    /// Someone chose how to begin; the rest comes when there is something on the desktop.
    @Published private(set) var isWaiting = false

    /// With nothing on the desktop there is a choice first.
    var asks: Bool { step == .welcome && Store.shared.document.widgets.isEmpty }

    func start() {
        let editor = Editor.shared
        editor.finishFront()
        editor.chooseNothing()
        (editor.isEditing, editor.isPlanning, editor.isChoosing, editor.isReplacing, editor.isAdding, editor.query, editor.category) = (false, false, false, false, false, "", nil)
        editor.tab = .widgets
        (step, isWaiting) = (.welcome, false)
    }

    func next() {
        switch step {
        case .welcome: show()
        case .change: step = .close
        case .close: finish()
        case nil: break
        }
    }

    func back() { if step == .close { show() } }

    /// How to go on, with a widget chosen so its buttons can be seen.
    private func show() {
        let editor = Editor.shared
        if editor.widget == nil { editor.widgetID = Desktop.present(Store.shared.document.widgets).first { $0.visible }?.id }
        step = .change
    }

    /// Also for Skip.
    func finish() {
        (step, isWaiting) = (nil, false)
        AppSettings.shared.change { $0.knowsBasics = true }
    }

    private func begin() {
        finish()
        isWaiting = true
    }

    func beginWithPlan() {
        begin()
        Editor.shared.plan()
    }

    func beginWithGallery() {
        begin()
        Editor.shared.tab = .gallery
    }

    func beginWithMacWidgets() {
        begin()
        Editor.shared.replaceMacWidgets()
    }

    /// The page with the desktop is there, with widgets on it.
    func goOn() {
        guard isWaiting else { return }
        isWaiting = false
        show()
    }

    /// Keys in the window. True when it did something with it.
    func handle(_ event: NSEvent) -> Bool {
        guard step != nil, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.keyCode {
        case 53: finish()
        case 124: if !asks, step != .close { next() }
        case 123: back()
        case 36, 76: if asks { beginWithPlan() } else { next() }
        default: break
        }
        // Nothing below the tour may react, such as the key that removes a widget.
        return true
    }
}

extension Presets {
    /// A clock, a calendar and system meters, on free places. One step to undo.
    static func addStarter() {
        let screen = NSScreen.main, key = screen?.key ?? ""
        Neighbour.shared.refresh()
        Store.shared.change { document in
            for var widget in starter(on: screen?.frame.size ?? CGSize(width: 1440, height: 900)).map({ $0.copied() }) {
                widget.screen = key
                // Velieko already shows a clock: then only the others, next to it.
                if Neighbour.shared.isDouble(widget) { continue }
                if let place = Desktop.freePlace(for: widget, among: document.widgets) { Desktop.place(&widget, at: place) }
                document.widgets.append(widget)
            }
            document.showsWidgets = true
        }
    }
}

// MARK: - Pointing at places

struct TourSpots: PreferenceKey {
    static var defaultValue: [Tour.Spot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Tour.Spot: Anchor<CGRect>], nextValue: () -> [Tour.Spot: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

extension View {
    /// Adds to the places inside it, instead of replacing them.
    func tourSpot(_ spot: Tour.Spot) -> some View { transformAnchorPreference(key: TourSpots.self, value: .bounds) { $0[spot] = $1 } }
}

/// Dims the window, except for the place it is about, with a card next to it.
struct TourView: View {
    let spots: [Tour.Spot: Anchor<CGRect>]
    @ObservedObject private var tour = Tour.shared
    @ObservedObject private var store = Store.shared
    @Environment(\.style) private var style
    @Environment(\.accessibilityReduceMotion) private var isStill
    private let width = 380.0

    var body: some View {
        if let step = tour.step {
            GeometryReader { space in
                let light = step.spot.flatMap { spots[$0] }.map { space[$0] }
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: space.size))
                        if let light { path.addPath(style.shape().path(in: light.insetBy(dx: -4, dy: -4))) }
                    }
                    .fill(Color.black.opacity(light == nil ? 0.62 : 0.55), style: FillStyle(eoFill: true))
                    if let light {
                        style.shape().path(in: light.insetBy(dx: -4, dy: -4)).stroke(style.accentColor, lineWidth: 2)
                    }
                    // Catches every click, also in the light part.
                    Color.white.opacity(0.001).contentShape(Rectangle()).onTapGesture {}
                    card(step).frame(width: width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: place(light, space.size))
                        .padding(36)
                }
            }
            .transition(.opacity)
            .animation(isStill ? nil : .easeInOut(duration: 0.2), value: step)
        }
    }

    /// On the side with the most room.
    private func place(_ light: CGRect?, _ space: CGSize) -> Alignment {
        guard let light else { return .center }
        if light.minX > width + 60 { return .leading }
        return space.width - light.maxX > width + 60 ? .trailing : .bottom
    }

    private func card(_ step: Tour.Step) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: step.icon).font(.system(size: 24, weight: .medium)).foregroundColor(style.accentColor).frame(height: 30)
                Spacer()
                if step != .close { Button(L("Skip")) { tour.finish() }.buttonStyle(.plain).foregroundColor(.secondary).padding(.vertical, 6).padding(.leading, 12).contentShape(Rectangle()) }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(step.title).font(.system(size: 19, weight: .bold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(step.text).font(.system(size: 13)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if step == .close, !AppInfo.isRunningFromDownload { LoginSwitch() }
            if step == .welcome, store.document.widgets.isEmpty { choices } else { buttons(step) }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 8)
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }

    private func buttons(_ step: Tour.Step) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Tour.Step.allCases, id: \.self) { Circle().fill($0 == step ? style.accentColor : Color.primary.opacity(0.18)).frame(width: 6, height: 6) }
            }
            .accessibilityHidden(true)
            Spacer()
            if step == .close { Button(L("Back")) { tour.back() } }
            Button(step == .welcome ? L("Show me around") : step == .close ? L("Done") : L("Next")) { tour.next() }.buttonStyle(.borderedProminent)
        }
        .controlSize(.large)
    }

    @ViewBuilder private var choices: some View {
        choice("wand.and.stars", L("Let Widiko set up my desktop"), L("You say what for, your wallpaper decides the rest"), isMain: true) { tour.beginWithPlan() }
        choice("plus.square.dashed", L("Choose my own widgets"), L("Start with an empty desktop"), isMain: false) { tour.beginWithGallery() }
        if MacWidgets.exist { choice("arrow.triangle.swap", L("I already use the widgets of macOS"), L("Widiko puts its own in their place"), isMain: false) { tour.beginWithMacWidgets() } }
    }

    private func choice(_ icon: String, _ title: String, _ text: String, isMain: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(text).font(.system(size: 12)).opacity(0.75)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).opacity(0.6)
            }
            .foregroundColor(isMain ? style.onAccent : .primary)
            .padding(12).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isMain ? style.accentColor : Color.primary.opacity(0.08))).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Without it the widgets are gone after a restart, and someone new cannot know why.
private struct LoginSwitch: View {
    @Local private var isOn = LoginItem.isOn

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { on in
            LoginItem.set(on)
            isOn = LoginItem.isOn
        })) {
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Open at login")).font(.system(size: 13, weight: .semibold))
                Text(L("Then your widgets are back after a restart as well.")).font(.system(size: 12)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .padding(12).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
    }
}
