import AppKit
import SwiftUI

struct DockVisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

struct DockBarBackground: View {
    var profile: DockProfile
    var thickness: CGFloat
    var wallpaperURL: URL?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: DockLayout.cornerRadius(style: profile.corner, thickness: thickness),
            style: .continuous
        )
        shape
            .fill(Color.clear)
            .background {
                ZStack {
                    if reduceTransparency {
                        DockTheme.opaqueBar
                    } else {
                        DockVisualEffect()
                        wallpaper
                        if let hue = profile.tintHue {
                            Color(hue: hue, saturation: 0.55, brightness: 0.45).opacity(0.12)
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(stroke, lineWidth: 1))
            .shadow(color: DockTheme.shadow, radius: 28, y: 10)
    }

    @ViewBuilder
    private var wallpaper: some View {
        switch profile.wallpaper {
        case .none:
            EmptyView()
        case .gradient(let gradient):
            LinearGradient(colors: DockGradients.colors(gradient), startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.55)
        case .image:
            if let wallpaperURL, let image = NSImage(contentsOf: wallpaperURL) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 20)
                    .opacity(0.45)
            }
        }
    }

    private var stroke: Color {
        if contrast == .increased { return DockTheme.strokeContrast }
        if reduceTransparency { return DockTheme.strokeOpaque }
        return DockTheme.stroke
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

struct DockPlate<Content: View>: View {
    var width: CGFloat
    var label: String
    var phase: DockWidgetPhase = .ready
    var compact: Bool = false
    @ViewBuilder var content: () -> Content

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    var body: some View {
        content()
            .padding(.horizontal, DockTheme.platePaddingH)
            .padding(.vertical, DockTheme.platePaddingV)
            .frame(width: width, height: nil, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(
                (contrast == .increased ? DockTheme.plateContrast : (hovering ? DockTheme.plateHover : DockTheme.plate)),
                in: RoundedRectangle(cornerRadius: compact ? DockTheme.plateCornerCompact : DockTheme.plateCorner, style: .continuous)
            )
            .onHover { hovering = $0 }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }
}

struct DockCaption: View {
    var text: String
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Text(text)
            .font(.system(size: DockTheme.caption))
            .foregroundStyle(contrast == .increased ? DockTheme.captionContrast : DockTheme.captionColor)
            .lineLimit(1)
    }
}

struct DockHero: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: DockTheme.hero, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
    }
}

struct DockEyebrow: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: DockTheme.eyebrow, weight: .medium))
            .tracking(0.6)
            .foregroundStyle(DockTheme.eyebrowColor)
            .lineLimit(1)
    }
}

struct DockStatusText: View {
    var phase: DockWidgetPhase
    var body: some View {
        HStack(spacing: 6) {
            if phase.showsLock {
                Image(systemName: "lock")
                    .font(.system(size: 12, weight: .medium))
            }
            Text(phase.caption ?? "—")
                .font(.system(size: DockTheme.caption))
                .foregroundStyle(DockTheme.captionColor)
                .lineLimit(2)
        }
        .foregroundStyle(.white)
    }
}

struct DockRing: View {
    var fraction: Double
    var label: String
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: DockTheme.ringStroke)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Color.white.opacity(0.85), style: SwiftUI.StrokeStyle(lineWidth: DockTheme.ringStroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(label)
                .font(.system(size: DockTheme.caption, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .frame(width: DockTheme.ring, height: DockTheme.ring)
    }
}
