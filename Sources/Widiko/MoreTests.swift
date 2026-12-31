#if DEBUG
import AppKit
import EventKit
import SwiftUI
import ImageIO

/// Tests of what came with keeping desktops: switching, sharing, music, copied texts, files, graphs, and the plant, pet and game.
extension SelfTest {
    static func desktops(_ folder: URL) {
        var player = Presets.widget("Music")
        (player.centerX, player.scale) = (0.7, 1.4)
        player.elements = player.elements.map { var new = $0; if new.kind == .music { new.player = .spotify }; return new }
        let other = player.exchanged(for: Presets.widget("Large player"))
        check("another player in the same place", other.id == player.id && other.centerX == 0.7 && other.scale == 1.4 && other.preset == "Large player" && other.elements.filter { $0.kind == .music }.allSatisfy { $0.player == .spotify } && player.versions.count >= 10)
        var withMine = Document()
        withMine.mine = [player]
        check("a widget that was kept is there after a restart", (try? JSONDecoder().decode(Document.self, from: JSONEncoder().encode(withMine)))?.mine == [player])
        withMine.mine = [player, other]
        withMine.looks = [OwnLook(of: player, name: "A"), OwnLook(of: other, name: "B")]
        var file = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(withMine))) as? [String: Any] ?? [:]
        for key in ["mine", "looks"] { if var list = file[key] as? [Any], !list.isEmpty { list[0] = "broken"; file[key] = list } }
        let skipped = Document.skipped, rest = (try? JSONSerialization.data(withJSONObject: file)).flatMap { try? JSONDecoder().decode(Document.self, from: $0) }
        check("one damaged widget or template of your own does not take the others along, and is told", rest?.mine == [other] && rest?.looks.map(\.name) == ["B"] && Document.skipped == skipped + 2)
        Document.skipped = skipped
        var hidden = player
        hidden.visible = false
        check("a hidden widget that is kept can be seen when it is used again", hidden.kept(as: "Mine").visible && !hidden.kept(as: "Mine").isBehind)
        let dot = NSImage(size: CGSize(width: 100, height: 50), flipped: false) { _ in NSColor.white.setFill(); CGRect(x: 20, y: 10, width: 30, height: 20).fill(); return true }
        let ink = Neighbour.ink(dot, in: CGRect(x: 1000, y: 500, width: 200, height: 100))
        check("empty space around letters does not count", abs(ink.minX - 1040) < 3 && abs(ink.minY - 520) < 3 && abs(ink.width - 60) < 5 && abs(ink.height - 40) < 5)
        let folder = folder.appendingPathComponent("desktops-test")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = Store(folder: folder), desktops = Desktops(folder: folder, store: store)
        store.change { $0.widgets = [Presets.widget("Note"), Presets.widget("Battery")] }
        let work = store.document.widgets
        check("nothing is kept until it is asked", desktops.all.isEmpty && desktops.currentID == nil)
        desktops.saveCurrent()
        let first = desktops.all[0].id
        check("a desktop is kept", desktops.all.count == 1 && desktops.currentID == first && desktops.all[0].widgets == work)
        desktops.saveCurrent()
        check("keeping it twice gives no second one", desktops.all.count == 1)
        desktops.add(copy: false)
        let second = desktops.all[1].id
        check("an empty desktop next to it", store.document.widgets.isEmpty && desktops.currentID == second && desktops.all[0].widgets == work && Set(desktops.all.map(\.name)).count == 2)
        store.change { $0.widgets = [Presets.widget("Moon")]; $0.theme = Theme.all[3] }
        desktops.show(first)
        check("switching keeps the changes of both", store.document.widgets == work && desktops.all[1].widgets.map(\.name) == [Presets.widget("Moon").name] && desktops.all[1].theme == Theme.all[3])
        store.undo()
        check("undo goes back over a switch", desktops.currentID == second && store.document.widgets.count == 1)
        store.redo()
        check("and redo", desktops.currentID == first && store.document.widgets == work)
        store.changeWidget(work[0].id) { $0.name = "Changed" }
        check("the list shows the latest changes", desktops.content(of: desktops.all[0]).widgets[0].name == "Changed")
        store.saveNow()
        desktops.rename(first, String(repeating: "x", count: 100))
        desktops.saveNow()
        let again = Desktops(folder: folder, store: Store(folder: folder))
        check("desktops are the same after a restart", again.all == desktops.all && again.currentID == first && again.all[0].name.count == 60 && !again.isDamaged)

        // By itself
        let calendar = Calendar.current, noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date().addingTimeInterval(3 * 86_400))!
        func at(_ hour: Int, _ minute: Int = 0, _ day: Int = 0) -> Date { calendar.date(byAdding: .day, value: day, to: calendar.date(bySettingHour: hour, minute: minute, second: 0, of: noon)!)! }
        desktops.setStart(first, 9 * 60)
        desktops.setStart(second, 0)
        desktops.check(at(8, 0), isBusy: false)
        check("a time that passed while the Mac was asleep: only the last one counts", desktops.currentID == second)
        desktops.check(at(8, 59), isBusy: false)
        check("not before its time", desktops.currentID == second)
        desktops.check(at(9), isBusy: true)
        check("not while someone is busy", desktops.currentID == second)
        desktops.check(at(9, 1), isBusy: false)
        check("but right after", desktops.currentID == first && !store.canUndo)
        desktops.show(second)
        desktops.check(at(15), isBusy: false)
        check("a choice by hand stays until the next time", desktops.currentID == second)
        desktops.check(at(8, 0, 1), isBusy: false)
        desktops.check(at(9, 30, 1), isBusy: false)
        check("the next day it comes back", desktops.currentID == first)
        desktops.check(at(0, 0, 2), isBusy: false)
        check("midnight is a time as well", desktops.currentID == second)
        desktops.check(at(10, 0, 0), isBusy: false)
        desktops.check(at(10, 30, 0), isBusy: false)
        check("a clock that is put back does no harm", desktops.due(at(10, 30, 0)) == nil && desktops.due(at(9, 0, 1))?.id == first)
        desktops.setStart(first, nil)
        desktops.setStart(second, nil)
        check("without times nothing changes", desktops.due(at(23, 59, 9)) == nil)
        weekdays(desktops, first, second)

        // Removing
        desktops.show(first)
        let kept = store.document.widgets
        desktops.remove(first)
        check("another one takes the place of a removed one", desktops.all.map(\.id) == [second] && desktops.currentID == second)
        desktops.bringBack()
        check("and it can be brought back", desktops.all.map(\.id) == [first, second] && desktops.currentID == first && store.document.widgets == kept && desktops.removed == nil)
        desktops.remove(second)
        desktops.remove(first)
        check("the last one stays on the desktop", desktops.all.isEmpty && store.document.widgets == kept && desktops.currentID == nil)

        try? Data("{ broken".utf8).write(to: folder.appendingPathComponent("desktops.json"))
        let broken = Desktops(folder: folder, store: store)
        check("a damaged list is kept and noticed", broken.isDamaged && broken.all.isEmpty && ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasPrefix("desktops-damaged") })
    }

    /// Work from Monday to Friday, and another one in the weekend.
    private static func weekdays(_ desktops: Desktops, _ work: UUID, _ home: UUID) {
        let calendar = Calendar.current
        // A whole week, a few years from now, so nothing depends on today.
        let monday = calendar.nextDate(after: Date().addingTimeInterval(400 * 86_400), matching: DateComponents(hour: 0, weekday: 2), matchingPolicy: .nextTime)!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.date(byAdding: .day, value: day, to: monday)!)! }
        desktops.setStart(work, 9 * 60)
        desktops.setStart(home, 8 * 60)
        for day in [1, 7] { desktops.toggleDay(day, work) }
        for day in 2...6 { desktops.toggleDay(day, home) }
        func days(_ id: UUID) -> Set<Int> { desktops.all.first { $0.id == id }!.days }
        check("days are chosen one by one", days(work) == [2, 3, 4, 5, 6] && days(home) == [1, 7])
        var shown: [Bool] = []
        for day in 0..<9 { for hour in [7, 8, 9, 12] { desktops.check(at(day, hour, 1), isBusy: false); if hour == 12 { shown.append(desktops.currentID == work) } } }
        check("work on weekdays, home in the weekend", shown == [true, true, true, true, true, false, false, true, true])
        check("Monday starts at nine, not before", { desktops.check(at(13, 12), isBusy: false); desktops.check(at(14, 8, 59), isBusy: false); let before = desktops.currentID; desktops.check(at(14, 9), isBusy: false); return before == home && desktops.currentID == work }())
        desktops.check(at(20, 23), isBusy: false)
        check("asleep for a week: what belongs to that day", desktops.currentID == home)
        let desktop = desktops.all.first { $0.id == work }!
        check("the next time skips the weekend", desktop.moment(after: at(4, 9)) == at(7, 9) && desktop.moment(before: at(6, 12)) == at(4, 9))
        check("two on the same moment are noticed", { var other = SavedDesktop(name: ""); other.starts = 9 * 60; let every = other.collides(with: desktop); other.days = [1, 7]; return every && !other.collides(with: desktop) }())
        for day in 2...6 { desktops.toggleDay(day, work) }
        check("one day always stays", days(work).count == 1)
        for day in 1...7 where !days(work).contains(day) { desktops.toggleDay(day, work) }
        check("all seven is every day", days(work).isEmpty)
        var odd = SavedDesktop(name: "x")
        odd.days = [0, 3, 9, -4]
        check("days that do not exist are left out", (try? JSONDecoder().decode(SavedDesktop.self, from: JSONEncoder().encode(odd)))?.days == [3])
        let old = Data("{\"name\":\"Old\",\"starts\":540,\"widgets\":[]}".utf8)
        check("a desktop from before the days shows every day", (try? JSONDecoder().decode(SavedDesktop.self, from: old)).map { $0.starts == 540 && $0.days.isEmpty } == true)
        // Every hour of a year, also when the clocks change: a time that passed is found, and never one that is still to come.
        let zone = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!; return c }()
        var night = SavedDesktop(name: "x")
        (night.starts, night.days) = (150, [1])
        check("also when the clocks change", (0..<9000).allSatisfy { hour in
            let now = monday.addingTimeInterval(Double(hour) * 3600)
            guard let before = night.moment(before: now, zone), let after = night.moment(after: now, zone) else { return false }
            return before <= now && after > now && now.timeIntervalSince(before) < 7.1 * 86_400 && after.timeIntervalSince(now) < 7.1 * 86_400
        })
        // The example of the owner: the weekend from Friday 20:00, work from Monday 9:00.
        desktops.show(work)
        desktops.setStart(work, 9 * 60)
        desktops.setStart(home, 20 * 60)
        func only(_ days: Set<Int>, _ id: UUID) { for day in 1...7 where !has(desktops, id, day) { desktops.toggleDay(day, id) }; for day in 1...7 where !days.contains(day) { desktops.toggleDay(day, id) } }
        only([2, 3, 4, 5, 6], work)
        only([6], home)
        func shows(_ day: Int, _ hour: Int, _ minute: Int = 0) -> UUID? { desktops.check(at(day, hour, minute), isBusy: false); return desktops.currentID }
        check("the weekend stays until work begins", shows(4, 19, 59) == work && shows(4, 20) == home && shows(5, 12) == home && shows(6, 23) == home && shows(7, 8, 59) == home && shows(7, 9) == work)
        desktops.setEnd(home, 22 * 60, day: 1)
        check("or until its own end, on Sunday", shows(11, 20) == home && shows(12, 22, 30) == home && shows(13, 21, 59) == home && shows(13, 22) == work && shows(14, 9) == work)
        check("the end is in the file", (try? JSONDecoder().decode(SavedDesktop.self, from: JSONEncoder().encode(desktops.all.first { $0.id == home }!))).map { $0.ends == 1320 && $0.endDay == 1 } == true)
        check("asleep during the whole weekend: it does not appear any more", shows(18, 19) == work && shows(21, 8) == work)
        desktops.setStart(home, nil)
        check("without a start there is no end", desktops.all.first { $0.id == home }!.ends == nil)
        desktops.setEnd(work, 17 * 60)
        desktops.show(home)
        check("after work back to what someone chose", shows(28, 8) == home && shows(28, 9) == work && shows(28, 16, 59) == work && shows(28, 17) == home && shows(29, 10) == work && shows(29, 18) == home)
        check("a choice by hand is left alone at the end", { let a = shows(30, 10); desktops.show(home); return a == work && shows(30, 18) == home }())
        let extra = { () -> UUID in desktops.add(copy: false); return desktops.currentID! }()
        desktops.show(home)
        desktops.setStart(extra, 12 * 60)
        desktops.setEnd(extra, 13 * 60)
        check("one inside another goes back to it", shows(35, 10) == work && shows(35, 12, 30) == extra && shows(35, 13) == work && shows(35, 17) == home)
        desktops.setStart(extra, 23 * 60)
        desktops.setEnd(extra, 2 * 60)
        check("over midnight", shows(35, 23) == extra && shows(36, 1, 59) == extra && shows(36, 2) == home)
        desktops.setStart(extra, 12 * 60)
        desktops.setEnd(extra, 13 * 60)
        _ = shows(41, 11)
        _ = shows(41, 12)
        let chosen = desktops.currentID
        desktops.remove(home)
        check("what someone chose is gone: it stays as it is", chosen == extra && shows(41, 13) == extra)
        desktops.bringBack()
        desktops.show(home)
        desktops.remove(extra)
        desktops.forgetRemoved()
        desktops.setStart(work, nil)
        desktops.setStart(home, nil)
    }

    private static func has(_ desktops: Desktops, _ id: UUID, _ day: Int) -> Bool { desktops.all.first { $0.id == id }!.appears(on: day) }

    /// Appointments that are over, calendars that are left out, and reminders that are ticked off. Never touches the real ones.
    static func ticking() {
        let agenda = Agenda.shared, now = Date(), real = agenda.complete
        let items = [Agenda.Item(title: "Over", date: now.addingTimeInterval(-7200), colour: "", end: now.addingTimeInterval(-1), calendar: "a"), .init(title: "Busy", date: now.addingTimeInterval(-60), colour: "", end: now.addingTimeInterval(60), calendar: "a"),
                     .init(title: "Holiday", date: now, isAllDay: true, colour: "", end: now.addingTimeInterval(9000), calendar: "b"), .init(title: "Later", date: now.addingTimeInterval(99), colour: "", end: now.addingTimeInterval(999), calendar: "a")]
        check("what is over goes away at once", Agenda.shown(items, now: now, without: []).map(\.title) == ["Busy", "Holiday", "Later"] && Agenda.shown(items, now: now.addingTimeInterval(61), without: []).map(\.title) == ["Holiday", "Later"])
        check("a calendar can be left out", Agenda.shown(items, now: now, without: ["b"]).map(\.title) == ["Busy", "Later"])
        var done: [String] = []
        agenda.complete = { done.append($0) }
        agenda.pretend([.init(title: "A", colour: "", id: "1"), .init(title: "B", colour: "", id: "2"), .init(title: "C", colour: "", id: "3")])
        agenda.tick("1")
        agenda.tick("2")
        agenda.tick("2")
        agenda.tick("")
        check("ticked, and one taken back", agenda.ticked == ["1"] && agenda.reminders.count == 3 && done.isEmpty)
        agenda.finishNow()
        check("then only that one is done", done == ["1"] && agenda.reminders.map(\.id) == ["2", "3"] && agenda.ticked.isEmpty)
        // On, off and on again: the first wait must not end the second one.
        let wait = agenda.wait
        var pending: [DispatchWorkItem] = []
        agenda.wait = { pending.append($0) }
        for _ in 0..<3 { agenda.tick("2") }
        pending.first?.perform()
        let early = done.contains("2") || agenda.ticked != ["2"]
        pending.last?.perform()
        check("ticked again, a reminder waits the whole time again", pending.count == 2 && !early && done == ["1", "2"] && agenda.ticked.isEmpty)
        agenda.wait = wait
        // Answers of macOS that come in another order than they were asked.
        let old = Agenda.Item(title: "Old", colour: "", id: "2"), new = Agenda.Item(title: "C", colour: "", id: "3")
        for type in [EKEntityType.event, .reminder] {
            func shown() -> [Agenda.Item] { type == .event ? agenda.events : agenda.reminders }
            let one = agenda.question(type), two = agenda.question(type), three = agenda.question(type)
            agenda.answer(two, type, [new])
            agenda.answer(one, type, [old, new])
            let stays = shown() == [new]
            agenda.answer(three, type, [])
            check("an older answer never replaces a newer one", stays && shown().isEmpty)
        }
        agenda.pretend([old, new])
        let slow = agenda.question(.reminder)
        agenda.tick("2")
        agenda.finishNow()
        agenda.answer(slow, .reminder, [old, new])
        check("what was just done does not come back for a moment", agenda.reminders == [new])
        let message = Store.shared.message
        agenda.complete = { _ in throw CocoaError(.fileWriteNoPermission) }
        agenda.tick("3")
        agenda.finishNow()
        check("one that cannot be changed stays, and says so", agenda.reminders.map(\.id) == ["3"] && agenda.ticked.isEmpty && Store.shared.message != message)
        Store.shared.message = message
        agenda.complete = real
        agenda.pretend([])
        let allowed = agenda.isAllowed
        agenda.pretend([.init(title: "A", colour: "", id: "1")])
        agenda.isAllowed = { _ in false }
        agenda.checkPermissions([.reminder])
        check("taken away in System Settings: it says so, and shows nothing old", agenda.refused.contains(.reminder) && agenda.reminders.isEmpty)
        agenda.isAllowed = { _ in nil }
        agenda.checkPermissions([.reminder])
        let waits = agenda.refused.contains(.reminder)
        agenda.isAllowed = { _ in true }
        agenda.checkPermissions([.reminder])
        check("allowed after all: it works again without a restart", waits && !agenda.refused.contains(.reminder))
        agenda.isAllowed = allowed
        var widget = Presets.widget("Reminders")
        widget.elements[1].hiddenCalendars = ["x"]
        check("which lists stays after a restart, and is not shared", (try? JSONDecoder().decode(Widget.self, from: JSONEncoder().encode(widget)))?.elements[1].hiddenCalendars == ["x"] && widget.withSafeButtons().elements[1].hiddenCalendars.isEmpty)
        widget.click = nil
        check("a list can always be ticked off", widget.isInteractive)
        let web = Presets.widget("Music on the web").elements
        check("other music services open with a click", ["SoundCloud", "Deezer"].allSatisfy { name in web.contains { $0.text == name } } && web.allSatisfy { $0.click.website?.scheme == "https" })
    }

    /// A click opens what belongs to a widget, and anything else someone chooses. Nothing is really opened here.
    static func opening() {
        func app(_ name: String) -> MatchingApp? { let widget = Presets.widget(name); return widget.click?.action == .matching ? widget.matchingApp : nil }
        check("the calendar, the reminders and the Mac open their own app", app("Appointments") == .calendar && app("Month calendar") == .calendar && app("Reminders") == .reminders && app("Battery") == .battery && app("System") == .activity)
        check("a clock and a note open nothing by themselves", ["Clock", "Clock with date", "Clock with hands", "Note"].allSatisfy { Presets.widget($0).click == nil } && Presets.widget("Clock").matchingApp == .clock)
        check("the weather keeps the link to its source", Presets.widget("Weather now").click == Weather.link)
        check("only widgets that open something wait for the mouse", Presets.all.allSatisfy { $0.widget.click == nil || $0.widget.isInteractive })
        check("the apps are on this Mac", MatchingApp.allCases.allSatisfy { $0.target != nil } && MatchingApp.calendar.app?.lastPathComponent != "CalendarFileHandler.app")
        var widget = Presets.widget("Appointments")
        widget.elements = []
        check("without the part there is nothing to open", !widget.opensOnClick && !widget.isInteractive && widget.clickTitle == nil)
        widget.click = Click(.website, "example.com/page")
        check("a website of your own", widget.opensOnClick && widget.clickTitle == L("Open %@", "example.com"))
        widget = Presets.widget("Appointments")
        check("what it opens stays after a restart", (try? JSONDecoder().decode(Widget.self, from: JSONEncoder().encode(widget)))?.click == Click(.matching))
        check("and may be shared", Click(.matching).isSafeToShare && !Click(.matching, "/x").isSafeToShare)
    }

    /// Keep a step, try anything, and go back.
    static func steps(_ folder: URL) {
        let folder = folder.appendingPathComponent("steps-test"), editor = Editor.shared, store = Store.shared, old = store.document, shared = SavedSteps.shared
        store.change { $0.widgets = [Presets.widget("Note"), Presets.widget("Battery")] }
        let id = store.document.widgets[0].id, other = store.document.widgets[1].id
        editor.widgetID = id
        editor.isEditing = true
        check("no step before it is kept", shared.kept(of: editor.widget!) == nil && editor.canKeepStep)
        store.changeWidget(id) { $0.backdrop.cornerRadius = 7 }
        editor.keepStep()
        let kept = editor.widget!
        for _ in 0..<150 { editor.surprise(id) }
        editor.addElement(.moon)
        store.changeWidget(id) { ($0.centerX, $0.centerY, $0.name) = (0.3, 0.4, "Other") }
        editor.exchange(id, for: Presets.widget("Clock"))
        editor.backToStep(id)
        var here = kept
        (here.centerX, here.centerY) = (0.3, 0.4)
        check("back to the step, also after 150 surprises, in its own place", editor.widget == here && shared.kept(of: here) == here && editor.element == nil)
        store.undo()
        check("going back can be undone", editor.widget != here)
        check("another widget has a step of its own", shared.kept(of: store.widget(other)!) == nil)
        editor.isEditing = false
        editor.pickWidgets([id, other])
        check("not for several at once", !editor.canKeepStep)
        let first = SavedSteps(folder: folder)
        first.keep(kept)
        first.saveNow()
        let again = SavedSteps(folder: folder)
        check("a step is there after a restart", again.kept(of: kept) == kept && !again.isDamaged)
        again.prune(keeping: [])
        check("a removed widget is forgotten", again.all.isEmpty)
        try? Data("{ broken".utf8).write(to: folder.appendingPathComponent("steps.json"))
        check("damaged steps are noticed and kept", SavedSteps(folder: folder).isDamaged && ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasPrefix("steps-damaged") })
        shared.prune(keeping: [])
        store.change { $0 = old }
        editor.chooseNothing()
        store.forgetHistory()
    }

    static func damage(_ folder: URL) {
        let folder = folder.appendingPathComponent("damage-test"), files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        check("a first start is no damage", !AppSettings(folder: folder).isDamaged && !Live(folder: folder).isDamaged)
        for name in ["settings", "contents"] { try? Data("{ broken".utf8).write(to: folder.appendingPathComponent(name + ".json")) }
        let settings = AppSettings(folder: folder)
        check("damaged settings and notes are noticed", settings.isDamaged && settings.values.knowsBasics && Live(folder: folder).isDamaged)
        let kept = (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
        check("and a copy is kept", ["settings-damaged", "contents-damaged"].allSatisfy { name in kept.contains { $0.hasPrefix(name) } })
        let live = Live(folder: folder), later = AppSettings(folder: folder)
        live.saveNow()
        later.saveNow()
        check("told once: the next start is normal", !AppSettings(folder: folder).isDamaged && !Live(folder: folder).isDamaged)
        Translations.use(AppSettings.shared.values.language)
    }

    static func saving(_ folder: URL) {
        let file = folder.appendingPathComponent("saver-test/list.json"), files = FileManager.default
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        var value = 0, written = 0, problems = 0
        let saver = Saver(file, delay: 0.1) { written += 1; return Data("\(value)".utf8) } onProblem: { _ in problems += 1 }
        for number in 1...1000 { value = number; saver.soon() }
        wait(0.3)
        check("a thousand changes are written once, with the last value", written == 1 && (try? String(contentsOf: file, encoding: .utf8)) == "1000")
        value = 7; saver.soon(); saver.finish(); saver.finish()
        check("quitting writes what waits, once", written == 2 && (try? String(contentsOf: file, encoding: .utf8)) == "7")
        try? files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: file.deletingLastPathComponent().path)
        for _ in 0..<5 { value += 1; saver.soon(); wait(0.15) }
        check("a problem is told once", problems == 1 && saver.isWaiting)
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.deletingLastPathComponent().path)
        wait(Saver.patience + 0.3)
        check("and it is written after all", (try? String(contentsOf: file, encoding: .utf8)) == "12" && !saver.isWaiting)
        written = 0
        let steady = Saver(file, delay: 0.1, keepsPace: true) { written += 1; return Data() }
        for _ in 0..<10 { steady.soon(); wait(0.05) }
        check("some are also written while the changes go on", written >= 2 && written <= 6)
    }

    static func sharing(_ folder: URL) {
        let screens = [(key: "one", size: CGSize(width: 1440, height: 900)), (key: "two", size: CGSize(width: 1920, height: 1080))]
        let photo = folder.appendingPathComponent("share.png")
        let paint = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        try? NSBitmapImageRep(cgImage: paint.makeImage()!).representation(using: .png, properties: [:])?.write(to: photo)
        let name = Images.add(photo) ?? ""
        var desktop = SavedDesktop(name: "Mine")
        desktop.theme = Theme.all[2]
        desktop.widgets = Presets.all.map(\.widget)
        var special = Presets.widget("Photo")
        special.screen = "two"
        special.elements[0].photos = [name]
        special.click = Click(.file, "/Users/someone/secret.txt")
        special.elements.append(Presets.element(.button, 0, 0, 40, 40) { $0.action = .shortcut; $0.target = "Private" })
        special.elements.append(Presets.element(.button, 0, 0, 40, 40) { $0.action = .website; $0.target = "example.com" })
        desktop.widgets.append(special)
        guard let file = try? SharedFile(desktop, screens: screens), let data = try? file.data(), let read = try? SharedFile.read(data) else { return check("a desktop can be shared", false) }
        let new = read.unpacked(screens: screens), last = new.widgets.last!
        check("a shared desktop comes back whole", new.name == "Mine" && new.theme == desktop.theme && new.widgets.count == desktop.widgets.count && zip(new.widgets, desktop.widgets).allSatisfy { $0.elements.count == $1.elements.count && $0.name == $1.name && $0.backdrop.shape == $1.backdrop.shape })
        check("with new ids", Set(new.widgets.map(\.id)).isDisjoint(with: desktop.widgets.map(\.id)) && Set(new.widgets.flatMap(\.elements).map(\.id)).isDisjoint(with: desktop.widgets.flatMap(\.elements).map(\.id)))
        check("photos go along, as new copies", last.elements[0].photos.count == 1 && last.elements[0].photos != [name] && Images.url(last.elements[0].photos[0]) != nil && last.screen == "two")
        check("nothing about this Mac goes along", last.click == nil && last.elements.map(\.target).allSatisfy { $0 != "Private" } && last.elements.last?.target == "example.com" && data.range(of: Data("secret.txt".utf8)) == nil && data.range(of: Data("Private".utf8)) == nil && data.range(of: Data("two".utf8)) == nil)
        let large = read.unpacked(screens: [(key: "big", size: CGSize(width: 2160, height: 1350))])
        check("it takes the size of another screen", abs(large.widgets[0].scale - min(Widget.scales.upperBound, desktop.widgets[0].scale * 1.5)) < 0.001)

        func fails(_ problem: SharedFile.Problem, _ change: (inout SharedFile) -> Void) -> Bool {
            var bad = file
            change(&bad)
            guard let data = try? bad.data() else { return false }
            do { _ = try SharedFile.read(data); return false } catch { return error as? SharedFile.Problem == problem }
        }
        check("a file of a newer Widiko says so", fails(.newer) { $0.format = 99 })
        check("a file without a widget is refused", fails(.unreadable) { $0.isWidget = true; $0.widgets = [] })
        for path: WritableKeyPath<Widget, Double> in [\.centerX, \.scale, \.width, \.elements[0].width, \.elements[0].x, \.elements[0].opacity, \.elements[0].rotation, \.backdrop.opacity] {
            for number in [Double.nan, .infinity] {
                var odd = file
                odd.widgets[1][keyPath: path] = number
                let back = (try? odd.data()).flatMap { try? SharedFile.read($0) }
                if let widget = back?.widgets[1], !widget[keyPath: path].isFinite { check("a number that is no number is refused: \(path)", false) }
            }
        }
        check("nonsense is refused", (try? SharedFile.read(Data("nonsense".utf8))) == nil && (try? SharedFile.read(Data())) == nil)
        var huge = file
        huge.widgets = (0..<300).map { _ in special }
        huge.widgets[0].elements = (0..<500).map { _ in Presets.element(.text, 1e9, -1e9, 1e12, -5) { $0.fontSize = 1e9; $0.blur = 1e6; $0.text = String(repeating: "a", count: 100_000) } }
        huge.images = [name: Data("not a photo".utf8), "../../evil.png": Data("x".utf8)]
        huge.widgets[0].elements[1].photos = ["../../evil.png"]
        if let data = try? huge.data(), let read = try? SharedFile.read(data) {
            let part = read.widgets[0].elements[0], result = read.unpacked(screens: screens)
            check("too much and too large is cut off", read.widgets.count == 200 && read.widgets[0].elements.count == 100 && part.width <= 4000 && part.height >= 1 && part.fontSize <= 1000 && part.blur <= 200 && part.text.count == 5000)
            check("photos that are none are left out", result.widgets.allSatisfy { $0.images.isEmpty })
        } else { check("a file that is too full can be read", false) }
        let dots = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 100, pixelsHigh: 50, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:])
        if let source = dots.flatMap({ CGImageSourceCreateWithData($0 as CFData, nil) }) {
            check("a picture with too many points is not opened", Images.isWithinReason(source) && Images.isWithinReason(source, 5000) && !Images.isWithinReason(source, 4999))
        } else { check("a small picture can be made", false) }
        // A file of 1 MB that is a picture of 100 000 by 100 000 points.
        if let bomb = ProcessInfo.processInfo.environment["WIDIKO_BOMB"].flatMap({ try? Data(contentsOf: URL(fileURLWithPath: $0)) }) {
            var trap = file
            (trap.widgets, trap.images) = ([Presets.widget("Photo")], ["trap.png": bomb])
            trap.widgets[0].backdrop.image = "trap.png"
            let start = Date(), shared = (try? trap.data()).flatMap { try? SharedFile.read($0) }
            check("a picture that would fill the memory is left out", shared?.widgets[0].backdrop.image == "trap.png" && shared?.unpacked(screens: screens).widgets[0].images.isEmpty == true && Music.picture(bomb) == nil && Date().timeIntervalSince(start) < 1)
        }
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "https://name:pass@example.com"] { check("no button to \(bad)", !Click(.website, bad).isSafeToShare) }
        check("no button that runs something", !Click(.app, "/Applications/../tmp/x.app").isSafeToShare && !Click(.app, "/tmp/x.app").isSafeToShare && !Click(.file, "~/x.sh").isSafeToShare && Click(.app, "/System/Applications/Notes.app").isSafeToShare && Click(.file, "~/Downloads").isSafeToShare)
        for image in Set([name] + last.images) { if let url = Images.url(image) { try? FileManager.default.removeItem(at: url) } }
    }

    static func closeAtHand(_ folder: URL) {
        // Music, without playing or asking anything.
        let music = Music()
        music.hear(["Player State": "Playing", "Name": "A", "Artist": "B"], .spotify)
        check("the song that plays", music.player(.any) == .spotify && music.tracks[.spotify] == Music.Track(title: "A", artist: "B", album: "", isPlaying: true))
        music.hear(["Player State": "Paused", "Name": "A", "Artist": "B"], .spotify)
        check("a paused song stays", music.player(.any) == .spotify && music.tracks[.spotify]?.isPlaying == false)
        music.hear(["Player State": "Stopped"], .spotify)
        music.hear([:], .spotify)
        check("nothing after stopping", music.tracks[.spotify] == nil)

        // Covers
        check("covers only come from Spotify itself", Music.coverAddress("https://i.scdn.co/image/ab67")?.absoluteString == "https://i.scdn.co/image/ab67" && Music.coverAddress("http://i.scdn.co/image/ab67\n")?.scheme == "https"
            && ["", "missing value", "https://example.com/a", "https://scdn.co.example.com/a", "https://evilscdn.co/a", "file:///etc/passwd", "https://a:b@i.scdn.co/a", "https://i.scdn.co:8080/a", "spotify:image:1"].allSatisfy { Music.coverAddress($0) == nil })
        check("only a real song is looked up", Music.songAddress("spotify:track:4uLU6hMCjMI75M1A2tKUQC")?.absoluteString == "https://open.spotify.com/oembed?url=spotify:track:4uLU6hMCjMI75M1A2tKUQC"
            && ["", "spotify:local:a:b:c:1", "spotify:track:short", "spotify:track:4uLU6hMCjMI75M1A2tKUQC&a=b", "spotify:track:4uLU6hMCjMI75M1A2tKUQC\n", "https://example.com"].allSatisfy { Music.songAddress($0) == nil })
        check("a cover that is no picture is none", Music.picture(Data("x".utf8)) == nil && Music.picture(Data()) == nil)
        covers()
        #if DEBUG
        // By hand, with a real address: it is the only test that needs the internet.
        if let song = ProcessInfo.processInfo.environment["WIDIKO_SONG"] {
            let music = Music()
            music.setActive(false, covers: true)
            music.hear(["Player State": "Playing", "Name": "A", "Artist": "B", "Track ID": song], .spotify)
            for _ in 0..<100 where music.behind[.spotify] == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            check("a real song shows its cover without permission", (music.behind[.spotify]?.image.size.width ?? 0) >= 600)
        }
        if let address = ProcessInfo.processInfo.environment["WIDIKO_COVER"].flatMap(Music.coverAddress) {
            if case let .picture(picture) = Music.load(address) { check("a real cover", picture.representations.first.map { $0.pixelsWide > 200 && $0.pixelsWide <= 800 } == true) } else { check("a real cover", false) }
        }
        #endif

        // A clipboard of our own, never the one of the user.
        let board = NSPasteboard(name: .init("widiko-test-\(UUID())")), clipboard = Clipboard(board)
        defer { board.releaseGlobally() }
        func put(_ text: String, _ type: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let type { board.setString("", forType: .init(type)) }
            clipboard.read()
        }
        put("one"); put("two"); put("one")
        check("copied texts, the last one first and never twice", clipboard.texts == ["one", "two"])
        put("password", "org.nspasteboard.ConcealedType")
        put("  \n ")
        put(String(repeating: "x", count: 60_000))
        check("passwords, empty and endless texts are left out", clipboard.texts == ["one", "two"])
        clipboard.copy("two")
        check("copying again", clipboard.texts == ["two", "one"] && board.string(forType: .string) == "two")
        for number in 0..<50 { put("text \(number)") }
        check("the list stays short", clipboard.texts.count == Clipboard.most && clipboard.texts[0] == "text 49")
        clipboard.setActive(true)
        clipboard.setActive(false)
        check("without a widget it forgets everything", clipboard.texts.isEmpty)
        clipboard.setActive(true)
        clipboard.copy("kept")
        clipboard.setActive(true, sleeps: true)
        let kept = clipboard.texts
        clipboard.setActive(true)
        check("the list stays while the screen is off", kept == ["kept"] && clipboard.texts == kept)
        clipboard.setActive(true, sleeps: true)
        clipboard.setActive(false, sleeps: true)
        check("a widget that goes while the screen is off", clipboard.texts.isEmpty)
        let whole = Date(timeIntervalSinceReferenceDate: 0), some = Date(timeIntervalSinceReferenceDate: 100.4)
        let ticks = Array(Seconds(from: whole, isPaused: false).entries(from: some, mode: .normal).prefix(3)).map(\.timeIntervalSinceReferenceDate), still = Array(Seconds(from: whole, isPaused: true).entries(from: some, mode: .normal).prefix(3))
        check("seconds tick at whole seconds, and stand still behind other windows", ticks.suffix(2) == [101, 102] && still == [some])
        let turns = Array(Seconds(from: whole, by: 5, isPaused: false).entries(from: some, mode: .normal).prefix(3)).map(\.timeIntervalSinceReferenceDate)
        check("a quick album changes at its own pace, and rests behind other windows as well", turns.suffix(2) == [105, 110] && Array(Seconds(from: whole, by: 5, isPaused: true).entries(from: some, mode: .normal).prefix(3)) == [some])
        // The list to look at is made once; what goes to the desktop is never the same one twice.
        let first = Presets.shown, second = Presets.shown, fresh = Presets.all, id0 = UUID()
        func bare(_ widget: Widget) -> Widget { var new = widget; new.id = id0; for index in new.elements.indices { new.elements[index].id = id0 }; return new }
        check("the list of ready-made widgets keeps its pictures", first.map(\.widget) == second.map(\.widget))
        check("and is the same as a new one", first.map(\.id) == fresh.map(\.id) && zip(first, fresh).allSatisfy { bare($0.widget) == bare($1.widget) })
        check("and so do the examples of the styles", WidgetStyle.allCases.allSatisfy { StylePicker.example($0, Theme()) == StylePicker.example($0, Theme()) })
        let one = first[1].widget.copied(), two = first[1].widget.copied(), swapped = one.exchanged(for: first[2].widget)
        check("two of the same get their own contents", one.id != two.id && Set(one.elements.map(\.id)).isDisjoint(with: two.elements.map(\.id)) && Set(swapped.elements.map(\.id)).isDisjoint(with: first[2].widget.elements.map(\.id)))

        // Files
        let live = Live(folder: folder.appendingPathComponent("shelf")), id = UUID(), files = FileManager.default
        let old = folder.appendingPathComponent("letter.txt"), moved = folder.appendingPathComponent("other name.txt")
        try? Data("x".utf8).write(to: old)
        live.put([old, old, URL(string: "https://example.com")!], id)
        live.put([old], id)
        check("a file is put on a widget once", live.files(id).map(\.path) == [old.path])
        try? files.moveItem(at: old, to: moved)
        live.findFiles(id)
        check("a file with another name is found", live.files(id).map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["other name.txt"])
        try? files.removeItem(at: moved)
        live.findFiles(id)
        check("a file that is gone stays in the list, as gone", live.files(id).count == 1 && live.files(id)[0].found == nil)
        live.put((0..<80).map { folder.appendingPathComponent("\($0)") }, id)
        check("not more than fits", live.files(id).count == Live.mostFiles)

        // The plant
        let now = Date()
        func days(_ range: Range<Int>) -> [Set<String>] { [Set(range.map { Live.day(now, $0) })] }
        check("a plant grows with habits", Plant.growth([Set<String>](), now: now) == 0 && Plant.growth(days(0..<7), now: now) > 0.3 && Plant.growth(days(0..<21), now: now) == 1 && Plant.growth(days(0..<30), now: now) == 1)
        check("and asks for water after three days", !Plant.isThirsty([Set<String>](), now: now) && !Plant.isThirsty(days(3..<9), now: now) && Plant.isThirsty(days(4..<9), now: now))
        func hour(_ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now)! }
        check("a pet sleeps at night", PetView.sleeps(hour(22)) && PetView.sleeps(hour(6)) && !PetView.sleeps(hour(7)) && !PetView.sleeps(hour(21)))

        // The game
        check("the Mac wins and stops you", Board(cells: [2, 2, 0, 1, 1, 0, 0, 0, 0]).reply() == 2 && Board(cells: [1, 1, 0, 0, 2, 0, 0, 0, 0]).reply() == 2)
        check("every game ends well", (0..<300).allSatisfy { round in
            var board = Board(), turn = round % 2 + 1
            while !board.isOver {
                guard let choice = turn == 1 ? board.free.randomElement() : board.reply(), board.cells[choice] == 0 else { return false }
                board.cells[choice] = turn
                turn = 3 - turn
            }
            return board.reply() == nil || board.winner != 0
        })
    }

    /// Several parts of a widget at once.
    static func several() {
        let editor = Editor.shared, store = Store.shared, old = store.document
        var widget = Widget(name: "Several")
        (widget.width, widget.height) = (300, 200)
        widget.elements = [Presets.element(.text, 10, 20, 60, 20) { $0.text = "A"; $0.fontSize = 14 }, Presets.element(.text, 100, 50, 80, 30) { $0.text = "B"; $0.fontSize = 14 }, Presets.element(.symbol, 240, 90, 40, 40), Presets.element(.gradient, 0, 0, 300, 200)]
        widget.elements.swapAt(0, 3)
        store.change { $0.widgets = [widget] }
        editor.widgetID = widget.id
        editor.isEditing = true
        var now: [Element] { store.document.widgets[0].elements }
        let back = now[0].id, symbol = now[2].id, a = now[3].id, b = now[1].id
        editor.click(a, adds: false)
        editor.click(b, adds: true)
        check("two parts are chosen", editor.chosenIDs == [a, b] && editor.element?.id == a)
        editor.click(a, adds: true)
        check("and one of them is let go", editor.chosenIDs == [b] && editor.elementID == b)
        editor.click(b, adds: true)
        check("and the last one too", editor.chosen.isEmpty && editor.elementID == nil)
        check("a box around parts leaves what fills the widget", store.document.widgets[0].parts(in: CGRect(x: 0, y: 0, width: 190, height: 90)) == [a, b] && store.document.widgets[0].parts(in: CGRect(x: -5, y: -5, width: 320, height: 220)).count == 4)

        editor.pick([a, b, symbol])
        var before = store.document
        editor.move(editor.starts, x: -500, y: 3, group: "test")
        check("moving stops together at the edge", now[3].x == -30 && now[1].x == 60 && now[2].x == 200 && now[3].y == 23 && now[0].x == 0)
        store.undo()
        check("and is undone in one go", store.document == before)
        editor.line(y: 0.5)
        check("in line with each other", Set([a, b, symbol].map { id in now.first { $0.id == id }!.frame.midY }) == [75])
        editor.line(x: 1)
        check("on the right", Set([a, b, symbol].map { id in now.first { $0.id == id }!.frame.maxX }) == [280])
        store.undo(); store.undo()
        editor.spread(vertical: false)
        let gaps = (now[1].frame.minX - now[3].frame.maxX, now[2].frame.minX - now[1].frame.maxX)
        check("the same space between them", abs(gaps.0 - gaps.1) < 0.01 && now[3].x == 10 && now[2].x == 240)
        store.undo()
        editor.centre(vertical: false)
        check("together in the middle", abs(Editor.around(editor.chosen).midX - 150) < 0.01 && now[1].x - now[3].x == 90)
        store.undo()
        check("every step back", store.document == before)

        editor.pick([a, b])
        editor.changeTexts("font") { $0.font = "serif" }
        editor.changeParts(editor.chosenIDs) { $0.opacity = 0.5 }
        check("only the chosen parts change", now[3].font == "serif" && now[1].opacity == 0.5 && now[2].opacity == 1 && now[0].opacity == 1)
        editor.duplicateElement()
        check("copies are chosen", now.count == 6 && editor.chosen.count == 2 && editor.chosenIDs.isDisjoint(with: [a, b]) && editor.chosen.map(\.text).sorted() == ["A", "B"])
        editor.removeElement()
        check("and removed together", now.count == 4 && editor.chosen.isEmpty)
        store.undo()
        check("one undo brings both back", now.count == 6)
        editor.copiedLook = now[0]
        editor.pickAll()
        check("everything", editor.chosen.count == 6)
        store.changeWidget(widget.id) { $0.elements = [$0.elements[0]] }
        check("parts that are gone are not chosen", editor.chosen.map(\.id) == [back])
        before = store.document
        editor.spread(vertical: true)
        check("one part has nothing to spread", store.document == before)
        editor.widgetID = nil
        check("another widget lets go", editor.others.isEmpty && editor.elementID == nil)
        editor.isEditing = false
        editor.copiedLook = nil
        store.change { $0 = old }
    }

    private static func layers() {
        func at(_ name: String, _ x: Double) -> Widget { var new = Presets.widget(name); (new.centerX, new.centerY, new.scale) = (x, 0.5, 1); return new }
        let screen = NSScreen.screens.first?.frame.width ?? 1440
        let photo = at("Photo", 0.5), clock = at("Clock with date", 0.5), song = at("Music", 0.5), far = at("Moon", 0.5 - 700 / screen)
        let all = [song, photo, far, clock]
        check("what can be clicked lies on top at first", ![photo, clock, far].contains(where: \.isInteractive) && Layers.order(all).map(\.id) == [photo, far, clock, song].map(\.id) && Layers.raised(all) == [song.id])
        let first = Layers.moved(clock.id, up: true, in: all)
        check("a clock can lie on a music widget", Layers.order(first).last?.id == clock.id && Layers.raised(first) == [song.id, clock.id] && Layers.neighbour(of: clock.id, up: true, in: first) == nil)
        let second = Layers.moved(clock.id, up: false, in: first)
        check("and back below it", Layers.order(second).map(\.id) == Layers.order(all).map(\.id) && Layers.raised(second) == [song.id] && second.allSatisfy { !$0.isLifted })
        let low = Layers.moved(clock.id, up: false, in: second)
        check("a step passes the next one it overlaps, not one far away", Layers.order(low).map(\.id) == [clock, photo, far, song].map(\.id))
        check("a widget on its own goes nowhere", Layers.moved(far.id, up: true, in: all) == all && Layers.moved(far.id, up: false, in: all) == all && Layers.moved(UUID(), up: true, in: all) == all)
        let reread = (try? JSONEncoder().encode(first)).flatMap { try? JSONDecoder().decode([Widget].self, from: $0) }
        check("the order is saved", reread.map { Layers.order($0).map(\.id) } == Layers.order(first).map(\.id))
        var away = first
        away[away.firstIndex { $0.id == clock.id }!].centerX = far.centerX
        check("dragged off it, it is below the desktop icons again", Layers.raised(away) == [song.id])
    }

    private static func stacks() {
        func at(_ name: String, _ x: Double, _ y: Double = 0.5) -> Widget { var new = Presets.widget(name).copied(); (new.centerX, new.centerY) = (x, y); return new }
        let store = Store.shared, editor = Editor.shared, bundles = Bundles.shared, kept = store.document, chosen = editor.widgetID
        defer { store.change { $0 = kept }; editor.chooseNothing(); editor.widgetID = chosen }
        func now(_ id: UUID) -> Widget { store.widget(id)! }
        func shown() -> Set<UUID> { Set(Desktop.present(store.document.widgets).map(\.id)) }
        let clock = at("Clock", 0.3), moon = at("Moon", 0.5), song = at("Music", 0.7), photo = at("Photo", 0.6, 0.2)
        store.change { $0.widgets = [clock, moon, song, photo] }

        editor.widgetID = moon.id
        editor.makeStack([clock.id, moon.id, song.id])
        let stack = now(moon.id).stack!
        check("a stack is on the place of the chosen one, which shows", shown() == [moon.id, photo.id] && [clock, song].allSatisfy { now($0.id).centerX == now(moon.id).centerX && now($0.id).stack == stack } && now(clock.id).isInteractive)
        bundles.step(stack.id, by: 1)
        check("the next one shows", shown() == [song.id, photo.id])
        bundles.step(stack.id, by: 1)
        check("after the last comes the first", shown() == [clock.id, photo.id])
        bundles.scroll(stack.id, x: 0, y: -10, starts: true, ends: false, glides: false, isPrecise: true)
        let small = shown()
        for _ in 0..<9 { bundles.scroll(stack.id, x: 0, y: -20, starts: false, ends: false, glides: false, isPrecise: true) }
        bundles.scroll(stack.id, x: 0, y: 0, starts: false, ends: true, glides: false, isPrecise: true)
        for _ in 0..<9 { bundles.scroll(stack.id, x: 0, y: -40, starts: false, ends: false, glides: true, isPrecise: true) }
        check("one swipe is one widget, and gliding on is none", small == [clock.id, photo.id] && shown() == [moon.id, photo.id])
        let date = Date()
        for step in 0..<4 { bundles.scroll(stack.id, x: 0, y: 1, starts: false, ends: false, glides: false, isPrecise: false, now: date.addingTimeInterval(Double(step) * 0.05)) }
        check("a fast wheel does not run through them, and up goes back", shown() == [clock.id, photo.id])
        store.changeWidget(clock.id) { $0.centerX = 0.4; $0.stack?.every = 30 }
        check("a stack moves and changes as one", [clock, moon, song].allSatisfy { now($0.id).centerX == 0.4 && now($0.id).stack?.every == 30 })
        let reread = (try? JSONEncoder().encode(store.document)).flatMap { try? JSONDecoder().decode(Document.self, from: $0) }
        check("a stack is saved", reread?.widgets == store.document.widgets)
        store.changeWidget(clock.id) { $0.visible = false }
        check("hidden as one", shown() == [photo.id])
        store.undo()
        let copies = store.document.widgets.copiedTogether()
        check("a copied desktop has a stack of its own", Set(copies.compactMap { $0.stack?.id }).count == 1 && copies[0].stack?.id != stack.id && copies.filter { $0.stack != nil }.count == 3 && now(clock.id).copied().stack == nil)
        editor.leaveStack(clock.id)
        check("taken out, it lies next to the stack", now(clock.id).stack == nil && !Desktop.frame(of: now(clock.id)).intersects(Desktop.frame(of: Bundles.top(of: stack.id, in: store.document.widgets)!)))
        editor.remove(moon.id)
        check("one is not a stack", now(song.id).stack == nil && shown() == [clock.id, song.id, photo.id])
        store.undo()

        // A stack and a photo in a folder.
        editor.chooseNothing()
        editor.putInFolder([Bundles.top(of: stack.id, in: store.document.widgets)!.id, photo.id])
        let tile = store.document.widgets.first(where: \.isFolder)!
        check("a closed folder hides what is in it", shown() == [clock.id, tile.id] && Bundles.content(of: tile.id, in: store.document.widgets).count == 2 && store.document.widgets.filter { $0.folder == tile.id }.count == 3)
        bundles.toggle(tile.id)
        let open = Desktop.present(store.document.widgets), out = open.filter { $0.folder != nil }
        check("a click shows them next to it, on top of the rest", out.count == 2 && Set(Layers.order(open).suffix(2).map(\.id)) == Set(out.map(\.id)) && out.allSatisfy { !Desktop.frame(of: $0).intersects(Desktop.frame(of: tile)) }
              && !Desktop.frame(of: out[0]).intersects(Desktop.frame(of: out[1])) && out.allSatisfy { NSScreen.with(key: $0.screen)?.frame.contains(Desktop.frame(of: $0)) != false })
        let before = now(photo.id).centerX, from = now(tile.id).centerX
        store.changeWidget(tile.id) { $0.centerX += 0.1 }
        check("they go along with the folder", abs(now(photo.id).centerX - before - (now(tile.id).centerX - from)) < 0.0001)
        store.changeWidget(tile.id) { $0.centerX = 0.99 }
        check("at the edge they can still be seen", Desktop.present(store.document.widgets).filter { $0.folder != nil }.allSatisfy { NSScreen.with(key: $0.screen)?.frame.insetBy(dx: -1, dy: -1).contains(Desktop.frame(of: $0)) != false })
        store.changeWidget(tile.id) { $0.centerX = from }
        check("and back they are where they were", abs(now(photo.id).centerX - before) < 0.0001)
        editor.duplicate(tile.id)
        let twin = store.document.widgets.last(where: \.isFolder)!
        check("a copied folder has copies in it", twin.id != tile.id && store.document.widgets.filter { $0.folder == twin.id }.count == 3 && store.document.widgets.filter { $0.folder == tile.id }.count == 3)
        store.undo()
        let elsewhere = Presets.widget("Clock with date"), mine = now(photo.id).exchanged(for: elsewhere)
        check("another widget in its place stays in the folder", mine.folder == tile.id)
        editor.leaveFolder(photo.id)
        check("taken out of the folder", now(photo.id).folder == nil && Bundles.content(of: tile.id, in: store.document.widgets).count == 1)
        store.changeWidget(photo.id) { ($0.centerX, $0.centerY, $0.screen) = (now(tile.id).centerX, now(tile.id).centerY, now(tile.id).screen) }
        editor.dropped(photo.id)
        check("let go on the folder, it goes in", now(photo.id).folder == tile.id)
        editor.putInFolder([clock.id, tile.id])
        check("a folder goes in no folder", now(clock.id).folder == tile.id && now(tile.id).folder == nil && store.document.widgets.filter(\.isFolder).count == 1)
        bundles.toggle(tile.id)
        check("closed again", shown() == [tile.id])
        editor.remove(tile.id)
        check("without the folder nothing is lost", store.document.widgets.count == 4 && store.document.widgets.allSatisfy { $0.folder == nil })
        var lost = photo
        (lost.folder, lost.stack) = (UUID(), Stack())
        store.change { $0.widgets = [lost, clock] }
        check("what belongs to nothing is just a widget", shown() == [lost.id, clock.id] && now(lost.id).stack == nil && now(lost.id).folder == nil)

        let area = CGRect(x: 20, y: 20, width: 1400, height: 830), sizes = [CGSize(width: 356, height: 170), CGSize(width: 170, height: 170), CGSize(width: 420, height: 180), CGSize(width: 170, height: 170), CGSize(width: 230, height: 346)]
        for place in [CGPoint(x: 20, y: 680), CGPoint(x: 1250, y: 680), CGPoint(x: 20, y: 20), CGPoint(x: 1250, y: 20), CGPoint(x: 600, y: 400)] {
            let tile = CGRect(x: place.x, y: place.y, width: 170, height: 170), rows = Bundles.rows(sizes, next: tile, in: area)
            let free = rows.indices.allSatisfy { a in area.insetBy(dx: -1, dy: -1).contains(rows[a]) && !rows[a].intersects(tile) && rows.indices.allSatisfy { a == $0 || !rows[a].intersects(rows[$0]) } }
            check("rows next to a folder at \(Int(place.x)), \(Int(place.y))", free)
        }
    }

    private static func locking() {
        let store = Store.shared, editor = Editor.shared, kept = store.document, chosen = editor.widgetID
        defer { store.change { $0 = kept }; editor.chooseNothing(); editor.widgetID = chosen }
        func at(_ name: String, _ x: Double, _ y: Double = 0.5) -> Widget { var new = Presets.widget(name).copied(); (new.centerX, new.centerY) = (x, y); return new }
        func now(_ id: UUID) -> Widget { store.widget(id)! }
        let a = at("Clock", 0.3), b = at("Moon", 0.5, 0.6), c = at("Photo", 0.7, 0.3)
        store.change { $0.widgets = [a, b, c] }
        let ids: Set<UUID> = [a.id, b.id, c.id]
        editor.lock([a.id], true)
        let locked = now(a.id)
        Cluster(ids).moved(80, 40).store()
        check("a locked widget stays when the others move", now(a.id) == locked && now(b.id).centerX > 0.5 && now(c.id).centerX > 0.7)
        editor.line(ids, y: 0)
        editor.spread(ids, vertical: false)
        editor.scale(ids, by: 1.2)
        check("lining up, spreading and resizing leave it alone", now(a.id) == locked && now(b.id).scale > 1.1)
        if let panel = Desktop.shared.panel(a.id) {
            let middle = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
            panel.pull(middle, [CGPoint(x: middle.x + 90, y: middle.y + 60)])
            check("dragging it on the desktop does nothing", now(a.id) == locked)
        }
        let copy = locked.copied()
        check("a copy is loose, and someone else gets it loose", !copy.isLocked && !locked.withSafeButtons().isLocked && ![locked].copiedTogether(stays: true)[0].isLocked && [locked].copiedTogether()[0].isLocked)
        check("another version and an earlier step keep it locked", locked.exchanged(for: Presets.widget("Moon")).isLocked)
        let read = (try? JSONEncoder().encode(locked)).flatMap { try? JSONDecoder().decode(Widget.self, from: $0) }
        check("locked is saved", read?.isLocked == true)
        editor.pickWidgets([b.id, c.id]); editor.makeStack([b.id, c.id])
        editor.lock([b.id], true)
        check("a stack is locked as a whole", now(b.id).isLocked && now(c.id).isLocked)
        editor.lock([c.id], false)
        check("and loose as a whole", !now(b.id).isLocked && !now(c.id).isLocked)
        editor.lock([a.id], false)
        Cluster([a.id]).moved(60, 0).store()
        check("unlocked it moves again", now(a.id).centerX > locked.centerX)
    }

    private static func tasks() {
        let live = Live.shared, id = UUID(), later = live.later
        var waiting: [() -> Void] = []
        live.later = { waiting.append($0) }
        defer { live.later = later; live.changeTasks(id) { $0 = [] } }
        func names(_ style: DoneStyle = .stays) -> [String] { TaskItem.ordered(live.tasks(id), style).map(\.text) }
        func task(_ name: String) -> UUID { live.tasks(id).first { $0.text == name }!.id }
        check("nothing typed adds nothing", live.addTasks("  \n ", id) == nil && live.tasks(id).isEmpty)
        let last = live.addTasks("Brood", id)
        live.addTasks(" Melk \n\nKaas\r\nThee", id)
        check("every line is a task, without spaces around it", names() == ["Brood", "Melk", "Kaas", "Thee"] && last == task("Brood"))
        live.toggleTask(task("Brood"), id, .bottom)
        check("done goes to the bottom, or stays", names(.bottom) == ["Melk", "Kaas", "Thee", "Brood"] && names() == ["Brood", "Melk", "Kaas", "Thee"])
        live.moveTask(task("Melk"), by: -1, id, .bottom)
        check("moving does not go past what is done", names(.bottom) == ["Melk", "Kaas", "Thee", "Brood"])
        live.moveTask(task("Thee"), by: -1, id, .bottom)
        live.moveTask(task("Melk"), by: 1, id, .bottom)
        check("up and down", names(.bottom) == ["Thee", "Melk", "Kaas", "Brood"])
        live.rename(task("Kaas"), "Oude kaas", id); live.rename(task("Melk"), "  ", id)
        check("change the words, never to nothing", names(.bottom) == ["Thee", "Melk", "Oude kaas", "Brood"])
        live.toggleTask(task("Thee"), id, .leaves)
        check("still there for a moment", names().contains("Thee") && waiting.count == 1)
        live.toggleTask(task("Thee"), id, .leaves)
        waiting.removeFirst()()
        check("taken back in time it stays", names().contains("Thee"))
        live.toggleTask(task("Thee"), id, .leaves)
        waiting.removeFirst()()
        check("and else it goes", !names().contains("Thee") && waiting.isEmpty)
        live.removeDone(id)
        check("remove what is done", names() == ["Melk", "Oude kaas"] || names() == ["Oude kaas", "Melk"])
        live.addTasks((0..<500).map { "Taak \($0) " + String(repeating: "x", count: 900) }.joined(separator: "\n"), id)
        check("there is an end to it", live.tasks(id).count == TaskItem.most && live.tasks(id).allSatisfy { $0.text.count <= TaskItem.longest } && live.addTasks("nog een", id) == nil)
        let copy = UUID()
        live.copy(id, to: copy)
        check("a copy has the same tasks", live.tasks(copy) == live.tasks(id))
        live.changeTasks(copy) { $0 = [] }
        let odd = #"{"tasks":{"a":[{"text":"goed"},{"tekst":1},7]},"notes":{"b":"x"}}"#
        let read = try? JSONDecoder().decode(Live.Contents.self, from: Data(odd.utf8))
        check("a damaged task does not take the others along", read?.tasks["a"]?.map(\.text) == ["goed"] && read?.notes["b"] == "x")
        let old = try? JSONDecoder().decode(Element.self, from: Data(#"{"kind":"agenda","reminders":true}"#.utf8)), new = try? JSONDecoder().decode(Element.self, from: Data(#"{"kind":"todo"}"#.utf8))
        check("reminders from before get no line by themselves", old?.canAdd == false && new?.canAdd == true && Presets.widget("Reminders").elements.last?.canAdd == true)
    }

    /// Never the real reminders.
    private static func addingReminders() {
        let agenda = Agenda(), message = Store.shared.message
        defer { Store.shared.message = message }
        var made: [String] = []
        agenda.create = { title, list, _ in made.append(title + list); return Agenda.Item(title: title, colour: "", id: "\(made.count)") }
        check("type a reminder", agenda.add(" Brood ", to: "A", without: []).isEmpty && made == ["BroodA"] && agenda.reminders.map(\.title) == ["Brood"] && agenda.newest == "1")
        check("several lines are several", agenda.add("Melk\nKaas", to: "", without: []).isEmpty && agenda.reminders.count == 3)
        check("nothing typed adds nothing", agenda.add("  ", to: "", without: []).isEmpty && made.count == 3)
        Store.shared.message = nil
        agenda.create = { _, _, _ in nil }
        check("no list to put it in: told, and the words stay", agenda.add("x", to: "", without: []) == "x" && Store.shared.message != nil && agenda.reminders.count == 3)
        Store.shared.message = nil
        agenda.create = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
        check("not allowed: told as well", agenda.add("x", to: "", without: []) == "x" && Store.shared.message != nil)
        // One of several fails: entering what stays in the line again makes nothing twice.
        var (list, isBroken) = ([String](), true)
        agenda.create = { title, _, _ in
            if title == "3", isBroken { throw CocoaError(.fileWriteUnknown) }
            list.append(title)
            return Agenda.Item(title: title, colour: "", id: "again" + title)
        }
        let stays = agenda.add("1\n2\n3\n4", to: "", without: [])
        isBroken = false
        let after = agenda.add(stays, to: "", without: [])
        check("trying again makes no reminder twice \(list)", stays == "3\n4" && list == ["1", "2", "3", "4"] && after.isEmpty)
        list = []
        let many = agenda.add((1...60).map { "nr \($0)" }.joined(separator: "\n"), to: "", without: [])
        check("more than fifty: the rest stays in the line", list.count == 50 && TaskItem.lines(many) == (51...60).map { "nr \($0)" })
    }

    static func backups(_ folder: URL) {
        let files = FileManager.default, home = folder.appendingPathComponent("backup-from"), other = folder.appendingPathComponent("backup-to"), file = folder.appendingPathComponent("een.widikobackup")
        for one in [home, other] { try? files.createDirectory(at: one.appendingPathComponent("Images"), withIntermediateDirectories: true) }
        let screen = UUID().uuidString, here = UUID().uuidString
        func write(_ text: String, _ place: URL) { try? Data(text.utf8).write(to: place) }
        func text(_ name: String, _ place: URL) -> String? { try? String(contentsOf: place.appendingPathComponent(name), encoding: .utf8) }
        func names(_ place: URL) -> Set<String> { Set((try? files.contentsOfDirectory(atPath: place.path)) ?? []) }
        write(#"{"schema":1,"widgets":[],"where":"\#(screen)"}"#, home.appendingPathComponent("widgets.json"))
        write(#"{"notes":{"a":"geheim"}}"#, home.appendingPathComponent("contents.json"))
        write("{}", home.appendingPathComponent("widgets-damaged-1.json"))
        var bytes = [UInt8](repeating: 7, count: 9_000_000)
        for index in bytes.indices { bytes[index] = UInt8(truncatingIfNeeded: index &* 31) }
        let photo = Data(bytes)
        try? photo.write(to: home.appendingPathComponent("Images/foto.jpg"))
        write("weg", home.appendingPathComponent("Images/.verborgen"))
        try? files.createSymbolicLink(at: home.appendingPathComponent("Images/link.jpg"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        func make() -> Bool { (try? Backup.make(from: home, to: file, screens: [screen], widgets: 2, profiles: 1)) != nil }
        let made = make(), contents = try? Backup.read(file), names1: Set<String> = Set(contents?.files.map(\.name) ?? [])
        check("a backup of everything, and of nothing else", made && names1 == ["widgets.json", "contents.json", "Images/foto.jpg"] && contents?.pictures == 1 && contents?.widgets == 2)
        check("again over the same file", make())

        func start(_ place: URL) { write(#"{"widgets":[],"old":1}"#, place.appendingPathComponent("widgets.json")); write(#"{"desktops":[]}"#, place.appendingPathComponent("desktops.json")); write("oud", place.appendingPathComponent("Images/oud.jpg")) }
        func isOld(_ place: URL) -> Bool { text("widgets.json", place)?.contains("old") == true && text("desktops.json", place) != nil && text("contents.json", place) == nil && names(place.appendingPathComponent("Images")) == ["oud.jpg"] }
        func isNew(_ place: URL) -> Bool { text("contents.json", place)?.contains("geheim") == true && text("desktops.json", place) == nil && (try? Data(contentsOf: place.appendingPathComponent("Images/foto.jpg"))) == photo && names(place.appendingPathComponent("Images")) == ["foto.jpg"] }
        start(other)
        check("nothing waits: nothing happens", Backup.finish(in: other) == nil && isOld(other) && !Backup.canGoBack(other))
        check("choosing one changes nothing yet", (try? Backup.prepare(file, in: other, screens: [here])) != nil && isOld(other))
        check("the next start puts it back, all of it", Backup.finish(in: other) == true && isNew(other) && Backup.canGoBack(other))
        check("on another Mac it comes on the screen that is here", text("widgets.json", other)?.contains(here) == true && text("widgets.json", other)?.contains(screen) == false)
        func back() -> Bool { (try? Backup.goBack(in: other)) != nil && Backup.finish(in: other) == true }
        let first = back() && isOld(other), second = back() && isNew(other)
        check("and back to before, and again", first && second)
        func later(_ days: Double) -> Bool { Backup.finish(in: other, now: Date().addingTimeInterval(days * 86_400)) == nil && Backup.canGoBack(other) }
        let month = later(29), more = later(31)
        check("what was there is kept for thirty days", month && !more && isNew(other))
        check("on the same Mac screens stay", (try? Backup.prepare(file, in: home, screens: [here])) != nil && Backup.finish(in: home) == true && text("widgets.json", home)?.contains(screen) == true)

        // Stopped halfway, at every step.
        var problems: [Int] = []
        for step in 0...7 {
            let place = folder.appendingPathComponent("backup-stop-\(step)")
            try? files.createDirectory(at: place.appendingPathComponent("Images"), withIntermediateDirectories: true)
            start(place)
            try? Backup.prepare(file, in: place, screens: [screen])
            func move(_ a: String, _ b: String) { try? files.moveItem(at: place.appendingPathComponent(a), to: place.appendingPathComponent(b)) }
            if step > 0 { try? files.createDirectory(at: place.appendingPathComponent("Replacing"), withIntermediateDirectories: true) }
            if step > 1 { move("widgets.json", "Replacing/widgets.json") }
            if step > 2 { move("desktops.json", "Replacing/desktops.json"); move("Images", "Replacing/Images") }
            if step > 3 { move("Restore", "Restoring") }
            if step > 4 { move("Restoring/widgets.json", "widgets.json") }
            if step > 5 { move("Restoring/contents.json", "contents.json"); move("Restoring/Images", "Images"); move("Restoring/Fronts", "Fronts") }
            if step > 6 { try? files.removeItem(at: place.appendingPathComponent("Restoring")) }
            if step < 7 { if Backup.finish(in: place) != true || !isNew(place) || !Backup.canGoBack(place) { problems.append(step) } } else if !isNew(place) { problems.append(step) }
        }
        check("stopped halfway, the next start finishes it \(problems)", problems.isEmpty)

        // One file does not want to move: then it is as it was, and the next start does not try again.
        var stuck: [String] = []
        for name in ["Restore/widgets.json", "Restore/contents.json", "Restore/Images", "desktops.json"] {
            let place = folder.appendingPathComponent("backup-stuck-" + name.replacingOccurrences(of: "/", with: "-"))
            try? files.createDirectory(at: place.appendingPathComponent("Images"), withIntermediateDirectories: true)
            start(place)
            try? Backup.prepare(file, in: place, screens: [screen])
            try? files.setAttributes([.immutable: true], ofItemAtPath: place.appendingPathComponent(name).path)
            let result = Backup.finish(in: place), isBack = isOld(place), next = Backup.finish(in: place)
            if result != false || !isBack || next != nil || !isOld(place) { stuck.append(name) }
            for case let one as URL in files.enumerator(at: place, includingPropertiesForKeys: nil) ?? .init() { try? files.setAttributes([.immutable: false], ofItemAtPath: one.path) }
        }
        check("cannot be put back: everything is as it was \(stuck)", stuck.isEmpty)
        // Not on and not back either, and Widiko made a new file meanwhile: the backup still comes back whole.
        let half = folder.appendingPathComponent("backup-halfway")
        try? files.createDirectory(at: half.appendingPathComponent("Images"), withIntermediateDirectories: true)
        start(half)
        try? Backup.prepare(file, in: half, screens: [screen])
        try? files.moveItem(at: half.appendingPathComponent("Restore"), to: half.appendingPathComponent("Restoring"))
        try? files.createDirectory(at: half.appendingPathComponent("Replacing"), withIntermediateDirectories: true)
        for name in ["widgets.json", "desktops.json", "Images"] { try? files.moveItem(at: half.appendingPathComponent(name), to: half.appendingPathComponent("Replacing/" + name)) }
        write(#"{"notes":{"b":"tussendoor"}}"#, half.appendingPathComponent("contents.json"))
        let whole = Backup.finish(in: half) == true && isNew(half), kept = names(half.appendingPathComponent("Before restoring"))
        check("a file made in between does not stay in the way, and is kept", whole && kept.contains { $0.hasSuffix(" contents.json") } && (try? Backup.goBack(in: half)) != nil && Backup.finish(in: half) == true && isOld(half))

        // What is not right never changes anything.
        guard let good = try? Data(contentsOf: file) else { return check("read the backup", false) }
        let bad = folder.appendingPathComponent("slecht.widikobackup"), safe = folder.appendingPathComponent("backup-safe")
        try? files.createDirectory(at: safe.appendingPathComponent("Images"), withIntermediateDirectories: true)
        start(safe)
        func refuses(_ data: Data) -> Bool { try? data.write(to: bad); return (try? Backup.prepare(bad, in: safe, screens: [here])) == nil && isOld(safe) && names(safe).isDisjoint(with: ["Restore", "Unpacking"]) }
        var flipped = good; flipped[good.count - 5_000_000] ^= 1
        func renamed(_ from: String, _ to: String) -> Data { var new = good; if let place = new.range(of: Data(from.utf8)) { new.replaceSubrange(place, with: Data(to.utf8)) }; return new }
        let odd: [Data] = [Data(good.dropLast(10)), good + Data([1]), flipped, Data(), Data("hallo".utf8), Data(good.prefix(16))]
        check("cut off, longer, damaged, empty or something else", odd.allSatisfy(refuses))
        // The slash is written as \\/ in the list; same length, so only the name is wrong.
        check("no file outside its folder", [renamed("foto.jpg", "..\\/x.j"), renamed("contents.json", "contentz.json"), renamed("foto.jpg", ".oto.jpg")].allSatisfy(refuses))
        try? renamed("\"format\":1", "\"format\":9").write(to: bad)
        var problem: Backup.Problem?
        do { _ = try Backup.read(bad) } catch { problem = error as? Backup.Problem }
        check("made by a newer Widiko", problem == .newer)
        // Small enough as a file, but Widiko would hang at every start.
        for many in [#"{"schema":1,"widgets":[\#(Array(repeating: "{}", count: 2_001).joined(separator: ","))]}"#, #"{"schema":1,"widgets":[{"elements":[\#(Array(repeating: "1", count: 3_000_000).joined(separator: ","))]}]}"#] {
            let crowd = folder.appendingPathComponent("backup-crowd")
            try? files.createDirectory(at: crowd, withIntermediateDirectories: true)
            write(many, crowd.appendingPathComponent("widgets.json"))
            try? Backup.make(from: crowd, to: bad, screens: [screen], widgets: 2, profiles: 0)
            check("a backup with far too much in it is refused", (try? Backup.read(bad)) != nil && (try? Backup.prepare(bad, in: safe, screens: [here])) == nil && isOld(safe) && names(safe).isDisjoint(with: ["Restore", "Unpacking"]))
        }
        check("a backup of another Mac says so", contents.map { !Backup.isStrange($0, in: home) && Backup.isStrange($0, in: safe) } == true)
        let bomb = "a" + String(repeating: "\u{301}", count: 1_000_000)
        check("one letter with a million accents is short as well", bomb.short(60).utf8.count < 600 && TaskItem.lines(bomb).allSatisfy { $0.utf8.count < 3000 } && String(repeating: "👨‍👩‍👧‍👦", count: 9).short(9).count == 9 && "Één twee".short(3) == "Één")
        let wrong = ["", "/etc/passwd", "../widgets.json", "Images/../x", "Images/", "Images/.x", "Images/a/b", "x.json", "Images", "this-mac", "Images/a\nb"]
        check("only its own names", ["widgets.json", "Images/a.jpg", "Fronts/b.png"].allSatisfy(Backup.isAllowed) && !wrong.contains(where: Backup.isAllowed))
        for one in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where one.lastPathComponent.hasPrefix("backup-") || one.pathExtension == "widikobackup" { try? files.removeItem(at: one) }
    }

    private static func finding() {
        let store = Store.shared, editor = Editor.shared, finder = Finder.shared, kept = store.document, chosen = editor.widgetID
        defer { store.change { $0 = kept }; editor.isEditing = false; editor.opened = []; editor.tab = .widgets; editor.widgetID = chosen }
        check("other words belong to titles that exist", Finder.otherWords.keys.allSatisfy { Translations.dutch[$0] != nil })
        var slowest = (0.0, ""), titles: Set<String> = []
        func all(_ widget: Widget?) -> [Finder.Item] {
            Finder.pages(for: widget).flatMap { page -> [Finder.Item] in
                let start = Date(), items = Finder.items(on: page, of: widget), took = Date().timeIntervalSince(start)
                if took > slowest.0 { slowest = (took, "\(page)") }
                return items
            }
        }
        for language in ["en", "nl"] {
            Translations.use(language)
            let widget = Presets.widget("Clock with date").copied()
            store.change { $0.widgets = [widget] }
            editor.widgetID = widget.id
            let before = store.document, items = all(widget)
            check("backup, back-up and lock are found (\(language))", ["backup", "back-up"].allSatisfy { Finder.results($0, in: items).count >= 2 } && Finder.results("slot", in: items).contains { $0.title == L("Lock in place") })
            check("looking changes nothing (\(language))", store.document == before && editor.opened.isEmpty && !editor.isEditing)
            check("every place is there once (\(language))", Set(items.map(\.id)).count == items.count && Set(items.map { "\($0.page) \($0.title) \($0.path)" }).count == items.count && items.count > 60)
            func first(_ query: String) -> Finder.Item? { Finder.results(query, in: items).first }
            check("the title itself comes first (\(language))", first(L("Shadow"))?.title == L("Shadow") && first(L("Font"))?.title == L("Font") && first(L("Language"))?.page == .app(.settings))
            check("small letters, accents and a part of a word (\(language))", first(L("Shadow").uppercased().prefix(4).description)?.title.contains(L("Shadow")) == true)
            check("other words find it too (\(language))", first("doorzichtig")?.words.contains("doorzichtig") == true && first("transparent") != nil && Finder.results(L("Hexagon"), in: items).contains { $0.title == L("Shape") })
            check("a word and its place together (\(language))", Finder.results(widget.elements[1].label + " " + L("Shadow"), in: items).first.map { $0.page == .part(widget.elements[1].id, .look) } == true)
            check("nothing for nonsense or nothing (\(language))", Finder.results("qzxw", in: items).isEmpty && Finder.results("  ", in: items).isEmpty)
            if let shadow = items.first(where: { $0.page == .widget(.background) && $0.title == L("Shape") }) {
                finder.go(to: shadow)
                check("a result opens its page (\(language))", editor.isEditing && editor.widgetPage == .background && editor.elementID == nil && finder.found == shadow.key)
            } else { check("the shape can be found (\(language))", false) }
            if let part = items.first(where: { $0.page == .part(widget.elements[0].id, .look) && $0.title == L("Shadow") }) {
                finder.go(to: part)
                check("and unfolds what it is in (\(language))", editor.elementID == widget.elements[0].id && editor.elementPage == .look && editor.opened == ["colour"])
            } else { check("the shadow of a part can be found (\(language))", false) }
            if let app = first(L("Language")) { finder.go(to: app); check("also the settings of Widiko (\(language))", editor.tab == .settings) }
            (editor.tab, editor.isEditing, editor.opened) = (.widgets, false, [])
        }
        Translations.use(AppSettings.shared.values.language)
        check("without a widget only those of Widiko", Set(all(nil).map(\.page)) == [.app(.letters), .app(.settings), .app(.look)])
        check("every kind of part has settings to find", ElementKind.allCases.allSatisfy { kind in
            var widget = Widget(name: "")
            widget.elements = [Presets.fresh(kind, in: widget)]
            for page in Finder.pages(for: widget) { titles.formUnion(Finder.items(on: page, of: widget).map(\.title)) }
            return !Finder.items(on: .part(widget.elements[0].id, .place), of: widget).isEmpty && !Finder.items(on: .part(widget.elements[0].id, .look), of: widget).isEmpty
        })
        let lost = Finder.otherWords.keys.filter { !titles.contains(L($0)) }.sorted()
        check("everything with other words can be found \(lost)", lost.isEmpty)
        print("      slowest page to read:", Int(slowest.0 * 1000), "ms", slowest.1)
    }

    private static func looseSong() {
        let music = Music(), start = Date()
        func hear(_ facts: [AnyHashable: Any], _ player: MusicPlayer = .spotify) { music.hear(["Name": "A", "Artist": "B", "Player State": "Playing"].merging(facts) { $1 }, player) }
        hear(["Duration": NSNumber(value: 200_000), "Playback Position": NSNumber(value: 20.5)])
        let clock = music.clocks[.spotify]
        check("how far a song is", clock.map { $0.length == 200 && abs($0.now(start.addingTimeInterval(10)) - 30.5) < 0.5 && $0.now(start.addingTimeInterval(9999)) == 200 && $0.now(start.addingTimeInterval(-9999)) == 0 } == true)
        hear(["Player State": "Paused", "Duration": NSNumber(value: 200_000), "Playback Position": NSNumber(value: 40)])
        check("a paused song stands still", music.clocks[.spotify]?.now(Date().addingTimeInterval(60)) == 40)
        hear(["Total Time": NSNumber(value: 100_000)], .music)
        check("Apple Music does not say how far it is", music.clocks[.music] == nil)
        hear(["Name": "Next", "Total Time": NSNumber(value: 100_000)], .music)
        check("but the next song starts at the beginning", music.clocks[.music].map { $0.now() < 1 && $0.length == 100 } == true)
        hear(["Player State": "Stopped"])
        check("after stopping there is no clock", music.clocks[.spotify] == nil)
        check("times are written well", SongClock.text(0) == "0:00" && SongClock.text(65) == "1:05" && SongClock.text(3725) == "1:02:05" && SongClock.text(.infinity) == "–:––" && SongClock.text(.nan) == "–:––" && SongClock.text(-1) == "–:––")
        let commands: [Music.Command] = [.toggle, .next, .back, .shuffle, .loop, .seek(.greatestFiniteMagnitude), .seek(-5), .volume(1e9), .volume(-1)]
        check("strange numbers never reach a player", commands[5].script(.spotify) == ["set player position to 1000000"] && commands[6].script(.music) == ["set player position to 0"] && commands[7].script(.music) == ["set sound volume to 100"] && commands[8].script(.spotify) == ["set sound volume to 0"])
        for name in ["Music", "Small music", "Song on its cover", "Song with a soft cover"] {
            var widget = Presets.widget(name)
            let whole = widget.elements[0], parts = whole.inParts()
            widget.elements = parts
            let inside = parts.allSatisfy { whole.frame.insetBy(dx: -0.5, dy: -0.5).contains($0.frame) }, apart = parts.indices.allSatisfy { a in parts.indices.allSatisfy { a == $0 || !parts[a].frame.insetBy(dx: 0.5, dy: 0.5).intersects(parts[$0].frame.insetBy(dx: 0.5, dy: 0.5)) } }
            check("\(name) in loose parts fits and nothing overlaps", inside && apart && Set(parts.map(\.id)).count == parts.count && parts.count == (whole.showsIcon ? 4 : 3))
        }
        for hue in stride(from: 0.0, to: 1, by: 0.1) {
            for tone in [0.15, 0.5, 1] {
                let art = Art(NSImage(size: NSSize(width: 60, height: 60), flipped: false) { NSColor(hue: hue, saturation: 0.8, brightness: tone, alpha: 1).setFill(); $0.fill(); return true })
                for colours in CoverColours.allCases {
                    guard let theme = art.theme(colours) else { continue }
                    let paper = NSColor(hex: theme.background)
                    if Widget.contrast(NSColor(hex: theme.text), paper) < 4.5 || Widget.contrast(NSColor(hex: theme.accent), paper) < 3 || Widget.contrast(NSColor(hex: theme.muted), paper) < 3 { check("colours of a cover can be read (\(hue), \(tone), \(colours))", false) }
                }
            }
        }
        layers()
        stacks()
        finding()
        locking()
        tasks()
        addingReminders()
        let link = "spotify:track:4uLU6hMCjMI75M1A2tKUQC"
        check("a song of Spotify is shared as a link", Music.shared(.init(title: "A", artist: "B", id: link)).first as? URL == URL(string: "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC"))
        check("another song as its name, also with a strange number", ["", "spotify:local:x", link + "/../x", link + "\n"].allSatisfy { Music.shared(.init(title: "A", artist: "B", id: $0)).first as? String == "A – B" } && Music.shared(.init(title: "A")).first as? String == "A")
        check("no colours when they are off", Art.sample.theme(.off) == nil)
    }

    private static func covers() {
        let music = Music(), lock = NSLock()
        var asked: [String] = [], answer = Music.Cover.picture(NSImage(size: NSSize(width: 1, height: 1)))
        func count() -> Int { lock.lock(); defer { lock.unlock() }; return asked.count }
        music.readCover = { _, track in lock.lock(); defer { lock.unlock() }; asked.append(track.title); return answer }
        func play(_ name: String, _ state: String = "Playing", _ player: MusicPlayer = .spotify) { music.hear(["Player State": state, "Name": name, "Artist": "B"], player) }
        func wait(_ seconds: Double = 0.7) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        play("A"); wait()
        check("no cover is asked when no widget shows one", count() == 0)
        music.setActive(false, covers: true); wait()
        check("it is asked when one does", asked == ["A"] && music.covers[.spotify] != nil)
        for _ in 0..<50 { play("A", "Paused"); play("A") }
        wait()
        check("pausing fifty times asks nothing more", count() == 1 && music.covers[.spotify] != nil)
        for number in 0..<500 { play("song \(number)") }
        check("another song never keeps the old cover", music.covers[.spotify] == nil)
        wait()
        check("five hundred songs quickly: only the cover of the last one", asked == ["A", "song 499"] && music.covers[.spotify] != nil)
        play("M", "Playing", .music); wait()
        check("each player has its own cover", music.covers.count == 2)
        answer = .failed
        play("B"); wait()
        check("a cover that did not come is not there", music.covers[.spotify] == nil)
        answer = .picture(NSImage(size: NSSize(width: 1, height: 1)))
        play("B", "Paused"); wait()
        check("and is asked again", music.covers[.spotify] != nil)
        let art = music.behind[.spotify]
        play("E")
        check("behind a whole widget the old cover stays until the next is there", art != nil && music.behind[.spotify] == art && music.covers[.spotify] == nil)
        answer = .locked; play("F"); wait()
        check("without permission the widget offers to show it", music.locked == [.spotify] && music.behind[.spotify] == nil)
        answer = .picture(NSImage(size: NSSize(width: 1, height: 1))); play("F", "Paused"); wait()
        check("and with permission that is gone", music.locked.isEmpty && music.behind[.spotify] != nil)
        for (name, colour) in [("white", NSColor.white), ("yellow", .yellow), ("grey", .gray), ("black", .black)] {
            let art = Art(NSImage(size: NSSize(width: 40, height: 40), flipped: false) { colour.setFill(); $0.fill(); return true })
            let left = 1 - art.shade(0.35), under = NSColor(srgbRed: art.brightness * left, green: art.brightness * left, blue: art.brightness * left, alpha: 1)
            check("letters can be read on a \(name) cover", Theme.all.allSatisfy { Widget.contrast(NSColor(hex: $0.onCover.text), under) >= 4.5 })
        }
        looseSong()
        play("C"); play("", "Stopped"); wait()
        check("nothing after stopping", music.covers[.spotify] == nil && !asked.contains("C") && music.behind[.spotify] == nil)
        play("D"); music.setActive(false, covers: false); wait()
        check("switched off: nothing is asked any more", music.covers.isEmpty && !asked.contains("D"))
    }

    /// The small bar with buttons next to the chosen widget.
    static func toolBar() {
        let bar = CGSize(width: 92, height: 32), space = CGSize(width: 800, height: 500), chosen = CGRect(x: 300, y: 200, width: 200, height: 100)
        func place(_ frame: CGRect, _ others: CGRect...) -> CGRect { Tools.place(bar, frame, in: space, others: others) }
        let over = CGRect(x: 300, y: 90, width: 200, height: 100), under = CGRect(x: 300, y: 310, width: 200, height: 100)
        check("the buttons stand above a widget", place(chosen).maxY < chosen.minY && place(chosen, under).maxY < chosen.minY)
        check("below it when another widget is above", place(chosen, over).minY > chosen.maxY && !place(chosen, over).intersects(over))
        check("above it when there is one on both sides", place(chosen, over, under).maxY < chosen.minY)
        let whole = CGRect(origin: .zero, size: space)
        check("and always in view", [CGRect(x: 0, y: 0, width: 20, height: 20), CGRect(x: 780, y: 480, width: 20, height: 20), whole].allSatisfy { whole.contains(place($0, over)) })
    }

    /// A whole widget that is turned.
    static func turning() {
        check("any direction may be typed", [(270.0, -90.0), (-270, 90), (360, 0), (180, 180), (-180, 180), (725, 5), (12.5, 12.5), (.nan, 0), (.infinity, 0)].allSatisfy { Widget.direction($0.0) == $0.1 })
        check("the mouse finds straight and slanting by itself", Widget.turned(0, by: 2, keys: []) == 0 && Widget.turned(40, by: 3, keys: []) == 45 && Widget.turned(0, by: 20.4, keys: []) == 20 && Widget.turned(170, by: 20, keys: []) == -170)
        check("Command is free, Shift goes in steps", Widget.turned(0, by: 2, keys: .command) == 2 && Widget.turned(0, by: 20, keys: .shift) == 15)
        var widget = Presets.widget("Clock with date")
        widget.scale = 0.7
        let straight = widget, old = Desktop.frame(of: widget)
        widget.rotation = 90
        let quarter = Desktop.frame(of: widget)
        check("a quarter swaps width and height", abs(quarter.width - old.height) < 0.01 && abs(quarter.height - old.width) < 0.01)
        var isFixed = true, isAround = true, isCorner = true
        for degrees in stride(from: -180.0, through: 180, by: 7.5) {
            widget.rotation = degrees
            let frame = Desktop.frame(of: widget), a = degrees * .pi / 180
            if hypot(frame.midX - old.midX, frame.midY - old.midY) > 1.5 { isFixed = false }
            // The middle of the place it gets back is the same again.
            var back = widget
            Desktop.place(&back, at: frame)
            if hypot(Desktop.frame(of: back).midX - frame.midX, Desktop.frame(of: back).midY - frame.midY) > 1 { isAround = false }
            func topLeft(_ frame: CGRect, _ scale: Double) -> CGPoint {
                let x = -widget.width * scale / 2, y = -widget.height * scale / 2
                return CGPoint(x: frame.midX + x * cos(a) - y * sin(a), y: frame.midY - x * sin(a) - y * cos(a))
            }
            for (dx, dy) in [(40.0, 25.0), (-30, 10), (0, -20), (500, 500)] {
                let (new, scale) = Desktop.resized(widget, frame, widget.scale, dx: dx, dy: dy), p = topLeft(frame, widget.scale), q = topLeft(new, scale)
                if hypot(p.x - q.x, p.y - q.y) > 0.01 { isCorner = false }
            }
        }
        check("turning keeps the middle", isFixed && isAround)
        check("resizing keeps the other corner, in every direction", isCorner)
        widget.rotation = 45
        let turned = Desktop.frame(of: widget)
        check("the empty corner next to it is not the widget", Desktop.covers(widget, CGPoint(x: turned.midX, y: turned.midY)) && !Desktop.covers(widget, CGPoint(x: turned.minX + 3, y: turned.maxY - 3)) && Desktop.covers(straight, CGPoint(x: old.minX + 1, y: old.maxY - 1)))
        // Clockwise: what was on the right goes down.
        let along = widget.size.width / 2 - 5
        widget.rotation = 30
        let middle = CGPoint(x: Desktop.frame(of: widget).midX, y: Desktop.frame(of: widget).midY)
        check("it turns with the clock", Desktop.covers(widget, CGPoint(x: middle.x + along * cos(.pi / 6), y: middle.y - along * sin(.pi / 6))) && !Desktop.covers(widget, CGPoint(x: middle.x + along * cos(.pi / 6), y: middle.y + along * sin(.pi / 6))))
        let data = try? JSONEncoder().encode(widget), again = data.flatMap { try? JSONDecoder().decode(Widget.self, from: $0) }
        check("a turn is kept", again?.rotation == 30 && widget.exchanged(for: Presets.widget("Clock with hands")).rotation == 30)
        // macOS stops the app when it measures its own views at exactly these angles; then this test ends here.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 500), styleMask: .borderless, backing: .buffered, defer: true)
        for name in ["Moving colours", "Files at hand", "Note"] {
            for stage in [Stage.canvas, .desktop] {
                func look(_ whole: Double, _ part: Double) -> some View {
                    var new = Presets.widget(name)
                    new.rotation = whole
                    for index in new.elements.indices { new.elements[index].rotation = part }
                    return WidgetView(widget: new, theme: Theme(), k: 0.7, stage: stage, isPlaced: true)
                }
                let host = NSHostingView(rootView: look(0, 0))
                window.contentView = host
                for (whole, part) in [(45.0, 0.0), (-45, 0), (135, 0), (-135, 0), (0, 45), (0, -135), (30, 15), (-30, 75), (20, 25.0)] {
                    for (a, b) in [(whole, part), (3.3, 0), (whole, part)] { host.rootView = look(a, b); window.layoutIfNeeded(); CATransaction.flush() }
                }
            }
        }
        window.contentView = nil
        check("exactly slanting, whole or in parts, does not stop the app", Widget.drawn(45) != 45 && Widget.drawn(90) == 90 && Widget.drawn(30, parts: [15]) != 30 && Widget.drawn(30, parts: [16]) == 30)
        var json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        json["rotation"] = nil
        check("widgets from before are straight", (try? JSONSerialization.data(withJSONObject: json)).flatMap { try? JSONDecoder().decode(Widget.self, from: $0) }?.rotation == 0)
        var desktop = SavedDesktop(name: "x")
        desktop.widgets = [widget]
        check("and in a shared file", (try? SharedFile.read(SharedFile(desktop, screens: [("a", CGSize(width: 1440, height: 900))]).data()))?.widgets.first?.rotation == 30)
    }

    /// Several widgets at once, what a widget does, and widgets in the place of those of macOS.
    static func together() {
        let editor = Editor.shared, store = Store.shared, old = store.document
        store.change { $0.widgets = ["Clock with date", "Battery", "Note", "Moon"].enumerated().map { index, name in
            var new = Presets.widget(name)
            new.scale = 0.6
            (new.centerX, new.centerY) = ([0.2, 0.45, 0.8, 0.5][index], [0.8, 0.6, 0.35, 0.2][index])
            return new
        } }
        editor.chooseNothing()
        let ids = store.document.widgets.map(\.id), three = Set(ids.prefix(3))
        func frame(_ index: Int) -> CGRect { Desktop.frame(of: store.document.widgets[index]) }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 2 }
        editor.clickWidget(ids[0], adds: false)
        editor.clickWidget(ids[1], adds: true)
        editor.clickWidget(ids[2], adds: true)
        check("three widgets are chosen", editor.chosenWidgetIDs == three && editor.widgetID == ids[0] && editor.isInGroup(ids[2]) && !editor.isInGroup(ids[3]))
        editor.clickWidget(ids[0], adds: true)
        check("one is left out, also the first", editor.chosenWidgetIDs == [ids[1], ids[2]])
        editor.clickWidget(ids[3], adds: false)
        check("a normal click chooses only that one", editor.chosenWidgetIDs == [ids[3]] && !editor.isInGroup(ids[3]))
        editor.pickWidgets(three)
        editor.isEditing = true
        check("one at a time in the editor", editor.chosenWidgets.count == 1)
        editor.isEditing = false
        LineUp.top.use(three)
        check("in line at the top", near(frame(0).maxY, frame(1).maxY) && near(frame(1).maxY, frame(2).maxY) && frame(3).midY < frame(0).midY)
        LineUp.beside.use(three)
        check("the same space between", near(frame(1).minX - frame(0).maxX, frame(2).minX - frame(1).maxX))
        LineUp.left.use(three)
        check("in line on the left", near(frame(0).minX, frame(1).minX) && near(frame(1).minX, frame(2).minX))
        store.undo()
        store.undo()
        store.undo()
        let start = Cluster(three), area = NSScreen.with(key: "")?.frame ?? .zero, far = start.moved(90_000, -90_000).kept(in: area)
        check("at the edge they stop together", three.allSatisfy { id in area.contains(CGPoint(x: far.places[id]!.midX, y: far.places[id]!.midY)) && abs((far.places[id]!.minX - far.whole.minX) - (start.places[id]!.minX - start.whole.minX)) < 0.01 })
        start.moved(30, -20).store()
        check("moved together, the other stays", near(frame(0).minX, start.places[ids[0]]!.minX + 30) && near(frame(2).minY, start.places[ids[2]]!.minY - 20) && store.document.widgets[3].centerX == 0.5)
        store.undo()
        check("in one step back", Cluster(three) == start)
        editor.scale(three, by: 1.08)
        check("larger together", store.document.widgets.map { ($0.scale * 1000).rounded() } == [648, 648, 648, 600])
        for _ in 0..<200 { editor.scale(three, by: 1.08) }
        check("never too large", store.document.widgets.allSatisfy { $0.scale <= max($0.scaleRange.upperBound, 0.6) + 0.0001 })
        store.change { $0.widgets = $0.widgets.map { var new = $0; new.scale = 0.6; return new } }
        editor.pickWidgets(three)
        editor.duplicate(three)
        check("copies are chosen, with ids of their own", store.document.widgets.count == 7 && editor.chosenWidgets.count == 3 && editor.chosenWidgetIDs.isDisjoint(with: ids) && Set(store.document.widgets.map(\.id)).count == 7)
        editor.remove(editor.chosenWidgetIDs)
        check("and removed together", store.document.widgets.map(\.id) == ids && editor.widgetID == nil && editor.moreWidgets.isEmpty)
        editor.undo()
        editor.pickAllWidgets()
        editor.undo()
        check("nothing stays chosen that is gone", editor.chosenWidgetIDs.isSubset(of: Set(store.document.widgets.map(\.id))) && editor.moreWidgets.isSubset(of: Set(store.document.widgets.map(\.id))))
        editor.remove(UUID())
        editor.line([], x: 0)
        editor.spread([ids[0]], vertical: true)
        editor.duplicate(Set<UUID>())
        check("nothing chosen does no harm", !store.document.widgets.isEmpty)

        check("Shift alone takes hold after a moment", !Reach.takes(.shift, shifts: 1, choosing: false) && Reach.takes(.shift, shifts: 3, choosing: false) && Reach.takes(.shift, shifts: 1, choosing: true))
        check("Option at once, other keys never", Reach.takes(.option, shifts: 0, choosing: false) && Reach.takes([.option, .shift], shifts: 1, choosing: false) && !Reach.takes([.command, .shift], shifts: 9, choosing: true) && !Reach.takes([], shifts: 0, choosing: true))

        check("every widget says what it does", Presets.all.allSatisfy { !$0.widget.about.isEmpty && $0.widget.about.count <= 4 && Set($0.widget.about).count == $0.widget.about.count })
        check("and what it needs", !Presets.widget("Weather now").needs.isEmpty && !Presets.widget("Reminders").needs.isEmpty && Presets.widget("Clock").needs.isEmpty)
        check("every widget of macOS has one of Widiko", MacWidgets.kinds.allSatisfy { kind in Presets.all.contains { $0.id == kind.preset } } && Set(MacWidgets.kinds.map(\.preset)).count == MacWidgets.kinds.count)
        store.change { $0.widgets = [] }
        MacWidgets.replace(["Clock with hands", "Weather now", "Note", "no such widget"])
        let places = store.document.widgets.map(Desktop.frame)
        check("three in their place, next to each other", places.count == 3 && !places.indices.contains { a in places.indices.contains { a < $0 && places[a].intersects(places[$0]) } } && places.allSatisfy(area.contains))
        store.undo()
        check("in one step back as well", store.document.widgets.isEmpty)
        store.change { $0 = old }
        editor.chooseNothing()
        store.forgetHistory()
    }

    /// The widgets someone has, on every kind of screen.
    static func rearranging() {
        toolBar()
        turning()
        several()
        together()
        let sets = [["Clock with date"], ["Month calendar", "Battery", "Note", "Weather now"], ["Music", "Photo", "Habits", "Moon", "System", "Cat"]]
        var problems: [String] = []
        for (w, h) in [(1280.0, 800.0), (1512, 982), (1920, 1080), (3440, 1440), (1080, 1920)] {
            for (names, degrees) in sets.flatMap({ [($0, 0.0), ($0, 30.0)] }) {
                let own = names.map { name in var new = Presets.widget(name); new.rotation = degrees; return new }, visible = CGRect(x: 60, y: 0, width: w - 60, height: h - 30)
                let ideas = Arranger(key: "k", frame: CGRect(x: 0, y: 0, width: w, height: h), visible: visible, clock: [], taken: [], scene: nil, focus: nil, own: own).ideas(.own, 1)
                if ideas.isEmpty { problems.append("nothing for \(names.count) on \(Int(w))") }
                for idea in ideas {
                    let areas = idea.widgets.map { CGRect(x: $0.centerX * w - $0.box.width / 2, y: $0.centerY * h - $0.box.height / 2, width: $0.box.width, height: $0.box.height) }
                    if Set(idea.widgets.map(\.id)) != Set(own.map(\.id)) { problems.append("widgets lost") }
                    if !idea.widgets.allSatisfy({ new in own.contains { $0.id == new.id && $0.elements == new.elements && $0.backdrop == new.backdrop && $0.theme == new.theme && $0.rotation == new.rotation } }) { problems.append("design changed") }
                    if !areas.allSatisfy(visible.insetBy(dx: -1, dy: -1).contains) { problems.append("outside \(Int(w)) \(idea.title)") }
                    if areas.indices.contains(where: { a in areas.indices.contains { a < $0 && areas[a].insetBy(dx: 1, dy: 1).intersects(areas[$0]) } }) { problems.append("on each other \(Int(w)) \(idea.title)") }
                }
            }
        }
        Set(problems).sorted().forEach { print("     ", $0) }
        check("better places for your own widgets, on every screen", problems.isEmpty)
    }
}
#endif
