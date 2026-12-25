import SwiftUI

// What the menu panel shows a reading with. `SettingsRow` is its counterpart for a setting.
//
// All of them keep `Theme.Metrics.rowInset`, so text lines up down the page whatever is on it.

/// A straight length of the line. Thin on purpose: anything thicker looks like a slider, and this
/// can't be dragged.
struct MeterBar: View {
    let value: Double?
    var ceiling: Double = 100
    var color = Theme.Palette.live

    var body: some View {
        RimMeter(fraction: value.flatMap { ceiling > 0 ? $0 / ceiling : nil }, shape: Level(), color: color)
            .frame(height: Theme.Metrics.meterHeight)
    }

    private struct Level: Shape {
        func path(in rect: CGRect) -> Path {
            // Inset by the round caps, which are drawn past each end.
            let cap = Theme.Metrics.meterHeight / 2
            return Path { path in
                path.move(to: CGPoint(x: rect.minX + cap, y: rect.midY))
                path.addLine(to: CGPoint(x: max(rect.minX + cap, rect.maxX - cap), y: rect.midY))
            }
        }
    }
}

/// A named reading, with its meter underneath.
///
/// Underneath rather than between the two, so the number is as wide as it needs to be. It used to have
/// a fixed column, and a laptop on its charger showed "−64.8…".
struct StatRow: View {
    let title: String
    var detail: String?
    /// The detail is bad news.
    var isWarning = false
    let value: String
    var meter: Double?
    var ceiling: Double = 100
    /// Dimmed rather than hidden: a missing row says there is no such reading, and there is.
    var isMuted = false

    var body: some View {
        VStack(spacing: Theme.Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
                Text(title).font(.system(size: Theme.Typography.title))
                if let detail {
                    Text(detail)
                        .font(.system(size: Theme.Typography.body))
                        .foregroundStyle(isWarning ? Theme.Palette.alert : Theme.Palette.inkQuiet)
                }
                Spacer(minLength: Theme.Space.sm)
                Text(value)
                    .font(.system(size: Theme.Typography.metric, weight: .medium))
                    .monospacedDigit()
            }
            .lineLimit(1)
            if meter != nil { MeterBar(value: meter, ceiling: ceiling) }
        }
        .padding(.horizontal, Theme.Metrics.rowInset)
        .padding(.vertical, Theme.Space.sm)
        .opacity(isMuted ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([value, detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Two readings that only mean something as a pair: down and up, read and written.
struct SplitStat: View {
    struct Half {
        let symbolName: String
        let value: String
        let caption: String
    }

    let leading: Half
    let trailing: Half

    var body: some View {
        HStack(spacing: Theme.Space.md) {
            half(leading)
            half(trailing)
        }
        .padding(.horizontal, Theme.Metrics.rowInset)
        .padding(.vertical, Theme.Space.sm)
    }

    private func half(_ half: Half) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(half.value)
                .font(.system(size: Theme.Typography.stat, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // May shrink to fit the width, never the height. Otherwise a window sized by this page
                // shrinks the text, which shrinks the window, until AppKit stops it with an exception.
                .fixedSize(horizontal: false, vertical: true)
            Label(half.caption, systemImage: half.symbolName)
                .font(.system(size: Theme.Typography.body))
                .foregroundStyle(Theme.Palette.inkQuiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(half.caption)
        .accessibilityValue(half.value)
    }
}

/// A quiet line at the foot of a page: uptime, session totals, a note about what isn't readable.
struct FootnoteRow<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.sm)
            trailing.monospacedDigit().lineLimit(1)
        }
        .font(.system(size: Theme.Typography.body))
        .foregroundStyle(Theme.Palette.inkQuiet)
        .padding(.horizontal, Theme.Metrics.rowInset)
        .padding(.vertical, Theme.Space.sm)
        .accessibilityElement(children: .combine)
    }
}

extension FootnoteRow where Trailing == EmptyView {
    init(text: String) {
        self.init(text: text) { EmptyView() }
    }
}

/// A row's live reading. Watches the feature itself, which SwiftUI would not do through `AppState`.
struct LiveValue<Source: ObservableObject>: View {
    @ObservedObject var source: Source
    let text: (Source) -> String?

    var body: some View {
        Text(text(source) ?? "")
            .monospacedDigit()
            .foregroundStyle(Theme.Palette.inkQuiet)
            .allowsHitTesting(false)
    }
}
