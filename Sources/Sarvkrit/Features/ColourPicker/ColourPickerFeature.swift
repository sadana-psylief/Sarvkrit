import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The format, the shortcut and the last few colours, in UserDefaults.
final class ColourPickerStore: ObservableObject {
    static let shared = ColourPickerStore()

    static let defaultShortcut = WindowShortcut(keyCode: Int64(kVK_ANSI_C),
                                                modifiers: [.maskControl, .maskShift])
    static let recentLimit = 10
    private static let formatKey = "colourPicker.format"
    private static let shortcutKey = "colourPicker.shortcut"
    private static let recentKey = "colourPicker.recent"
    private let defaults: UserDefaults

    @Published var format: ColourFormat {
        didSet { if format != oldValue { defaults.set(format.rawValue, forKey: Self.formatKey) } }
    }

    @Published var shortcut: WindowShortcut {
        didSet {
            if shortcut != oldValue, let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: Self.shortcutKey)
            }
        }
    }

    /// Newest first, as HEX, whatever format is chosen.
    @Published private(set) var recent: [String] {
        didSet { if recent != oldValue { defaults.set(recent, forKey: Self.recentKey) } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.format = defaults.string(forKey: Self.formatKey).flatMap(ColourFormat.init) ?? .hex
        self.shortcut = defaults.data(forKey: Self.shortcutKey)
            .flatMap { try? JSONDecoder().decode(WindowShortcut.self, from: $0) } ?? Self.defaultShortcut
        self.recent = defaults.stringArray(forKey: Self.recentKey) ?? []
    }

    /// Picking a colour again moves it to the front rather than listing it twice.
    func remember(_ colour: RGBAColour) {
        let hex = ColourFormat.hex.string(for: colour)
        recent = Array(([hex] + recent.filter { $0 != hex }).prefix(Self.recentLimit))
    }

    func clearRecent() { recent = [] }
}

/// Asks for a colour off the screen. A protocol so tests need no pointer.
protocol ColourSampling {
    /// Nil when it was cancelled. Called on the main thread.
    func sample(_ completion: @escaping (RGBAColour?) -> Void)
}

/// The system's own magnifier.
///
/// **This is why the feature needs no permission.** macOS reads the screen and hands over the one
/// colour that was clicked. Reading pixels ourselves would mean asking for Screen Recording.
struct SystemColourSampler: ColourSampling {
    func sample(_ completion: @escaping (RGBAColour?) -> Void) {
        NSColorSampler().show { colour in
            completion(colour?.usingColorSpace(.sRGB).map {
                RGBAColour(r: Double($0.redComponent), g: Double($0.greenComponent),
                           b: Double($0.blueComponent))
            })
        }
    }
}

/// Press ⌃⇧C, click anything on screen, and its colour is on the clipboard.
final class ColourPickerFeature: Feature {
    static let featureID = "colour-picker"

    let id = featureID
    let category = FeatureCategory.capture
    let title = "Colour Picker"
    let summary = "Copy the colour of anything on screen"
    var details: String { """
        Press \(store.shortcut.displayString) and the pointer becomes a magnifier. Click any point \
        on screen and its colour is copied, as HEX, RGB, HSL or SwiftUI. ⎋ cancels.

        Colours are given in sRGB, which is what the web and most design tools expect. It needs no \
        permissions: macOS shows the magnifier and tells Sarvkrit only the colour you clicked.
        """ }
    let symbolName = "eyedropper"
    var shortcutHint: String? { store.shortcut.displayString }
    let requirements: Set<Requirement> = []

    let store: ColourPickerStore
    private let sampler: ColourSampling
    private let copy: (String) -> Void
    private let announce: (String) -> Void
    private let hotkey = GlobalHotkey(id: GlobalHotkey.ID.colourPicker)
    private var isActive = false
    private var isPicking = false

    init(store: ColourPickerStore = .shared,
         sampler: ColourSampling = SystemColourSampler(),
         copy: @escaping (String) -> Void = ColourPickerFeature.copyToClipboard,
         announce: @escaping (String) -> Void = ColourPickerFeature.showToast) {
        self.store = store
        self.sampler = sampler
        self.copy = copy
        self.announce = announce
    }

    func activate() { isActive = true; applyHotkey() }
    func deactivate() { isActive = false; applyHotkey() }

    func applyHotkey() {
        guard isActive else { return hotkey.unregister() }
        let shortcut = store.shortcut
        let status = hotkey.register(keyCode: UInt32(shortcut.keyCode),
                                     modifiers: CarbonModifiers.from(shortcut.flags)) { [weak self] in
            DispatchQueue.main.async { self?.pick() }
        }
        HotkeyClash.report(status, shortcut: shortcut.displayString, feature: title)
    }

    func pick() {
        // A second press while the magnifier is up would put up a second one.
        guard !isPicking else { return }
        isPicking = true
        sampler.sample { [weak self] colour in
            guard let self else { return }
            isPicking = false
            guard let colour else { return }
            store.remember(colour)
            copyColour(colour)
        }
    }

    func copyColour(_ colour: RGBAColour, as format: ColourFormat? = nil) {
        let text = (format ?? store.format).string(for: colour)
        copy(text)
        announce("Copied \(text)")
    }

    static func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func showToast(_ message: String) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { ToastPresenter.shared.show(message, symbolName: "eyedropper") }
        }
    }

    @MainActor
    func makeDetailView() -> AnyView? {
        AnyView(ColourPickerDetailView(feature: self, store: store))
    }
}

/// The shortcut, as an owner the shared recorder understands.
enum ColourPickerShortcutAction: ShortcutOwner {
    case pick
    var shortcutTitle: String { "Colour Picker" }
}
