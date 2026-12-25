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
            DockHero(text: "\(DockBridges.shelf?.store.items.count ?? 0)")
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
        let lines = Array((DockBridges.clipboard?.store.items ?? []).prefix(3))
        VStack(alignment: .leading, spacing: 2) {
            if lines.isEmpty {
                DockCaption(text: "Nothing copied")
            }
            ForEach(lines) { item in
                Button {
                    DockBridges.clipboard?.paste(item, asPlainText: false)
                } label: {
                    Text(item.searchableText)
                        .font(.system(size: DockTheme.caption))
                        .foregroundStyle(.white)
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
                    .frame(width: DockTheme.minHit, height: DockTheme.minHit)
            }
            .buttonStyle(.plain)
            Slider(value: $level, in: 0...1) { editing in
                if !editing { apply() }
            }
            .onChange(of: level) { _, _ in apply() }
        }
        .foregroundStyle(.white)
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
        let held = DockBridges.privacyHoldsMute
        Button {
            guard !held else { return }
            let muted = DockBridges.mic?.isMuted ?? false
            DockBridges.mic?.setMuted(!muted)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: (DockBridges.mic?.isMuted ?? false) ? "mic.slash" : "mic")
                    .foregroundStyle(.white)
                DockCaption(text: held ? "Privacy Guard is holding the mute" : "Microphone")
            }
        }
        .buttonStyle(.plain)
    }
}

struct DockBrightnessBody: View {
    var body: some View {
        let displays = DockBridges.displays?.displays ?? []
        if displays.isEmpty {
            DockCaption(text: "No display")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(displays) { display in
                    Slider(value: Binding(
                        get: { Double(DockBridges.displays?.levels[display.id] ?? 0.5) },
                        set: { DockBridges.displays?.setBrightness(Float($0), for: display) }
                    ), in: 0...1)
                    .accessibilityLabel(display.name)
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
                    .frame(width: DockTheme.minHit, height: DockTheme.minHit)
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

enum DockCurrencyCache {
    struct Table: Codable {
        var fetchedAt: Date
        var rates: [String: Double]
    }

    static func rate(from: String, to: String, cacheURL: URL) -> Double? {
        guard let data = try? Data(contentsOf: cacheURL),
              let table = try? JSONDecoder().decode(Table.self, from: data),
              Date().timeIntervalSince(table.fetchedAt) < 86_400
        else {
            refresh(from: from, to: to, cacheURL: cacheURL)
            return nil
        }
        let key = "\(from)->\(to)"
        return table.rates[key]
    }

    private static func refresh(from: String, to: String, cacheURL: URL) {
        guard let url = URL(string: "https://api.frankfurter.app/latest?from=\(from)&to=\(to)") else { return }
        Task {
            guard let data = try? await DockNetwork.get(url),
                  let rate = DockProviders.currencyRate(data, to: to)
            else { return }
            let table = Table(fetchedAt: Date(), rates: ["\(from)->\(to)": rate])
            try? JSONEncoder().encode(table).write(to: cacheURL)
        }
    }
}
