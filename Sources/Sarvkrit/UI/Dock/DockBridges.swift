import AppKit
import CoreAudio
import SwiftUI

enum DockBridges {
    static var monitor: SystemMonitorFeature? {
        AppState.shared.features.compactMap { $0 as? SystemMonitorFeature }.first
    }
    static var clipboard: ClipboardFeature? {
        AppState.shared.features.compactMap { $0 as? ClipboardFeature }.first
    }
    static var screenshot: ScreenshotFeature? {
        AppState.shared.features.compactMap { $0 as? ScreenshotFeature }.first
    }
    static var shelf: ShelfFeature? {
        AppState.shared.features.compactMap { $0 as? ShelfFeature }.first
    }
    static var output: OutputSwitcherFeature? {
        AppState.shared.features.compactMap { $0 as? OutputSwitcherFeature }.first
    }
    static var mic: MuteMicrophoneFeature? {
        AppState.shared.features.compactMap { $0 as? MuteMicrophoneFeature }.first
    }
    static var privacy: PrivacyGuardFeature? {
        AppState.shared.features.compactMap { $0 as? PrivacyGuardFeature }.first
    }
    static var displays: DisplaysFeature? {
        AppState.shared.features.compactMap { $0 as? DisplaysFeature }.first
    }
    static var keepAwake: KeepAwakeFeature? {
        AppState.shared.features.compactMap { $0 as? KeepAwakeFeature }.first
    }

    static var water: WaterReminderFeature? {
        AppState.shared.features.compactMap { $0 as? WaterReminderFeature }.first
    }

    static var outputName: String {
        guard let id = AudioSystem.defaultDevice(.output) else { return "Output" }
        return AudioSystem.devices().first { $0.id == id }?.name ?? "Output"
    }

    static var privacyHoldsMute: Bool {
        guard let privacy, AppState.shared.isEnabled(privacy), privacy.keepMuted else { return false }
        return true
    }
}

struct DockShelfBody: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let store = DockBridges.shelf?.store {
                DockWatching(source: store) { DockHero(text: "\($0.items.count)") }
            }
            DockCaption(text: "Shelf")
        }
        .onDrop(of: [.fileURL, .plainText, .image], isTargeted: nil) { providers in
            guard let shelf = DockBridges.shelf else { return false }
            let pasteboard = NSPasteboard(name: .drag)
            let items = ShelfDropReader.items(from: pasteboard, store: shelf.store)
            if items.isEmpty { return !providers.isEmpty }
            shelf.store.add(items)
            return true
        }
    }
}

struct DockClipboardBody: View {
    var body: some View {
        if let store = DockBridges.clipboard?.store {
            DockWatching(source: store) { lines(Array($0.items.prefix(2))) }
        }
    }

    private func lines(_ lines: [ClipboardItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if lines.isEmpty {
                DockCaption(text: "Nothing copied")
            }
            ForEach(lines) { item in
                Button {
                    DockBridges.clipboard?.paste(item, asPlainText: false)
                } label: {
                    Text(item.searchableText)
                        .font(.system(size: Theme.Typography.caption))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct DockVolumeBody: View {
    @State private var level: Double = 0.5

    var body: some View {
        HStack(spacing: 8) {
            Button {
                setMuted(!isMuted)
            } label: {
                Image(systemName: isMuted ? "speaker.slash" : "speaker.wave.2")
                    .frame(width: DockMetrics.minHit, height: DockMetrics.minHit)
            }
            .buttonStyle(.plain)
            // Only a drag sets the volume. Watching `level` would also set it when reading it.
            Slider(value: Binding(get: { level }, set: { level = $0; apply() }), in: 0...1)
                .controlSize(.small)
                .accessibilityLabel("Volume")
        }
        .onAppear { read() }
    }

    private var isMuted: Bool { level < 0.01 }

    private func read() {
        guard let id = AudioSystem.defaultDevice(.output) else { return }
        level = Double(AudioSystem.volume(id, scope: kAudioDevicePropertyScopeOutput) ?? 0.5)
    }

    private func apply() {
        guard let id = AudioSystem.defaultDevice(.output) else { return }
        AudioSystem.setVolume(Float(level), on: id, scope: kAudioDevicePropertyScopeOutput)
    }

    private func setMuted(_ muted: Bool) {
        level = muted ? 0 : 0.5
        apply()
    }
}

struct DockMicBody: View {
    var body: some View {
        if let mic = DockBridges.mic { DockWatching(source: mic) { button($0) } }
    }

    private func button(_ mic: MuteMicrophoneFeature) -> some View {
        let held = DockBridges.privacyHoldsMute
        return Button {
            guard !held else { return }
            mic.setMuted(!mic.isMuted)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: mic.isMuted ? "mic.slash" : "mic")
                DockCaption(text: held ? "Held by Privacy Guard" : mic.isMuted ? "Muted" : "Microphone")
            }
        }
        .buttonStyle(.plain)
    }
}

struct DockBrightnessBody: View {
    var body: some View {
        if let displays = DockBridges.displays { DockWatching(source: displays) { sliders($0) } }
    }

    @ViewBuilder
    private func sliders(_ feature: DisplaysFeature) -> some View {
        if feature.displays.isEmpty {
            DockCaption(text: "No display")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(feature.displays.prefix(2)) { display in
                    HStack(spacing: Theme.Space.sm) {
                        Image(systemName: "sun.max").font(.system(size: Theme.Typography.body))
                        Slider(value: Binding(
                            get: { Double(feature.levels[display.id] ?? 0.5) },
                            set: { feature.setBrightness(Float($0), for: display) }
                        ), in: 0...1)
                        .controlSize(.mini)
                        .accessibilityLabel(display.name)
                    }
                }
            }
        }
    }
}

struct DockEmojiFlyout: View {
    @ObservedObject var feature: DockFeature

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !feature.recentEmoji.isEmpty {
                DockCaption(text: "Recent")
                grid(feature.recentEmoji)
            }
            ForEach(DockEmoji.categories, id: \.name) { category in
                DockCaption(text: category.name)
                grid(category.symbols)
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func grid(_ symbols: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 4), count: 8), spacing: 4) {
            ForEach(symbols, id: \.self) { symbol in
                Button(symbol) { feature.rememberEmoji(symbol) }
                    .buttonStyle(.plain)
                    .frame(width: DockMetrics.minHit, height: DockMetrics.minHit)
            }
        }
    }
}

enum DockEmoji {
    static let categories: [(name: String, symbols: [String])] = [
        ("Smileys", ["😀", "😁", "😂", "🤣", "😊", "😍", "😘", "😎", "🤔", "😴", "😭", "😡", "👍", "👎", "👏", "🙏"]),
        ("Marks", ["❤️", "✨", "🔥", "✅", "❌", "⭐", "🎉", "💡", "📌", "📎", "📝", "📅"]),
    ]
}
