import AppKit
import Combine
import SwiftUI
import TimelyCore
import UniformTypeIdentifiers

extension Notification.Name {
    static let toggleTimelyTimer = Notification.Name("toggleTimelyTimer")
}

/// Nonactivating controls let the user keep working in the foreground app.
private final class FloatingTimerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// A keyboard-accessible menu surface that dismisses when focus leaves it.
private final class TimerMenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

/// Track hover even while another application has focus.
private final class FloatingTimerHostingView: NSHostingView<FloatingTimerView> {
    private var hoverArea: NSTrackingArea?
    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .enabledDuringMouseDrag],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
        if let window {
            let hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
            window.alphaValue = hovering ? 1 : 0.25
        }
    }

    override func mouseEntered(with event: NSEvent) { fade(to: 1) }
    override func mouseExited(with event: NSEvent) { fade(to: 0.25) }

    private func fade(to opacity: CGFloat) {
        guard let window else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = opacity
        }
    }
}

struct FloatingTimerView: View {
    @ObservedObject var app: AppModel
    let hide: () -> Void
    var openDashboard: () -> Void = {}
    var chooseProject: () -> Void = {}
    @State private var errorMessage: String?
    @AppStorage("timelyAccent") private var accent = "007AFF"
    @AppStorage("timelyAppearance") private var appearance = "System"

