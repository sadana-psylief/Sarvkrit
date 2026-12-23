import AppKit
import Carbon.HIToolbox
import Foundation
import SwiftUI

/// Your list of quick links, kept in UserDefaults as JSON.
final class QuickLinksStore: ObservableObject {
    static let shared = QuickLinksStore()

    private static let key = "quickLinks.links"
    private let defaults: UserDefaults

    @Published var links: [QuickLink] {
        didSet {
            guard links != oldValue else { return }
            save()
            // So Spotlight's list of actions shows the new names.
            QuickLinksShortcuts.refresh()
        }
    }

    /// What opens the issue in the selection. ⌃⌥L unless you change it.
    @Published var selectionShortcut: WindowShortcut {
        didSet {
            guard selectionShortcut != oldValue,
                  let data = try? JSONEncoder().encode(selectionShortcut) else { return }
            defaults.set(data, forKey: Self.shortcutKey)
        }
    }

    static let defaultSelectionShortcut = WindowShortcut(
        keyCode: Int64(kVK_ANSI_L), modifiers: [.maskControl, .maskAlternate])
    private static let shortcutKey = "quickLinks.selectionShortcut"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.links = Self.load(from: defaults)
        self.selectionShortcut = defaults.data(forKey: Self.shortcutKey)
            .flatMap { try? JSONDecoder().decode(WindowShortcut.self, from: $0) }
            ?? Self.defaultSelectionShortcut
    }

    func link(withID id: UUID) -> QuickLink? {
        links.first { $0.id == id }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(links) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.key)
    }

    private static func load(from defaults: UserDefaults) -> [QuickLink] {
        guard let text = defaults.string(forKey: key),
              let links = try? JSONDecoder().decode([QuickLink].self, from: Data(text.utf8))
        else { return [] }
        return links
    }
}

/// Open an issue or a pull request by number, from Spotlight or the Shortcuts app.
///
/// The actions themselves are App Intents (`QuickLinkIntents.swift`). This feature is their
/// switch and their settings: turned off, the actions say so and open nothing.
final class QuickLinksFeature: Feature {
    static let featureID = "quick-links"

    let id = featureID
    let category = FeatureCategory.system
    let title = "Quick Links"
    let summary = "Open an issue by number from Spotlight"
    var details: String { """
        Select text anywhere and press \(QuickLinksStore.shared.selectionShortcut.displayString): \
        Sarvkrit finds the issue or pull request in it — APP-1234, #512, or a full link — and \
        opens it in your browser. When it can't tell which service a number belongs to, or finds \
        several, it asks.

        Or type a number in Spotlight with the Open Quick Link action. Each service is one line: \
        a name, a link pattern with {project} and {id}, and the project to use when there is only \
        a number. Sarvkrit only opens the address; it never connects to the service.
        """ }
    let symbolName = "link"
    var shortcutHint: String? { QuickLinksStore.shared.selectionShortcut.displayString }
    /// None for the feature: Spotlight works without any. ⌃⌥L reads another app's selection,
    /// which needs Accessibility, so it checks for itself and says so.
    let requirements: Set<Requirement> = []

    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.quickLinksSelection)
    private let menu = QuickLinkMenu()

    private var isActive = false

    func activate() {
        isActive = true
        QuickLinksShortcuts.refresh()
        applyHotkey()
    }

    func deactivate() {
        isActive = false
        hotkey.unregister()
    }

    /// (Re)registers the selection shortcut; called again when you record a new one.
    func applyHotkey() {
        guard isActive else { return hotkey.unregister() }
        let shortcut = QuickLinksStore.shared.selectionShortcut
        let status = hotkey.register(
            keyCode: UInt32(shortcut.keyCode),
            // Carbon masks, not CGEventFlags — see `CarbonModifiers`.
            modifiers: CarbonModifiers.from(shortcut.flags)
        ) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.openFromSelection() } }
        }
        HotkeyClash.report(status, shortcut: shortcut.displayString, feature: "Quick Links")
    }

    /// ⌃⌥L: read the selection, find what it refers to, open it or ask.
    @MainActor
    private func openFromSelection() {
        guard AXIsProcessTrusted() else {
            return ToastPresenter.shared.show("Allow Sarvkrit in Accessibility settings first",
                                              symbolName: "lock")
        }
        SelectionReader.read { [weak self] selection in
            MainActor.assumeIsolated { self?.handle(selection) }
        }
    }

    @MainActor
    private func handle(_ selection: String?) {
        let links = QuickLinksStore.shared.links
        guard !links.isEmpty else {
            return ToastPresenter.shared.show("Add a link in Quick Links settings first",
                                              symbolName: "link")
        }
        guard let selection, !selection.isEmpty else {
            return ToastPresenter.shared.show("Select an issue or PR first", symbolName: "link")
        }
        let found = QuickLinkDetector.matches(in: selection, links: links)
        switch found.count {
        case 0:
            ToastPresenter.shared.show("No issue or PR found in the selection", symbolName: "link")
        case 1:
            NSWorkspace.shared.open(found[0].url)
        default:
            menu.show(found)
        }
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(QuickLinksDetailView(feature: self, store: .shared))
    }
}

