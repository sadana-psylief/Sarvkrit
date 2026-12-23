import AppKit
import SwiftUI

/// The small floating window the AI actions type into.
///
/// Non-activating, like Spotlight: it takes the keyboard without bringing Sarvkrit forward, so
/// the app you were in stays the frontmost one and a paste goes straight back to it. Escape and
/// clicking elsewhere close it.
final class AIPanel: FloatingPanel {
    var onCancel: (() -> Void)?

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   style: Style(level: .floating, acceptsKey: true, joinsAllSpaces: true))
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }

    private var presentedAt = Date.distantPast

    override func resignKey() {
        super.resignKey()
        // Losing the keyboard right after opening is an app switch still finishing (the shortcut
        // pressed just after changing apps), not the user leaving: take it back.
        if Date().timeIntervalSince(presentedAt) < 0.8 {
            DispatchQueue.main.async { [weak self] in self?.makeKeyAndOrderFront(nil) }
            return
        }
        // Clicking another app closes it, like Spotlight — a forgotten panel would otherwise
        // float over everything until Escape.
        onCancel?()
    }

    /// Shows `view` near the top of the screen the pointer is on, and gives it the keyboard.
    func present<Content: View>(_ view: Content) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        contentView = hosting
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2,
                                   y: visible.maxY - frame.height - visible.height * 0.18))
        }
        presentedAt = Date()
        makeKeyAndOrderFront(nil)
    }
}

/// The card every AI window sits in.
struct AIPanelCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.separator))
    }
}

/// The answer, with markdown (bold, code, links) shown, and a way to copy it.
struct AIAnswerView: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(Self.attributed(text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// A rebindable shortcut kept in UserDefaults, with a default to go back to.
struct AIShortcutSetting {
    let key: String
    let defaultShortcut: WindowShortcut

    var current: WindowShortcut {
        get {
            UserDefaults.standard.data(forKey: key)
                .flatMap { try? JSONDecoder().decode(WindowShortcut.self, from: $0) } ?? defaultShortcut
        }
        nonmutating set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }
}

/// An AI window's shortcut, as an owner the shared recorder understands.
enum AIWindowShortcut: ShortcutOwner {
    case customPrompt, quickQuestion
    var shortcutTitle: String { self == .customPrompt ? "Custom Prompt" : "Quick Question" }
}

/// The settings pane both AI windows share: the switch and the shortcut.
struct AIWindowDetailView: View {
    let feature: Feature
    let owner: AIWindowShortcut
    let setting: AIShortcutSetting
    let onShortcutChange: () -> Void
    @EnvironmentObject private var app: AppState
    @State private var shortcut: WindowShortcut

    init(feature: Feature, owner: AIWindowShortcut, setting: AIShortcutSetting,
         onShortcutChange: @escaping () -> Void) {
        self.feature = feature
        self.owner = owner
        self.setting = setting
        self.onShortcutChange = onShortcutChange
        _shortcut = State(initialValue: setting.current)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Enable \(feature.title)", isOn: app.binding(for: feature))
                LabeledContent("Shortcut") {
                    ShortcutRecorderView(
                        action: owner, current: shortcut, existing: [:],
                        // Delete puts the default back, so there is always a way to open it.
                        onRecord: { recorded in
                            shortcut = recorded ?? setting.defaultShortcut
                            setting.current = shortcut
                            onShortcutChange()
                        },
                        onRecordingChanged: { _ in })
                }
            } footer: {
                Text(feature.details).font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(feature.title)
    }
}
