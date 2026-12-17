import AppIntents
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Your known locations and the shortcut, in UserDefaults.
final class OpenPathStore: ObservableObject {
    static let shared = OpenPathStore()

    static let defaultRoots = ["~/dev", "~/work", "~/Documents", "~/Desktop", "~/Downloads"]
    static let defaultShortcut = WindowShortcut(keyCode: Int64(kVK_ANSI_B),
                                                modifiers: [.maskControl, .maskAlternate])
    private static let rootsKey = "openPath.roots"
    private static let shortcutKey = "openPath.shortcut"
    private let defaults: UserDefaults

    @Published var roots: [String] {
        didSet { if roots != oldValue { defaults.set(roots, forKey: Self.rootsKey) } }
    }

    @Published var shortcut: WindowShortcut {
        didSet {
            if shortcut != oldValue, let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: Self.shortcutKey)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.roots = defaults.stringArray(forKey: Self.rootsKey) ?? Self.defaultRoots
        self.shortcut = defaults.data(forKey: Self.shortcutKey)
            .flatMap { try? JSONDecoder().decode(WindowShortcut.self, from: $0) } ?? Self.defaultShortcut
    }

    /// Off the main thread: searching runs `mdfind`. Takes the roots as a copy, read on the
    /// main thread, so Settings can change them meanwhile.
    static func resolve(_ text: String, roots: [String]) -> [PathResolver.Found] {
        PathResolver.resolve(text, roots: roots, home: NSHomeDirectory(), lookup: DiskPathLookup())
    }
}

/// Select a path — even a partial one, or one inside a sentence — press ⌃⌥B, and it opens.
final class OpenPathFeature: Feature {
    static let featureID = "open-path"

    let id = featureID
    let category = FeatureCategory.files
    let title = "Open Path"
    let summary = "Open the file or folder in your selection"
    var details: String { """
        Select a file or folder path anywhere and press \(OpenPathStore.shared.shortcut.displayString). \
        It doesn't have to be complete: "Features/AI/Core" or "AIClient.swift:42" is searched for \
        in your known locations. Folders open in Finder, files in their usual app — except ones \
        that would run, like scripts, which are shown in Finder. When there are several matches, \
        you pick. The Open Path action in Spotlight does the same with what you type.
        """ }
    let symbolName = "folder.badge.questionmark"
    var shortcutHint: String? { OpenPathStore.shared.shortcut.displayString }
    let requirements: Set<Requirement> = []

    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.openPath)
    private let menu = OpenPathMenu()
    private var isActive = false
    private var isWorking = false

    func activate() { isActive = true; applyHotkey() }
    func deactivate() { isActive = false; applyHotkey() }

    func applyHotkey() {
        guard isActive else { return hotkey.unregister() }
        let shortcut = OpenPathStore.shared.shortcut
        let status = hotkey.register(keyCode: UInt32(shortcut.keyCode),
                        modifiers: CarbonModifiers.from(shortcut.flags)) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.openFromSelection() } }
        }
        HotkeyClash.report(status, shortcut: shortcut.displayString, feature: "Open Path")
    }

    @MainActor
    private func openFromSelection() {
        guard AXIsProcessTrusted() else {
            return ToastPresenter.shared.show("Allow Sarvkrit in Accessibility settings first",
                                              symbolName: "lock")
        }
        guard !isWorking else { return }   // a second press while the first is still searching
        isWorking = true
        SelectionReader.read { selection in
            guard let selection, !selection.isEmpty else {
                self.isWorking = false
                return ToastPresenter.shared.show("Select a file or folder path first", symbolName: "folder")
            }
            // Read on the main thread, where Settings changes them; searched on a copy.
            let roots = OpenPathStore.shared.roots
            DispatchQueue.global(qos: .userInitiated).async {
                let found = OpenPathStore.resolve(selection, roots: roots)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.isWorking = false
                        self.show(found)
                    }
                }
            }
        }
    }

    @MainActor
    private func show(_ found: [PathResolver.Found]) {
        switch found.count {
        case 0: ToastPresenter.shared.show("No file or folder found for the selection", symbolName: "folder")
        case 1: Self.open(found[0])
        default: menu.show(found)
        }
    }

    static func open(_ item: PathResolver.Found) {
        let url = URL(fileURLWithPath: item.path)
        let isExecutable = !item.isDirectory && FileManager.default.isExecutableFile(atPath: item.path)
        if PathResolver.shouldRevealInsteadOfOpening(item.path, isDirectory: item.isDirectory,
                                                     isExecutable: isExecutable) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(OpenPathDetailView(feature: self, store: .shared))
    }
}