struct QuickLinksDetailView: View {
    let feature: QuickLinksFeature
    @ObservedObject var store: QuickLinksStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section {
                Toggle("Enable Quick Links", isOn: app.binding(for: feature))
            } footer: {
                Text(feature.details)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Open issue in selection") {
                    ShortcutRecorderView(
                        action: QuickLinksShortcutAction.openSelection,
                        current: store.selectionShortcut,
                        existing: [:],
                        // Delete puts the default back, so there is always a way to trigger it.
                        onRecord: { shortcut in
                            store.selectionShortcut = shortcut ?? QuickLinksStore.defaultSelectionShortcut
                            feature.applyHotkey()
                        },
                        onRecordingChanged: { _ in })
                }
            } header: {
                Text("Shortcut")
            } footer: {
                Text("Select text anywhere and press it. Click to change; Delete restores ⌃⌥L.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach($store.links) { $link in
                    HStack(spacing: Theme.Space.sm) {
                        TextField("Name", text: $link.name)
                            .frame(width: 90)
                        TextField("https://linear.app/acme/issue/{project}-{id}", text: $link.pattern)
                        TextField("Project", text: $link.defaultProject)
                            .frame(width: 130)
                        Button {
                            store.links.removeAll { $0.id == link.id }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(link.name)")
                    }
                    .labelsHidden()
                }
                Button("Add Link") {
                    store.links.append(QuickLink(name: "", pattern: "https://", defaultProject: ""))
                }
            } header: {
                Text("Links")
            } footer: {
                Text("""
                    Name · link pattern · default project. {id} is what you type; {project} is \
                    the part before - or #, or the default project when you type only a number.
                    """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Quick Links")
    }
}

/// The small menu at the pointer when the selection could mean more than one thing.
final class QuickLinkMenu: NSObject {
    private var urls: [URL] = []
    private var chose = false

    func show(_ matches: [QuickLinkDetector.Match]) {
        urls = matches.map(\.url)
        let menu = NSMenu()
        let title = NSMenuItem(title: "Open…", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        for (index, match) in matches.enumerated() {
            let item = NSMenuItem(title: "\(match.linkName)  \(match.label)",
                                  action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        // A menu-bar app has to be active for the menu to take the keyboard — and gives it back
        // when nothing was chosen, so you keep typing where you were.
        let previous = NSWorkspace.shared.frontmostApplication
        chose = false
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        if !chose, previous?.processIdentifier != NSRunningApplication.current.processIdentifier {
            previous?.activate()
        }
    }

    @objc private func open(_ sender: NSMenuItem) {
        chose = true
        guard urls.indices.contains(sender.tag) else { return }
        NSWorkspace.shared.open(urls[sender.tag])
    }
}

/// The selection shortcut, as an owner the shared recorder understands.
enum QuickLinksShortcutAction: ShortcutOwner {
    case openSelection
    var shortcutTitle: String { "Open Issue in Selection" }
}
