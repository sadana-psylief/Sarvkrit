import SwiftUI

struct ColourPickerDetailView: View {
    let feature: ColourPickerFeature
    @ObservedObject var store: ColourPickerStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section {
                Toggle("Enable Colour Picker", isOn: app.binding(for: feature))
                LabeledContent("Shortcut") {
                    ShortcutRecorderView(
                        action: ColourPickerShortcutAction.pick, current: store.shortcut, existing: [:],
                        // Delete puts the default back, so there is always a way to trigger it.
                        onRecord: { shortcut in
                            store.shortcut = shortcut ?? ColourPickerStore.defaultShortcut
                            feature.applyHotkey()
                        },
                        onRecordingChanged: { _ in })
                }
                Picker("Copy as", selection: $store.format) {
                    ForEach(ColourFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                Button("Pick a Colour") { feature.pick() }
                    .disabled(!app.isEnabled(feature))
            } footer: {
                Text(feature.details).font(.caption).foregroundStyle(.secondary)
            }

            if !store.recent.isEmpty {
                Section {
                    ForEach(store.recent, id: \.self) { hex in
                        row(RGBAColour(hex: hex))
                    }
                } header: {
                    HStack {
                        Text("Recent")
                        Spacer()
                        Button("Clear") { store.clearRecent() }
                            .controlSize(.small)
                    }
                } footer: {
                    Text("The last \(ColourPickerStore.recentLimit) colours, kept on this Mac.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(feature.title)
    }

    private func row(_ colour: RGBAColour) -> some View {
        HStack(spacing: Theme.Space.md) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color(.sRGB, red: colour.r, green: colour.g, blue: colour.b))
                .frame(width: 22, height: 22)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                .accessibilityHidden(true)
            Text(store.format.string(for: colour))
                .font(.system(size: Theme.Typography.body).monospaced())
                .textSelection(.enabled)
            Spacer()
            Menu("Copy") {
                ForEach(ColourFormat.allCases) { format in
                    Button("\(format.title): \(format.string(for: colour))") {
                        feature.copyColour(colour, as: format)
                    }
                }
            } primaryAction: {
                feature.copyColour(colour)
            }
            .fixedSize()
        }
    }
}
