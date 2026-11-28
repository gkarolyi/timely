import AppKit
import Combine
import SwiftUI
import TimelyCore

extension Notification.Name {
    static let toggleTimelyTimer = Notification.Name("toggleTimelyTimer")
}

@main
@MainActor
struct Timely {
    static func main() {
        let application = NSApplication.shared
        let delegate = TimelyDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class TimelyDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSToolbarDelegate {
    private let app = AppModel()
    private lazy var journal = JournalModel(app: app)
    private var statusItem: NSStatusItem?
    private var journalWindow: NSWindow?
    private var popover: NSPopover?
    private var ticker: Timer?
    private var observations = Set<AnyCancellable>()
    private var ready = false
    private var pendingURLs: [URL] = []
    private let toolbarID = NSToolbarItem.Identifier("SummaryView")
    private weak var viewSelector: NSSegmentedControl?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePicker)
        statusItem = item
        app.$ledger.sink { [weak self] ledger in self?.updateStatus(for: ledger) }.store(in: &observations)
        journal.$mode.sink { [weak self] mode in
            self?.viewSelector?.selectedSegment = mode == .byDay ? 0 : 1
        }.store(in: &observations)
        journal.$sheet.sink { [weak self] sheet in
            self?.viewSelector?.isEnabled = sheet == nil
        }.store(in: &observations)
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(updateClock(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        ready = true
        let queued = pendingURLs
        pendingURLs.removeAll()
        queued.forEach(handle)
        if queued.isEmpty { openJournal() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if ready { urls.forEach(handle) } else { pendingURLs.append(contentsOf: urls) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openJournal()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func handle(_ url: URL) {
        guard let route = Quicklink(url: url) else { return }
        switch route {
        case .journal: openJournal()
        case .start(nil): showPicker()
        case .invalidProject: showPicker(message: TrackingError.unknownProject.localizedDescription)
        case let .start(.some(id)):
            do {
                let now = Date()
                try app.commit { try $0.start(id, at: now) }
                popover?.close()
            } catch { showPicker(message: error.localizedDescription) }
        case .stop:
            do {
                let now = Date()
                try app.commit { try $0.stop(at: now) }
                popover?.close()
            } catch { showPicker(message: error.localizedDescription) }
        }
    }

    @objc private func updateClock(_ timer: Timer) { updateStatus(for: app.ledger) }

    private func updateStatus(for ledger: Ledger) {
        guard let button = statusItem?.button else { return }
        if let active = ledger.active {
            button.image = nil
            let value = elapsedLabel(Date().timeIntervalSince(active.start))
            if button.title != value {
                button.attributedTitle = NSAttributedString(string: value, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                ])
            }
            let label = "Timely: Tracking \(ledger.project(active.projectID)?.name ?? "project")"
            button.setAccessibilityLabel(label)
            button.setAccessibilityValue(value)
            button.toolTip = label
        } else {
            if button.image == nil {
                button.title = ""
                button.image = NSImage(systemSymbolName: "stopwatch", accessibilityDescription: nil)
                button.image?.isTemplate = true
                button.imagePosition = .imageOnly
            }
            button.setAccessibilityLabel("Timely: Not tracking")
            button.setAccessibilityValue(nil)
            button.toolTip = "Open Timely project picker"
        }
        if ledger.active != nil { button.imagePosition = .noImage }
    }

    @objc private func togglePicker() {
        if popover?.isShown == true { popover?.close() } else { showPicker() }
    }

    @objc private func openPicker() { showPicker() }

    @objc private func toggleTimer() {
        openJournal()
        NotificationCenter.default.post(name: .toggleTimelyTimer, object: nil)
    }

    private func showPicker(message: String? = nil) {
        guard let button = statusItem?.button else { return }
        popover?.close()
        let panel = NSPopover()
        panel.behavior = .transient
        let model = PickerModel(app: app, message: message)
        model.dismiss = { [weak panel] in panel?.close() }
        let host = NSHostingController(rootView: ProjectPicker(model: model, app: app) { [weak self] in
            self?.openJournal()
        })
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        popover = panel
        NSApp.activate()
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func openJournal() {
        popover?.close()
        if journalWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: JournalView(model: journal, app: app)))
            window.title = "Timely"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 480, height: 295)
            window.setContentSize(NSSize(width: 540, height: 370))
            window.center()
            window.setFrameAutosaveName("TimelyJournal")
            let toolbar = NSToolbar(identifier: "TimelyJournalToolbar")
            toolbar.delegate = self
            toolbar.allowsUserCustomization = false
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
            window.toolbarStyle = .unifiedCompact
            journalWindow = window
        }
        NSApp.activate()
        journalWindow?.makeKeyAndOrderFront(nil)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, toolbarID] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == toolbarID else { return nil }
        let control = NSSegmentedControl(labels: JournalModel.Mode.allCases.map(\.rawValue), trackingMode: .selectOne,
                                         target: self, action: #selector(selectMode(_:)))
        control.setAccessibilityLabel("Journal view")
        control.selectedSegment = journal.mode == .byDay ? 0 : 1
        control.isEnabled = journal.sheet == nil
        viewSelector = control
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = "Journal View"
        item.view = control
        item.autovalidates = false
        return item
    }

    @objc private func selectMode(_ control: NSSegmentedControl) { select(control.selectedSegment == 0 ? .byDay : .allTime) }
    @objc private func byDay() { select(.byDay) }
    @objc private func allTime() { select(.allTime) }
    private func select(_ mode: JournalModel.Mode) { openJournal(); journal.setMode(mode) }
    @objc private func back() { journal.back() }
    @objc private func editSession() { journal.openSelection() }
    @objc private func renameProject() { if let project = journal.project { journal.sheet = .rename(project) } }
    @objc private func copyQuicklink() { if let project = journal.project { journal.copy(project.id) } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(byDay) || item.action == #selector(allTime) {
            item.state = item.action == (journal.mode == .byDay ? #selector(byDay) : #selector(allTime)) ? .on : .off
            return journal.sheet == nil
        }
        if item.action == #selector(toggleTimer) {
            item.title = app.ledger.active == nil ? "Start Timer" : "Stop Timer"
            return app.loadError == nil && journal.sheet == nil
        }
        let journalFocused = journalWindow != nil && NSApp.keyWindow === journalWindow && journal.sheet == nil
        switch item.action {
        case #selector(back): return journalFocused && journal.detail != nil
        case #selector(editSession): return journalFocused && journal.selectedSession != nil
        case #selector(renameProject), #selector(copyQuicklink): return journalFocused && journal.project != nil
        default: return true
        }
    }

