import SwiftUI

/// Every feature as a switch, by category, and Launch at Login at the end.
///
/// The one place in the panel a blocked feature can say what it is missing: it has no page of its own
/// while it can't run.
struct FeaturesPanelView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        // Lazy, because every switch is a control of its own and building thirty held the page up.
        LazyVStack(alignment: .leading, spacing: Theme.Space.lg) {
            ForEach(app.populatedCategories) { category in
                group(category.title) {
                    ForEach(app.features(in: category), id: \.id) { feature in
                        FeatureRow(
                            feature: feature,
                            isOn: app.binding(for: feature),
                            isBlocked: app.isBlocked(feature),
                            blockedReason: app.blockingRequirement(for: feature).map { "Needs \($0.title)" })
                    }
                }
            }
            // Hiding the menu bar icon is not offered here: it would take away the panel it is in.
            group("Sarvkrit") {
                SettingsRow(symbolName: "power", title: "Launch at Login",
                            caption: "Start Sarvkrit when you log in", isHighlighted: app.launchAtLogin) {
                    Toggle("Launch at Login", isOn: $app.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    private func group(_ title: String, @ViewBuilder rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            SectionHeader(title).padding(.horizontal, Theme.Metrics.rowInset)
            SettingsModule(content: rows)
        }
    }
}
