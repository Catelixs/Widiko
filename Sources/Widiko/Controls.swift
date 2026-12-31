import SwiftUI

/// A rounded box in the style of the theme.
struct Panel<Content: View>: View {
    var spacing = 12.0
    @ViewBuilder let content: Content
    @Environment(\.style) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(style.shape().fill(Color(nsColor: style.box)))
            .overlay(style.shape().strokeBorder(Color(nsColor: style.border), lineWidth: 1))
    }
}

struct Heading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack { Text(title).familyHeading(15).modifier(Findable(title: title)); Spacer(); trailing }.frame(minHeight: 24)
    }
}

extension Heading where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// A heading with a panel below it.
struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Heading(title)
            Panel { content }.environment(\.settingSpot.group, title)
        }
    }
}

/// The name of a setting. When it was changed, a small arrow puts it back to how the widget was designed.
struct SettingTitle: View {
    let title: String
    let reset: (() -> Void)?
    @Environment(\.style) private var style

    var body: some View {
        HStack(spacing: 2) {
            Text(title).modifier(Findable(title: title))
            // Always there: a slider that is being dragged must not get other views around it.
            Button { reset?() } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 10, weight: .semibold)).foregroundColor(style.accentColor).frame(width: 18, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain).opacity(reset == nil ? 0 : 1).disabled(reset == nil).accessibilityHidden(reset == nil)
            .help(L("Back to the standard")).accessibilityLabel(L("%@: back to the standard", title))
        }
    }
}

/// A list keeps the colour of its text when the window goes from dark to light, so it is made again then.
struct FreshColours: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.id(scheme) }
}

/// Text on the left, a control on the right.
struct Row<Control: View>: View {
    let title: String
    let reset: (() -> Void)?
    /// What it does, when the name is not one of the fixed ones in `Hints`.
    let hint: String?
    @ViewBuilder let control: Control

    init(_ title: String, hint: String? = nil, reset: (() -> Void)? = nil, @ViewBuilder control: () -> Control) {
        (self.title, self.hint, self.reset) = (title, hint, reset)
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 6) { SettingTitle(title: title, reset: reset); Spacer(minLength: 8); control.labelsHidden().modifier(FreshColours()) }.frame(minHeight: 22).modifier(Hinted(title: title, own: hint))
    }
}

struct SwitchRow: View {
    let title: String
    let reset: (() -> Void)?
    let hint: String?
    @Binding var isOn: Bool

    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, _ isOn: Binding<Bool>, hint: String? = nil, reset: (() -> Void)? = nil) {
        (self.title, self.hint, self.reset) = (title, hint, reset)
        _isOn = isOn
    }

    var body: some View {
        let _ = Probe.note(title, isEnabled, [{ isOn.toggle() }])
        Row(title, hint: hint, reset: reset) { Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.small) }
    }
}

struct MenuRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(Value, String)]
    let reset: (() -> Void)?
    /// Choices that do not fit now: grey in the list, with the reason below it.
    let closed: [Value]
    let why: String
    /// The list below the title, for long choices.
    let isWide: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.settingSpot) private var spot

    init(_ title: String, _ selection: Binding<Value>, _ options: [(Value, String)], reset: (() -> Void)? = nil, closed: [Value] = [], why: String = "", isWide: Bool = false) {
        (self.title, self.reset, self.closed, self.why, self.isWide) = (title, reset, closed, why, isWide)
        _selection = selection
        self.options = options
    }

    var body: some View {
        let _ = Probe.note(title, isEnabled, options.filter { !closed.contains($0.0) }.map { option in { selection = option.0 } })
        // The choices are words to find it with as well.
        let _ = spot.notes?.add(title, spot, words: options.map(\.1).joined(separator: " "))
        VStack(alignment: .leading, spacing: 3) {
            if isWide { Group {
                SettingTitle(title: title, reset: reset)
                Picker(title, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(maxWidth: .infinity)
            }.modifier(Hinted(title: title)) } else { Row(title, reset: reset) {
                if closed.isEmpty { Picker(title, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.fixedSize() } else {
                    // A picker cannot have grey choices.
                    Menu(options.first { $0.0 == selection }?.1 ?? "") {
                        ForEach(options, id: \.0) { option in
                            Toggle(option.1, isOn: Binding(get: { selection == option.0 }, set: { _ in selection = option.0 })).disabled(closed.contains(option.0))
                        }
                    }
                    .fixedSize().accessibilityLabel(title)
                }
            } }
            if !closed.isEmpty { Reason(why) }
        }
    }
}

/// A slider with a number that can also be typed.
struct Amount: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var percent = false
    /// A direction: 270 may be typed as well, the setting itself makes -90 of it.
    var degrees = false
    var reset: (() -> Void)?
    /// Shown when the slider cannot go further.
    var atMaximum = ""
    /// The same at the other end.
    var atMinimum = ""
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let _ = Probe.note(title, isEnabled, [range.lowerBound, range.upperBound, (range.lowerBound * 2 + range.upperBound) / 3].map { new in { value = new } })
        let factor = percent ? 100.0 : 1.0
        // Whole numbers are too rough for a small range.
        let small = range.upperBound - range.lowerBound <= 12
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                SettingTitle(title: title, reset: reset)
                Spacer()
                TextField("", value: Binding(
                    get: { (value * factor * 10).rounded() / 10 },
                    set: { value = degrees ? $0 : min(max($0 / factor, range.lowerBound), range.upperBound) }
                ), format: .number)
                .textFieldStyle(.plain).multilineTextAlignment(.trailing).frame(width: 60)
                .foregroundColor(.quiet).monospacedDigit().accessibilityLabel(title)
                if percent || degrees { Text(degrees ? "°" : "%").foregroundColor(.quiet) }
            }
            Slider(value: Binding(get: { min(max(value, range.lowerBound), range.upperBound) },
                                  set: { value = percent ? ($0 * 100).rounded() / 100 : min(small ? ($0 * 10).rounded() / 10 : $0.rounded(), range.upperBound) }), in: range)
                .labelsHidden().controlSize(.small).accessibilityLabel(title)
            if isEnabled, !atMaximum.isEmpty, value >= range.upperBound - (range.upperBound > 12 ? 0.5 : 0.05) { Reason(atMaximum) }
            else if isEnabled, !atMinimum.isEmpty, value <= range.lowerBound { Reason(atMinimum) }
        }
        .modifier(Hinted(title: title))
    }
}