    private var project: Project? { app.ledger.mostRecentProjectID.flatMap { app.ledger.project($0) } }
    private var latest: Session? { app.ledger.sessions.max { $0.start < $1.start } }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ProjectDot(color: project.map { app.projectColor($0.id) } ?? TimelyStyle.secondary, size: 5)
                    Text(project?.name ?? "Choose Project").font(TimelyStyle.font(12, .medium)).lineLimit(1)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(elapsedLabel(app.ledger.active.map { context.date.timeIntervalSince($0.start) }
                                      ?? latest.map { ($0.stop ?? $0.start).timeIntervalSince($0.start) } ?? 0))
                        .font(TimelyStyle.font(29, .light)).monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay { FloatingTimerDragSurface(click: openDashboard) }
            TimerControl(running: app.ledger.active != nil, size: 56) { toggleTimer() }
                .disabled(app.loadError != nil)
        }
        .padding(.leading, 16).padding(.trailing, 12)
        .frame(width: 220, height: 88)
        .foregroundStyle(TimelyStyle.primary)
        .background(TimelyStyle.background, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(TimelyStyle.separator, lineWidth: 0.5))
        .tint(TimelyStyle.color(accent))
        .preferredColorScheme(appearance == "System" ? nil : appearance == "Dark" ? .dark : .light)
        .contextMenu {
            Button("Choose Project", action: chooseProject)
            Button("Hide Floating Timer", action: hide)
        }
        .alert("Timer Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private func toggleTimer() {
        do {
            if app.ledger.active != nil { try app.commit { try $0.stop(at: Date()) } }
            else if let project { try app.commit { try $0.start(project.id, at: Date()) } }
            else { chooseProject() }
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct FloatingTimerPicker: View {
    @StateObject private var model: PickerModel
    @ObservedObject var app: AppModel
    @Binding var isPresented: Bool

    init(app: AppModel, isPresented: Binding<Bool>) {
        self.app = app
        _isPresented = isPresented
        _model = StateObject(wrappedValue: PickerModel(app: app, message: nil))
    }

    var body: some View {
        ProjectPicker(model: model, app: app)
            .onAppear { model.dismiss = { isPresented = false } }
    }
}

/// A click opens the dashboard; a drag moves the window from anywhere in its display area.
private struct FloatingTimerDragSurface: NSViewRepresentable {
    let click: () -> Void

    func makeNSView(context: Context) -> DragView { DragView(click: click) }
    func updateNSView(_ view: DragView, context: Context) { view.click = click }

    final class DragView: NSView {
        var click: () -> Void
        private var mouseDownEvent: NSEvent?
        private var dragged = false

        init(click: @escaping () -> Void) {
            self.click = click
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel("Open Timely Window")
        }

        required init?(coder: NSCoder) { nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func accessibilityPerformPress() -> Bool { click(); return true }

        override func mouseDown(with event: NSEvent) {
            mouseDownEvent = event
            dragged = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let initial = mouseDownEvent, !dragged else { return }
            let distance = hypot(event.locationInWindow.x - initial.locationInWindow.x,
                                 event.locationInWindow.y - initial.locationInWindow.y)
            guard distance > 3 else { return }
            dragged = true
            window?.performDrag(with: initial)
        }

        override func mouseUp(with event: NSEvent) {
            if !dragged { click() }
            mouseDownEvent = nil
        }
    }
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
final class TimelyDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let app = AppModel()
    private lazy var journal = JournalModel(app: app)
    private var statusItem: NSStatusItem?
    private var journalWindow: NSWindow?
    private var floatingTimer: FloatingTimerPanel?
    private var popover: NSPopover?
    private var timerMenu: TimerMenuPanel?
    private var ticker: Timer?
    private var observations = Set<AnyCancellable>()
    private var ready = false
    private var pendingURLs: [URL] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installMenus()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.setAccessibilityIdentifier("Timely status item")
        item.button?.target = self
        item.button?.action = #selector(togglePicker)
        statusItem = item
        app.$ledger.sink { [weak self] ledger in self?.updateStatus(for: ledger) }.store(in: &observations)
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(updateClock(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        ready = true
        let queued = pendingURLs
        pendingURLs.removeAll()
        queued.forEach(handle)
        if queued.isEmpty { openJournal() }
        if UserDefaults.standard.bool(forKey: "floatingTimerVisible") {
            showFloatingTimer()
        }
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
        case .start(nil): showProjectSearch()
        case .startRecent:
            guard let id = app.ledger.mostRecentProjectID else {
                showPicker()
                return
            }
            do {
                try app.commit { try $0.start(id, at: Date()) }
                popover?.close()
            } catch { showPicker(message: error.localizedDescription) }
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
            button.image = NSImage(systemSymbolName: "stopwatch", accessibilityDescription: nil)
            button.image?.isTemplate = true
            let value = elapsedLabel(Date().timeIntervalSince(active.start)) + " · " + (ledger.project(active.projectID)?.name ?? "Project")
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
        if ledger.active != nil { button.imagePosition = .imageLeading }
    }

    @objc private func togglePicker() {
        if timerMenu?.isVisible == true { timerMenu?.orderOut(nil) }
        else if popover?.isShown == true { popover?.close() }
        else { DispatchQueue.main.async { [weak self] in self?.showPicker() } }
    }

    @objc private func openPicker() { showProjectSearch() }

    private func showProjectSearch(message: String? = nil) {
        timerMenu?.orderOut(nil)
        guard let button = statusItem?.button else { return }
        popover?.close()
        let panel = NSPopover()
        panel.behavior = .transient
        let model = PickerModel(app: app, message: message)
        model.dismiss = { [weak panel] in panel?.close() }
        panel.contentViewController = NSHostingController(rootView: ProjectPicker(model: model, app: app))
        popover = panel
        panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        panel.contentViewController?.view.window?.makeKey()
    }

    @objc private func toggleTimer() {
        openJournal()
        NotificationCenter.default.post(name: .toggleTimelyTimer, object: nil)
    }

    private func showPicker(message: String? = nil) {
        if let message { showProjectSearch(message: message); return }
        guard let button = statusItem?.button, let statusWindow = button.window else { return }
        popover?.close()
        timerMenu?.orderOut(nil)
        let panel = TimerMenuPanel(
            contentRect: NSRect(x: 0, y: 0, width: 352, height: 464),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.title = "Timer menu"
        panel.setAccessibilityRole(.window)
        panel.setAccessibilityLabel("Timer menu")
        panel.setAccessibilityIdentifier("Timer menu")
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: MenuBarDashboard(app: app, openDashboard: { [weak self] in
            self?.openJournal()
        }, showFloatingTimer: { [weak self] in
            self?.timerMenu?.orderOut(nil)
            self?.showFloatingTimer()
        }, chooseProject: { [weak self] in
            self?.showProjectSearch()
        }).clipShape(RoundedRectangle(cornerRadius: 18)))
        let anchor = statusWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = statusWindow.screen?.visibleFrame ?? anchor.insetBy(dx: -400, dy: -600)
        let x = min(max(anchor.midX - 176, screen.minX + 8), screen.maxX - 360)
        panel.setFrameOrigin(NSPoint(x: x, y: screen.maxY - 470))
        timerMenu = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func openJournal() {
        timerMenu?.orderOut(nil)
        popover?.close()
        if journalWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: JournalView(model: journal, app: app)))
            window.title = "Timely"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 480, height: 520)
            window.setContentSize(NSSize(width: 1120, height: 800))
            window.center()
            window.setFrameAutosaveName("TimelyJournal")
            #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if environment["TIMELY_TEST_LEDGER_PATH"] != nil {
                let width = Double(environment["TIMELY_TEST_WINDOW_WIDTH"] ?? "1120") ?? 1120
                let height = Double(environment["TIMELY_TEST_WINDOW_HEIGHT"] ?? "800") ?? 800
                window.setContentSize(NSSize(width: width, height: height))
                window.center()
            }
            #endif
            journalWindow = window
        }
        NSApp.activate()
        journalWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleFloatingTimer() {
        if floatingTimer?.isVisible == true {
            hideFloatingTimer()
        } else {
            showFloatingTimer()
        }
    }

    private func showFloatingTimer() {
        if floatingTimer == nil {
            let panel = FloatingTimerPanel(
                contentRect: NSRect(x: 0, y: 0, width: 220, height: 88),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false
            )
            panel.title = "Floating Timer"
            panel.setAccessibilityRole(.window)
            panel.setAccessibilityLabel("Floating Timer")
            panel.setAccessibilityIdentifier("Floating Timer")
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.alphaValue = 0.25
            panel.contentView = FloatingTimerHostingView(rootView: FloatingTimerView(app: app, hide: { [weak self] in
                self?.hideFloatingTimer()
            }, openDashboard: { [weak self] in
                self?.openJournal()
            }, chooseProject: { [weak self] in
                self?.openJournal()
                self?.journal.showingPicker = true
            }))
            panel.center()
            if !panel.setFrameUsingName("TimelyFloatingTimer") {
                if let screen = NSScreen.main {
                    panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 380, y: screen.visibleFrame.maxY - 84))
                }
            }
            // Recover a saved position if its display has since been disconnected.
            if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
                panel.center()
            }
            panel.setFrameAutosaveName("TimelyFloatingTimer")
            floatingTimer = panel
        }
        floatingTimer?.orderFrontRegardless()
        UserDefaults.standard.set(true, forKey: "floatingTimerVisible")
    }

    private func hideFloatingTimer() {
        floatingTimer?.orderOut(nil)
        UserDefaults.standard.set(false, forKey: "floatingTimerVisible")
    }

    @objc private func importCSV() {
        popover?.close()
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.message = "Import TimeScribe work sessions. Dates use your Mac’s current timezone."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            var count = 0
            try app.commit { count = try $0.importTimeScribeCSV(text) }
            openJournal()
            let alert = NSAlert()
            alert.messageText = "Import Complete"
            alert.informativeText = "Imported \(count) work sessions. Breaks and exact duplicates were skipped."
            alert.runModal()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func exportCSV() {
        popover?.close()
        NSApp.activate()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Timely-Export.csv"
        panel.message = "Export all sessions in TimeScribe format using your Mac’s current timezone."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try app.ledger.timeScribeCSV().write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func overview() { select(.overview) }
    @objc private func byDay() { select(.byDay) }
    @objc private func allTime() { select(.allTime) }
    private func select(_ mode: JournalModel.Mode) { openJournal(); journal.setMode(mode) }
    @objc private func back() { journal.back() }
    @objc private func editSession() { journal.openSelection() }
    @objc private func renameProject() { if let project = journal.project { journal.sheet = .rename(project) } }
    @objc private func copyQuicklink() { if let project = journal.project { journal.copy(project.id) } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleFloatingTimer) {
            item.title = floatingTimer?.isVisible == true ? "Hide Floating Timer" : "Show Floating Timer"
            return true
        }
        if item.action == #selector(byDay) || item.action == #selector(allTime) {
            item.state = item.action == (journal.mode == .byDay ? #selector(byDay) : #selector(allTime)) ? .on : .off
            return journal.sheet == nil
        }
        if item.action == #selector(toggleTimer) {
            item.title = app.ledger.active == nil ? "Start Timer" : "Stop Timer"
            return app.loadError == nil && journal.sheet == nil
        }
        if item.action == #selector(importCSV) || item.action == #selector(exportCSV) {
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
        add(application, "Open Dashboard", #selector(openJournal), "d", target: self)
        application.addItem(.separator())
        add(application, "Quit Timely", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let file = menu("File")
        add(file, "Import CSV…", #selector(importCSV), target: self)
        add(file, "Export CSV…", #selector(exportCSV), target: self)
        let timerMenu = menu("Timer")
        add(timerMenu, "Show Timer Menu", #selector(togglePicker), target: self)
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
        let floatingItem = view.addItem(withTitle: "Show Floating Timer", action: #selector(toggleFloatingTimer), keyEquivalent: "f")
        floatingItem.target = self
        floatingItem.keyEquivalentModifierMask = [.command, .shift]
        view.addItem(.separator())
        add(view, "Overview", #selector(overview), "0", target: self)
        add(view, "By day", #selector(byDay), "1", target: self)
        add(view, "By project", #selector(allTime), "2", target: self)
        view.addItem(.separator())
        add(view, "Back", #selector(back), "[", target: self)
        let window = menu("Window")
        add(window, "Close", #selector(NSWindow.performClose(_:)), "w")
        add(window, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        NSApp.windowsMenu = window
        NSApp.mainMenu = bar
    }
}
