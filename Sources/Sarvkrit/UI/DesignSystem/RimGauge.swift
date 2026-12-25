import SwiftUI

/// A reading held in the same line that runs around the notch.
struct RimGauge: View {
    /// From 0 to 1. Nil draws only the track, for a reading that isn't being taken.
    let fraction: Double?
    let value: String?
    let label: String

    private static let size = CGSize(width: 76, height: 40)

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            Text(value ?? MetricFormatting.placeholder)
                .font(.system(size: Theme.Typography.stat, weight: .medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(value == nil ? Theme.Palette.inkQuiet : Theme.Palette.ink)
                .frame(width: Self.size.width - Theme.Space.lg, height: Self.size.height)
                .background {
                    RimMeter(fraction: fraction, shape: RimShape(radius: Theme.Space.md))
                        .frame(width: Self.size.width, height: Self.size.height)
                }
            Text(label)
                .font(.system(size: Theme.Typography.caption))
                .foregroundStyle(Theme.Palette.inkQuiet)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "No reading")
    }
}

/// The line, part full. Any shape that can be drawn as one stroke will do.
struct RimMeter<Line: Shape>: View {
    let fraction: Double?
    let shape: Line
    var color = Theme.Palette.live

    var body: some View {
        // A tick past the end is possible as a processor core wakes up.
        let fraction = min(1, max(0, fraction ?? 0))
        ZStack {
            shape.stroke(Theme.Palette.hairline, style: Self.style)
            shape.trim(from: 0, to: fraction)
                .stroke(color, style: Self.style)
                // A round cap at zero length still draws a dot.
                .opacity(fraction > 0 ? 1 : 0)
        }
        .standardMotion(value: fraction)
        // The number beside it says the same, precisely.
        .accessibilityHidden(true)
    }

    private static var style: SwiftUI.StrokeStyle { SwiftUI.StrokeStyle(lineWidth: Theme.Metrics.meterHeight, lineCap: .round) }
}

/// Processor, memory and heat: the three worth seeing before anything is opened.
struct MonitorGauges: View {
    @ObservedObject var monitor: SystemMonitorFeature

    var body: some View {
        let snapshot = monitor.reading.snapshot
        let memory = snapshot.memory
        HStack(spacing: Theme.Space.sm) {
            RimGauge(fraction: snapshot.cpu?.usage.map { $0 / 100 },
                     value: snapshot.cpu?.usage.map { "\(Int(min(100, $0).rounded()))" }, label: "CPU %")
            RimGauge(fraction: memory?.usagePercent.map { $0 / 100 },
                     value: memory.map { String(format: "%.0f", Double($0.used) / 1_073_741_824) },
                     label: "Memory GB")
            RimGauge(fraction: snapshot.cpu?.celsius.map { $0 / 100 },
                     value: snapshot.cpu?.celsius.map { "\(Int($0.rounded()))°" }, label: "Heat")
        }
    }
}
