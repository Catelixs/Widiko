import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var window: NSWindow?
    private var windowReturns = false
    private var keys: Any?
    private var subscriptions = Set<AnyCancellable>()
    // Knows the language, so it comes before everything that has a name.
    private let settings = AppSettings.shared
    private let store = Store.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would overwrite each other's widgets.
        if let id = Bundle.main.bundleIdentifier, ProcessInfo.processInfo.environment["WIDIKO_HOME"] == nil,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            other.activate(options: [])
            NSApp.terminate(nil)
            return
        }
        makeMainMenu()
        showStatusItem(settings.values.showsMenuIcon)
        // Someone new begins with an empty desktop and the tour. The tests need something to work with.
        let isTest = ["--snapshot", "--mouse-test", "--settings-test", "--screens-test", "--plan-test"].contains(where: CommandLine.arguments.contains)
        if store.isFirstStart {
            if isTest { Presets.addStarter() } else { store.saveNow() }
            store.forgetHistory()
        }
        if store.message == nil {
            Live.shared.prune(keeping: store.document)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { Images.prune() }
        }
        if settings.values.knowsBasics { Editor.shared.widgetID = store.document.widgets.first?.id }
        Desktop.shared.onEdit = { [weak self] id in
            Editor.shared.widgetID = id
            Editor.shared.tab = .widgets
            Editor.shared.isEditing = true
            self?.windowReturns = true
            Desktop.shared.setArranging(false)
        }
        Desktop.shared.onArrangingEnded = { [weak self] in
            if self?.windowReturns == true { self?.openWindow() }
            self?.windowReturns = false
        }
        Desktop.shared.start()
        Neighbour.shared.start()
        // Nuviko can see Widiko and give it the same style as the other apps.
        NuvikoLink.start(isOn: ProcessInfo.processInfo.environment["WIDIKO_HOME"] == nil, theme: { AppSettings.shared.values.uiTheme.rawValue }) { name in
            guard let theme = UITheme(rawValue: name) else { return false }
            AppSettings.shared.change { $0.uiTheme = theme; $0.uiLook.followTheme() }
            return true
        }
        // Once, at the third start: the other apps of the family, and Nuviko that installs them.
        NuvikoFamily.start(isOn: ProcessInfo.processInfo.environment["WIDIKO_HOME"] == nil, dutch: { let language = AppSettings.shared.values.language; return language == "nl" || (language == "system" && NuvikoFamily.isDutchMac) })
        settings.$values.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] new in
            self?.window?.appearance = new.uiAppearance.appearance
            self?.makeMainMenu()
            self?.showStatusItem(new.showsMenuIcon)
            Desktop.shared.redraw()
            Weather.shared.refresh()
        }.store(in: &subscriptions)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window, !(window.firstResponder is NSText) else { return event }
            return Tour.shared.handle(event) || Editor.shared.handle(event) ? nil : event
        }
        Updates.shared.start()
        // From there it cannot open at login or update itself.
        if AppInfo.isRunningFromDownload, store.message == nil { store.message = L("Tip: drag Widiko to Applications, so everything keeps working.") }
        if store.isFirstStart || store.message != nil || CommandLine.arguments.contains("--window") || !settings.values.knowsBasics || isOpenedWithoutIcon { openWindow() }
        if !settings.values.knowsBasics, !isTest { Tour.shared.start() }

        #if DEBUG
        if CommandLine.arguments.contains("--update-now") { Updater.check { if case let .newer(release) = $0 { Updates.shared.install(release) } else { print("no update") } } }
        if let index = CommandLine.arguments.firstIndex(of: "--plan-test") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PlanTest.run(Array(CommandLine.arguments[(index + 1)...])) } }
        if CommandLine.arguments.contains("--screens-test") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ScreensTest.run() } }
        if CommandLine.arguments.contains("--settings-test") { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SettingsTest.run() } }
        #endif
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            openWindow()
            Snapshots.write(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]), window: window)
        }
        if CommandLine.arguments.contains("--mouse-test"), let window {
            // Velieko may need a moment to answer.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MouseTest.run(in: window) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { store.saveNow(); Live.shared.saveNow(); Neighbour.shared.finish() }

    // MARK: Window

    @objc func openWindow() {
        if Desktop.shared.isArranging {
            windowReturns = true
            Desktop.shared.setArranging(false)
            return
        }
        if window == nil {
            let new = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 740),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            new.title = AppInfo.name
            new.titleVisibility = .hidden // the page has its own, next to the tabs
            new.titlebarAppearsTransparent = true
            // Only there to give the top of the window the height of the tabs.
            new.toolbar = NSToolbar()
            new.toolbarStyle = .unified
            new.titlebarSeparatorStyle = .none
            new.isReleasedWhenClosed = false
            new.delegate = self
            new.appearance = settings.values.uiAppearance.appearance
            new.contentView = NSHostingView(rootView: MainView())
            new.contentMinSize = NSSize(width: 920, height: 640)
            new.center()
            new.setFrameAutosaveName("Main")
            window = new
        }
        Wallpaper.shared.isOpen = true
        Desktop.shared.isWindowOpen = true
        Wallpaper.shared.refresh()
        Neighbour.shared.askAgain()
        // In the Dock and with a menu bar as long as the window is open.
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        // Not with the cursor in the first number.
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        store.saveNow()
        // Without the window there is nothing to animate or keep in memory.
        window?.contentView = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
        Wallpaper.shared.rest()
        Desktop.shared.isWindowOpen = false
        // When SwiftUI has cleaned up as well.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard self?.window == nil else { return }
            Images.forget()
            Wallpaper.tidyMemory()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // The wallpaper may have changed meanwhile.
        if window != nil { Wallpaper.shared.refresh() }
    }

    // MARK: Menus

    /// Without the icon, opening the app is the only way to its window. Not when the Mac or an update starts it.
    private var isOpenedWithoutIcon: Bool {
        let isLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        return !settings.values.showsMenuIcon && !isLogin && !CommandLine.arguments.contains("--background")
    }

    private func showStatusItem(_ shows: Bool) {
        if !shows {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: AppInfo.name)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// Built again every time it opens, so it is always up to date.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, L("Open Widiko…"), #selector(openWindow))
        if let release = Updates.shared.available { add(menu, L("Version %@ is available", release.version) + "…", #selector(showUpdate)) }
        add(menu, Desktop.shared.isArranging ? L("Done arranging") : L("Arrange on desktop"), #selector(toggleArranging))
        add(menu, L("Show widgets"), #selector(toggleWidgets)).state = store.document.showsWidgets ? .on : .off
        menu.addItem(.separator())
        add(menu, L("Open at login"), #selector(toggleLogin)).state = LoginItem.isOn ? .on : .off
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Quit Widiko"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @discardableResult private func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func showUpdate() {
        openWindow()
        Editor.shared.tab = .settings
    }

    @objc private func toggleArranging() {
        if Desktop.shared.isArranging { Desktop.shared.setArranging(false) } else { startArranging() }
    }

    func startArranging() {
        // The window would be in the way; it comes back afterwards.
        if let window, window.isVisible {
            windowReturns = true
            window.orderOut(nil)
        }
        Desktop.shared.setArranging(true)
    }

    @objc private func toggleWidgets() { store.change { $0.showsWidgets.toggle() } }

    @objc private func toggleLogin() {
        LoginItem.set(!LoginItem.isOn)
        if store.message != nil { openWindow() }
    }

    @objc private func undoChange() { Editor.shared.undo() }
    @objc private func redoChange() { Editor.shared.redo() }

    private func makeMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = NSMenuItem(), menu = NSMenu(title: title)
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        let appMenu = submenu(AppInfo.name)
        appMenu.addItem(withTitle: L("About Widiko"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Hide Widiko"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: L("Quit Widiko"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = submenu(L("Edit"))
        add(edit, L("Undo"), #selector(undoChange), "z")
        add(edit, L("Redo"), #selector(redoChange), "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: L("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Select all"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windows = submenu(L("Window"))
        windows.addItem(withTitle: L("Minimise"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windows.addItem(withTitle: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
        NSApp.windowsMenu = windows
    }
}