    private func installMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let root = NSMenuItem()
            let menu = NSMenu(title: title)
            root.submenu = menu
            bar.addItem(root)
            return menu
        }
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "", target: AnyObject? = nil) {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = target
        }
        let application = menu("Timely")
        add(application, "About Timely", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), target: NSApp)
        application.addItem(.separator())
        add(application, "Open Project Picker", #selector(openPicker), "p", target: self)
        add(application, "Open Journal", #selector(openJournal), "j", target: self)
        application.addItem(.separator())
        add(application, "Quit Timely", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let timerMenu = menu("Timer")
        let toggleItem = timerMenu.addItem(withTitle: "Start Timer", action: #selector(toggleTimer), keyEquivalent: "t")
        toggleItem.keyEquivalentModifierMask = [.command, .shift]
        toggleItem.target = self
        add(timerMenu, "Choose Project…", #selector(openPicker), target: self)
        let edit = menu("Edit")
        add(edit, "Cut", #selector(NSText.cut(_:)), "x")
        add(edit, "Copy", #selector(NSText.copy(_:)), "c")
        add(edit, "Paste", #selector(NSText.paste(_:)), "v")
        add(edit, "Select All", #selector(NSText.selectAll(_:)), "a")
        edit.addItem(.separator())
        add(edit, "Edit Session…", #selector(editSession), "e", target: self)
        add(edit, "Rename Project…", #selector(renameProject), target: self)
        add(edit, "Copy Raycast Quicklink", #selector(copyQuicklink), target: self)
        let view = menu("View")
        add(view, "By Day", #selector(byDay), "1", target: self)
        add(view, "All Time", #selector(allTime), "2", target: self)
        view.addItem(.separator())
        add(view, "Back", #selector(back), "[", target: self)
        let window = menu("Window")
        add(window, "Close", #selector(NSWindow.performClose(_:)), "w")
        add(window, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }
}