/// The menu at the pointer when several items match.
final class OpenPathMenu: NSObject {
    private var items: [PathResolver.Found] = []
    private var chose = false

    func show(_ found: [PathResolver.Found]) {
        items = found
        let menu = NSMenu()
        let title = NSMenuItem(title: "Open…", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        for (index, item) in found.enumerated() {
            let entry = NSMenuItem(title: (item.path as NSString).abbreviatingWithTildeInPath,
                                   action: #selector(open(_:)), keyEquivalent: "")
            entry.image = NSWorkspace.shared.icon(forFile: item.path)
            entry.image?.size = NSSize(width: 16, height: 16)
            entry.target = self
            entry.tag = index
            menu.addItem(entry)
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
        guard items.indices.contains(sender.tag) else { return }
        OpenPathFeature.open(items[sender.tag])
    }
}

/// The Spotlight and Shortcuts action: type or paste a path, the best match opens.
struct OpenPathIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Path"
    static var description = IntentDescription("Opens a file or folder from a full or partial path.")
    static var openAppWhenRun = false

    @Parameter(title: "Path", requestValueDialog: "Which file or folder?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let feature = AppState.shared.feature(withID: OpenPathFeature.featureID),
              AppState.shared.isEnabled(feature) else {
            throw OpenPathIntentError.message("Open Path is turned off in Sarvkrit.")
        }
        let query = text
        let roots = OpenPathStore.shared.roots
        let found = await Task.detached { OpenPathStore.resolve(query, roots: roots) }.value
        guard let best = found.first else {
            throw OpenPathIntentError.message("No file or folder found for “\(query)”.")
        }
        OpenPathFeature.open(best)
        return .result()
    }
}

enum OpenPathIntentError: Error, CustomLocalizedStringResourceConvertible {
    case message(String)
    var localizedStringResource: LocalizedStringResource {
        switch self { case .message(let text): return "\(text)" }
    }
}

/// The shortcut, as an owner the shared recorder understands.
enum OpenPathShortcutAction: ShortcutOwner {
    case open
    var shortcutTitle: String { "Open Path" }
}

struct OpenPathDetailView: View {
    let feature: OpenPathFeature
    @ObservedObject var store: OpenPathStore
    @EnvironmentObject private var app: AppState
    @State private var newRoot = ""

    var body: some View {
        Form {
            Section {
                Toggle("Enable Open Path", isOn: app.binding(for: feature))
                LabeledContent("Shortcut") {
                    ShortcutRecorderView(
                        action: OpenPathShortcutAction.open, current: store.shortcut, existing: [:],
                        // Delete puts the default back, so there is always a way to trigger it.
                        onRecord: { shortcut in
                            store.shortcut = shortcut ?? OpenPathStore.defaultShortcut
                            feature.applyHotkey()
                        },
                        onRecordingChanged: { _ in })
                }
            } footer: {
                Text(feature.details).font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(store.roots, id: \.self) { root in
                    HStack {
                        Text(root).font(.system(size: 12).monospaced())
                        Spacer()
                        Button {
                            store.roots.removeAll { $0 == root }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(root)")
                    }
                }
                HStack {
                    TextField("~/projects", text: $newRoot)
                        .onSubmit(addRoot)
                    Button("Add", action: addRoot)
                        .disabled(newRoot.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Known locations")
            } footer: {
                Text("Partial paths are searched for inside these folders.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Open Path")
    }

    private func addRoot() {
        let root = newRoot.trimmingCharacters(in: .whitespaces)
        guard !root.isEmpty, !store.roots.contains(root) else { return }
        store.roots.append(root)
        newRoot = ""
    }
}
