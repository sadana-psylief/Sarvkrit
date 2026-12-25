import SwiftUI

/// Rows that belong together in the menu panel. No box: the space around them does the grouping, and
/// the panel is already one.
struct SettingsModule<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
    }
}

/// Hairline between rows, as wide as their text.
struct ModuleSeparator: View {
    var body: some View {
        Theme.Palette.hairline
            .frame(height: 1)
            .padding(.horizontal, Theme.Metrics.rowInset)
            .accessibilityHidden(true)
    }
}

/// The small label above a group of rows.
struct SectionHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: Theme.Typography.body, weight: .semibold))
            .foregroundStyle(Theme.Palette.inkQuiet)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The symbol at the start of a row. Marigold means the thing is on.
struct RowIcon: View {
    let symbolName: String
    var isOn = false

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: Theme.Typography.metric))
            .foregroundStyle(isOn ? Theme.Palette.live : Theme.Palette.inkQuiet)
            .frame(width: Theme.Metrics.iconColumn)
            .standardMotion(value: isOn)
            .accessibilityHidden(true)
    }
}