/// A round colour to choose.
struct Swatch: View {
    let colours: [Color]
    let isSelected: Bool
    let title: String
    var symbol: String?
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle().fill(LinearGradient(colors: colours, startPoint: .bottomLeading, endPoint: .topTrailing))
                .overlay(Circle().stroke(Color.primary.opacity(0.18), lineWidth: 1))
                .overlay { if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundColor(.white) } }
                .padding(isSelected ? 4 : 2)
                .overlay { if isSelected { Circle().stroke(Color.primary, lineWidth: 2) } }
                .frame(width: 25, height: 25)
                .contentShape(Circle())
        }
        .buttonStyle(.plain).help(title).accessibilityLabel(title).accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The five colours of the widget theme, or a colour of your own.
struct TintPicker: View {
    let title: String
    @Binding var tint: Tint
    let theme: Theme
    var reset: (() -> Void)?
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let _ = Probe.note(title, isEnabled, ["#FF00C8FF", "#00FF22FF"].map { hex in { tint = Tint(hex: hex) } })
        VStack(alignment: .leading, spacing: 6) {
            SettingTitle(title: title, reset: reset)
            HStack(spacing: 6) {
                ForEach(Role.allCases, id: \.self) { role in
                    Swatch(colours: [Color(hex: theme[role]), Color(hex: theme[role])], isSelected: tint.role == role, title: L("%@ of the theme", role.title)) { tint = Tint(role) }
                }
                Spacer()
                ColorPicker(L("Own colour"), selection: Binding(get: { tint.color(theme) }, set: { tint = Tint(hex: NSColor($0).hex) }))
                    .labelsHidden().help(L("Own colour"))
            }
        }
        .modifier(Hinted(title: title))
    }
}

/// A picture with a name below it, as in Velieko.
struct Card<Picture: View>: View {
    let title: String
    let isSelected: Bool
    /// The widget to explain, with a small button.
    var about: Widget?
    var onRemove: (() -> Void)?
    let choose: () -> Void
    @ViewBuilder let picture: Picture
    @Environment(\.style) private var style
    @Local private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            Button(action: choose) {
                Color.clear.aspectRatio(1.6, contentMode: .fit).overlay(picture)
                    .clipShape(style.shape(0.75))
                    .overlay(style.shape(0.75).strokeBorder(isSelected ? style.accentColor : Color.primary.opacity(isHovered ? 0.35 : 0.12), lineWidth: isSelected ? 3 : 1))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(isSelected ? .isSelected : [])
            .overlay(alignment: .topTrailing) {
                if let onRemove, isHovered {
                    Button(action: onRemove) {
                        Image(systemName: "trash.fill").font(.system(size: 11, weight: .semibold)).foregroundColor(.white)
                            .frame(width: 24, height: 24).background(Circle().fill(Color.black.opacity(0.62)))
                    }
                    .buttonStyle(.plain).padding(6).help(L("Remove")).accessibilityLabel(L("Remove"))
                }
            }
            .overlay(alignment: .bottomTrailing) { if let about { AboutButton(widget: about, onPicture: true, isSeen: isHovered) } }
            if style.showsNames { Text(title).font(.system(size: 12, weight: isSelected ? .semibold : .regular)).lineLimit(1) }
        }
        .onHover { isHovered = $0 }
        .help(title)
    }
}

/// A calm stand-in for the wallpaper.
struct Scene: View {
    let theme: Theme
    var body: some View {
        LinearGradient(colors: [theme.accent, theme.background, theme.accent2].map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Color(white: theme.isDark ? 0.12 : 0.8).opacity(0.55))
    }
}

/// Next to each other, and on the next line when the line is full.
struct Lines: Layout {
    var gap = 6.0

    private func places(_ width: Double, _ subviews: Subviews) -> (places: [CGPoint], size: CGSize) {
        var x = 0.0, y = 0.0, high = 0.0, wide = 0.0, places: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, high) = (0, y + high + gap, 0) }
            places.append(CGPoint(x: x, y: y))
            x += size.width + gap
            (high, wide) = (max(high, size.height), max(wide, x - gap))
        }
        return (places, CGSize(width: wide, height: y + high))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { places(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(bounds.width, subviews).places) { view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified) }
    }
}
