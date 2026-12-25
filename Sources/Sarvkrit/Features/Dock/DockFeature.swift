import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import UserNotifications

/// The second dock. A surface for widgets, not a second copy of the features it shows.
///
/// Ships off. `requirements` is empty on purpose: the bar itself asks for nothing, and a widget
/// asks only once it has been added. Same rule as the Shelf.
final class DockFeature: Feature, ObservableObject {
    let id = "dock"
    let category = FeatureCategory.system
    let title = "Dock"
    let summary = "A second dock of live widgets"
    let details = """
        A bar of apps, folders, files, links and live widgets on any side of the screen. The Mac's own \
        Dock stays as it is.

        Most widgets never leave this Mac. Weather, currency and the ones for an online account ask \
        that service, only while they are on the Dock.
        """
    let symbolName = "dock.rectangle"
    var shortcutHint: String? { store.document.shortcut.displayString }
    let requirements: Set<Requirement> = []

    let store: DockStore
    let accounts: DockAccountStore
    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.dock)
    private var session: DockSession?

    /// Set by AppDelegate. The feature never imports the panel.
    var showDock: (() -> Void)?
    var hideDock: (() -> Void)?
    var dockIsVisible: (() -> Bool)?
    var relayout: (() -> Void)?

    @Published var isEditing = false
    @Published var isCollapsed = false
    @Published var flyout: DockFlyout?
    @Published var selectedItemID: UUID?
    @Published var draggingID: UUID?
    @Published var metrics: [UUID: DockMetricValue] = [:]
    @Published var phases: [UUID: DockWidgetPhase] = [:]
    @Published var weather: DockWeatherReading?
    @Published var nowPlaying: DockTrack?
    @Published var events: [DockEventLine] = []
    @Published var reminderLines: [DockReminderLine] = []
    @Published var photo: NSImage?
    @Published var mailCount: Int?
    @Published var mailCaption = ""
    @Published var accountStatus: [DockService: String] = [:]
    @Published var searchHits: [DockSearchHit] = []
    @Published var isRecording = false
    @Published var recordingDuration: TimeInterval = 0
    @Published var recentEmoji: [String] = []

    private var collapseWork: DispatchWorkItem?
    private var revealWork: DispatchWorkItem?
    private let defaults: UserDefaults

    init(
        store: DockStore = DockStore(),
        accounts: DockAccountStore = DockAccountStore(),
        defaults: UserDefaults = .standard
    ) {
        self.store = store
        self.accounts = accounts
        self.defaults = defaults
        if let stored = defaults.stringArray(forKey: Self.emojiKey) {
            recentEmoji = stored
        }
    }

    func activate() {
        store.materialize()
        registerHotkey()
        session = DockSession(feature: self)
        session?.start()
        showDock?()
        relayout?()
    }

    func deactivate() {
        session?.stop()
        session = nil
        hotkey.unregister()
        isEditing = false
        flyout = nil
        hideDock?()
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(DockDetailView(feature: self))
    }

    @MainActor
    func trayPanels() -> [TrayPanel] {
        [TrayPanel(id: "dock", title: "Dock", symbolName: symbolName, accessory: LiveValue(source: store) {
            $0.document.activeProfile.name
        }) {
            DockTrayView(feature: self)
        }]
    }

    func registerHotkey() {
        let document = store.document
        let status = hotkey.register(keyCode: document.keyCode, modifiers: document.carbonModifiers) { [weak self] in
            DispatchQueue.main.async { self?.toggle() }
        }
        HotkeyClash.report(status, shortcut: document.shortcut.displayString, feature: title)
    }

    /// Puts the bar away, or brings it back from away or from its line.
    func toggle() {
        if isCollapsed {
            expand()
            return
        }
        if dockIsVisible?() == true {
            hideDock?()
        } else {
            showDock?()
        }
    }

    func setCollapsed(_ collapsed: Bool) {
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        relayout?()
    }

    func pointer(inside: Bool, reduceMotion: Bool) {
        guard store.document.activeProfile.autoHide else { return }
        collapseWork?.cancel()
        revealWork?.cancel()
        if inside {
            let work = DispatchWorkItem { [weak self] in self?.setCollapsed(false) }
            revealWork = work
            let delay = reduceMotion ? 0 : DockMetrics.revealDelay
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else if !isEditing {
            let work = DispatchWorkItem { [weak self] in self?.setCollapsed(true) }
            collapseWork = work
            let delay = reduceMotion ? 0 : DockMetrics.hideDelay
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    func expand() {
        setCollapsed(false)
        showDock?()
    }

    func beginEditing() {
        isEditing = true
        setCollapsed(false)
        showDock?()
    }

    func endEditing() { isEditing = false }

    func setEdge(_ edge: DockEdge) {
        store.updateActive { $0.edge = edge }
        relayout?()
    }

    func addNote(_ text: String) {
        var widget = DockWidget(kind: .notes)
        widget.config.note = text
        store.updateActive { $0.items.append(DockItem(kind: .widget(widget))) }
        relayout?()
    }

    func addWidget(_ kind: DockWidgetKind) {
        let item = DockItem(kind: .widget(DockWidget(kind: kind)))
        store.updateActive { $0.items.append(item) }
        session?.refreshNow()
        relayout?()
    }

    func addApp(path: String) {
        store.updateActive { $0.items.append(DockItem(kind: .app(path: path))) }
        relayout?()
    }

    func addFolder(path: String) {
        store.updateActive { $0.items.append(DockItem(kind: .folder(path: path))) }
        relayout?()
    }

    func addFile(path: String) {
        store.updateActive { $0.items.append(DockItem(kind: .file(path: path))) }
        relayout?()
    }

    func addBookmark(title: String, url: String) {
        store.updateActive { $0.items.append(DockItem(kind: .bookmark(title: title, url: url))) }
        relayout?()
    }

    func addSeparator() {
        store.updateActive { $0.items.append(DockItem(kind: .separator)) }
        relayout?()
    }

    func remove(_ id: UUID) {
        store.updateActive { $0.items.removeAll { $0.id == id } }
        relayout?()
    }

    func move(_ id: UUID, before target: UUID) {
        store.updateActive { profile in
            guard let from = profile.items.firstIndex(where: { $0.id == id }),
                  let to = profile.items.firstIndex(where: { $0.id == target }),
                  from != to
            else { return }
            let item = profile.items.remove(at: from)
            profile.items.insert(item, at: to)
        }
        relayout?()
    }

    func updateWidget(_ id: UUID, _ body: (inout DockWidgetConfig) -> Void) {
        store.updateActive { profile in
            guard let index = profile.items.firstIndex(where: { $0.id == id }),
                  case .widget(var widget) = profile.items[index].kind
            else { return }
            body(&widget.config)
            profile.items[index].kind = .widget(widget)
        }
    }

    func widgetConfig(_ id: UUID) -> DockWidgetConfig? {
        guard case .widget(let widget) = store.document.activeProfile.items.first(where: { $0.id == id })?.kind else {
            return nil
        }
        return widget.config
    }

    func selectProfile(_ id: UUID) {
        store.mutate { $0.activeProfileID = id }
        session?.refreshNow()
        relayout?()
    }

    func newProfile(named name: String) {
        let profile = DockProfile(name: name, items: [DockItem(kind: .widget(DockWidget(kind: .clock)))])
        store.mutate { document in
            document.profiles.append(profile)
            document.activeProfileID = profile.id
        }
        relayout?()
    }

    func duplicateActive() {
        var copy = store.document.activeProfile
        copy.id = UUID()
        copy.items = copy.items.map { DockItem(kind: $0.kind) }
        copy.name = copy.name + " copy"
        store.mutate { document in
            document.profiles.append(copy)
            document.activeProfileID = copy.id
        }
        relayout?()
    }

    func renameActive(_ name: String) {
        store.updateActive { $0.name = name }
    }

    /// False when it would remove the last profile.
    @discardableResult
    func deleteActive() -> Bool {
        let document = store.document
        guard document.profiles.count > 1 else { return false }
        let id = document.activeProfileID
        store.mutate { $0.profiles.removeAll { $0.id == id } }
        session?.refreshNow()
        relayout?()
        return true
    }

    func setShortcut(_ shortcut: WindowShortcut) {
        store.mutate { $0.shortcut = shortcut }
        // Only while it is on. A Dock that is off must not hold on to a key.
        if session != nil { registerHotkey() }
    }

    func rememberEmoji(_ emoji: String) {
        recentEmoji.removeAll { $0 == emoji }
        recentEmoji.insert(emoji, at: 0)
        recentEmoji = Array(recentEmoji.prefix(16))
        defaults.set(recentEmoji, forKey: Self.emojiKey)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(emoji, forType: .string)
    }

    func enableFeature(id: String) {
        guard let feature = AppState.shared.feature(withID: id) else { return }
        AppState.shared.setEnabled(feature, true)
    }

    func featureEnabled(_ id: String) -> Bool {
        guard let feature = AppState.shared.feature(withID: id) else { return false }
        return AppState.shared.isEnabled(feature)
    }

    func togglePomodoro(_ id: UUID) { session?.togglePomodoro(itemID: id) }
    func skipPomodoro(_ id: UUID) { session?.skipPomodoro(itemID: id) }
    func search(_ query: String, scope: String) { session?.search(query, scope: scope) }
    func toggleMemo() { session?.toggleMemo() }
    func memoURLs() -> [URL] { session?.memoURLs() ?? [] }
    func completeReminder(_ id: String) { session?.completeReminder(id: id) }
    func addReminder(_ title: String) { session?.addReminder(title: title) }
    func refresh() { session?.refreshNow(force: true) }
    /// Asks only for what a changed setting made out of date.
    func settingsChanged() { session?.refreshNow() }

    func moveSelection(_ delta: Int) {
        let items = store.document.activeProfile.items
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == selectedItemID } ?? (delta > 0 ? -1 : 0)
        let next = min(max(current + delta, 0), items.count - 1)
        selectedItemID = items[next].id
    }

    func activateSelection() {
        guard let id = selectedItemID else { return }
        NotificationCenter.default.post(name: .dockActivateItem, object: id)
    }

    func testAccount(_ service: DockService) {
        accountStatus[service] = "Checking…"
        Task {
            let message = await session?.test(service) ?? "Dock is off"
            await MainActor.run { accountStatus[service] = message }
        }
    }

    private static let emojiKey = "dock.recentEmoji"
}

enum DockFlyout: Equatable {
    case folder(UUID)
    case emoji(UUID)
    case memos(UUID)
    case search(UUID)
}

struct DockSearchHit: Identifiable, Equatable {
    var path: String
    var title: String
    var id: String { path }
}

struct DockEventLine: Identifiable, Equatable {
    var id: String
    var time: String
    var title: String
    var allDay: Bool
}

struct DockReminderLine: Identifiable, Equatable {
    var id: String
    var title: String
    var overdue: Bool
}

struct DockTrack: Equatable {
    var title: String
    var artist: String
    var elapsed: Double
    var duration: Double
    var artwork: Data?
    var playing: Bool
}

extension Notification.Name {
    static let dockActivateItem = Notification.Name("ai.psylief.sarvkrit.dock.activate")
}
