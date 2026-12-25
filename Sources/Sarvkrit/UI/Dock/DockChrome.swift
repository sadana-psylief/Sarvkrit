import AppKit
import SwiftUI

/// The bar's surface: the warm dark that everything floating over the desktop shares.
///
/// A picture or a tint goes under it, so the words on top read the same whatever is chosen.
struct DockBarBackground: View {
    var profile: DockProfile
    var wallpaperURL: URL?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let radius = DockLayout.cornerRadius(style: profile.corner, thickness: profile.size.content)
        let shape = RoundedRectangle(cornerRadius: radius,
                                     // At half the height a continuous corner is drawn with a stray line at each end.
                                     style: profile.corner == .pill ? .circular : .continuous)
        ZStack {
            if reduceTransparency {
                Theme.Palette.paper
            } else {
                VisualEffectBackground()
                wallpaper
                if let hue = profile.tintHue { Color(hue: hue, saturation: 0.55, brightness: 0.45).opacity(0.4) }
                CaptureChrome.Colours.surface.opacity(isPlain ? 1 : 0.7)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Palette.hairline, lineWidth: 1))
    }

    private var isPlain: Bool { profile.wallpaper == .none && profile.tintHue == nil }

    @ViewBuilder
    private var wallpaper: some View {
        switch profile.wallpaper {
        case .none:
            EmptyView()
        case .gradient(let gradient):
            LinearGradient(colors: DockGradients.colors(gradient), startPoint: .topLeading, endPoint: .bottomTrailing)
        case .image:
            if let wallpaperURL, let image = NSImage(contentsOf: wallpaperURL) {
                Image(nsImage: image).resizable().scaledToFill().blur(radius: 20)
            }
        }
    }
}

enum DockGradients {
    static func colors(_ gradient: DockGradient) -> [Color] {
        switch gradient {
        case .dusk:
            return [Color(red: 0.16, green: 0.10, blue: 0.28), Color(red: 0.48, green: 0.26, blue: 0.20)]
        case .ink:
            return [Color(red: 0.04, green: 0.05, blue: 0.08), Color(red: 0.12, green: 0.20, blue: 0.32)]
        case .forest:
            return [Color(red: 0.04, green: 0.12, blue: 0.09), Color(red: 0.18, green: 0.30, blue: 0.18)]
        case .sand:
            return [Color(red: 0.26, green: 0.20, blue: 0.14), Color(red: 0.45, green: 0.36, blue: 0.24)]
        }
    }
}

/// Redraws when a feature changes. The Dock shows other features' readings, and watches only itself.
struct DockWatching<Source: ObservableObject, Content: View>: View {
    @ObservedObject var source: Source
    @ViewBuilder var content: (Source) -> Content

    var body: some View { content(source) }
}

/// Room for one widget. Nothing is drawn round it until the pointer is there: a box for each would be
/// boxes in a box.
struct DockPlate<Content: View>: View {
    var width: CGFloat
    var label: String
    @ViewBuilder var content: () -> Content

    @State private var isHovering = false

    var body: some View {
        content()
            .buttonStyle(.plain)
            .font(.system(size: Theme.Typography.title))
            .foregroundStyle(Theme.Palette.ink)
            .padding(.horizontal, DockMetrics.platePadding)
            .frame(width: width, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(isHovering ? Theme.Palette.hairline : .clear,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
            .onHover { isHovering = $0 }
            .standardMotion(value: isHovering)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}

extension View {
    /// What opens from the bar: the same paper as everything else that is read.
    func dockFlyout(width: CGFloat) -> some View {
        buttonStyle(.plain)
            .font(.system(size: Theme.Typography.title))
            .foregroundStyle(Theme.Palette.ink)
            .tint(Theme.Palette.live)
            .padding(Theme.Space.lg)
            .frame(width: width, alignment: .leading)
            // Larger than the content, to colour the popover's arrow as well.
            .background(Theme.Palette.paper.padding(-Theme.Space.xl))
    }
}

struct DockCaption: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: Theme.Typography.caption))
            .foregroundStyle(Theme.Palette.inkQuiet)
            .lineLimit(1)
    }
}

struct DockHero: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.system(size: Theme.Typography.stat, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

struct DockStatusText: View {
    var phase: DockWidgetPhase

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            if phase.showsLock { Image(systemName: "lock").font(.system(size: Theme.Typography.body)) }
            Text(phase.caption ?? MetricFormatting.placeholder)
                .font(.system(size: Theme.Typography.caption))
                .lineLimit(2)
        }
        .foregroundStyle(Theme.Palette.inkQuiet)
    }
}

/// The panel's gauge, small enough for the bar.
struct DockGauge: View {
    var fraction: Double?
    var label: String

    var body: some View {
        Text(label)
            .font(.system(size: Theme.Typography.title, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: DockMetrics.gauge.width - Theme.Space.sm, height: DockMetrics.gauge.height)
            .background {
                RimMeter(fraction: fraction, shape: RimShape(radius: Theme.Space.sm))
                    .frame(width: DockMetrics.gauge.width, height: DockMetrics.gauge.height)
            }
            .frame(width: DockMetrics.gauge.width)
    }
}
