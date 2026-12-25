import SwiftUI

/// The one row spec. Icon column, title + caption, trailing control column — fixed widths, fixed
/// height, used by every toggle in the dropdown.
///
/// The caption line is *always* laid out, even when empty. That's deliberate: a feature that
/// becomes blocked swaps its summary for "Needs Accessibility access", and without a reserved line
/// the row would change height mid-flight and shove everything below it. Reserving the space is
/// most of what removed the perceived jank.
struct SettingsRow<Trailing: View>: View {
    let symbolName: String
    let title: String
    var caption: String
    var captionColor: Color = Theme.Palette.inkQuiet
    var isHighlighted: Bool = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Space.md) {
            RowIcon(symbolName: symbolName, isOn: isHighlighted)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: Theme.Typography.title, weight: .medium))
                    .foregroundStyle(.primary)
                Text(caption)
                    .font(.system(size: Theme.Typography.caption))
                    .foregroundStyle(captionColor)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Space.sm)

            trailing
                .frame(width: Theme.Metrics.switchColumn, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Metrics.rowInset)
        .frame(height: Theme.Metrics.toggleRowHeight)
        .contentShape(Rectangle())
    }
}

/// A row that behaves like a menu item: full-width hover highlight, optional shortcut hint.
/// Replaces the blue `.buttonStyle(.link)` text that made the bottom of the panel look like a
/// web page rather than a menu.
struct MenuActionRow: View {
    let title: String
    var shortcut: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.sm) {
                Text(title)
                    .font(.system(size: Theme.Typography.title))
                    .foregroundStyle(.primary)
                Spacer(minLength: Theme.Space.sm)
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: Theme.Typography.body))
                        .foregroundStyle(Theme.Palette.inkQuiet)
                }
            }
            .padding(.horizontal, Theme.Metrics.rowInset)
            .frame(height: Theme.Metrics.menuRowHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(isHovering ? Theme.Palette.hairline : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .standardMotion(value: isHovering)
        .clickableCursor()
    }
}

/// A feature's own switch, for a row that also leads somewhere.
struct FeatureSwitch: View {
    let feature: any Feature
    @EnvironmentObject private var app: AppState

    var body: some View {
        Toggle(feature.title, isOn: app.binding(for: feature))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
    }
}
