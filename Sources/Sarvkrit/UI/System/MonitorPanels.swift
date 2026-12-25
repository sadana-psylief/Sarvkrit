import SwiftUI

// The system monitor's pages in the menu panel.
//
// A reading the user has switched off is dimmed, with a dash, rather than left out. A missing row
// would say there is no such reading. A dash says it isn't being taken.

/// Every page watches the feature directly, never through `AppState`.
private protocol MonitorPanel: View {
    var feature: SystemMonitorFeature { get }
}

extension MonitorPanel {
    var snapshot: SystemSnapshot { feature.reading.snapshot }

    func isWatched(_ kind: MetricKind) -> Bool { feature.enabledMetrics.contains(kind) }

    func history(_ kind: MetricKind) -> MetricHistory {
        feature.reading.history[kind] ?? MetricHistory()
    }

    /// A percentage always runs to 100, so its line means the same at every glance. A rate has no
    /// natural ceiling and scales to its own peak.
    func ceiling(_ kind: MetricKind) -> Double {
        switch kind {
        case .cpu, .gpu, .memory, .battery: return 100
        case .disk, .network, .power: return max(1, history(kind).peak ?? 1)
        }
    }

    @ViewBuilder
    func chart(_ kind: MetricKind) -> some View {
        if isWatched(kind) {
            MetricSparkline(window: history(kind), ceiling: ceiling(kind), tint: Theme.Palette.live)
                .padding(.horizontal, Theme.Metrics.rowInset)
                .padding(.bottom, Theme.Space.md)
        }
    }
}

// MARK: - System

struct SystemPanelView: View, MonitorPanel {
    @ObservedObject var feature: SystemMonitorFeature

    /// Nothing publishes as it passes.
    @State private var uptime = UptimeFormatting.current()
    private let tick = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        SettingsModule {
            StatRow(title: "Processor", detail: temperature(snapshot.cpu?.celsius),
                    value: MetricFormatting.percent(snapshot.cpu?.usage), isMuted: !isWatched(.cpu))
            chart(.cpu)
            ModuleSeparator()
            StatRow(title: "Graphics", detail: temperature(snapshot.gpu?.celsius),
                    value: MetricFormatting.percent(snapshot.gpu?.usage), isMuted: !isWatched(.gpu))
            chart(.gpu)
            ModuleSeparator()
            // The pressure comes before the number. macOS fills spare memory on purpose, so a Mac at
            // 90% can be perfectly well, and the number alone alarms people about just that.
            StatRow(title: "Memory", detail: pressure.map { "\($0.title) pressure" },
                    isWarning: pressure.map { $0 != .normal } ?? false, value: memory,
                    isMuted: !isWatched(.memory))
            chart(.memory)
            ModuleSeparator()
            FootnoteRow(text: "On for \(uptime)") {
                if let battery = temperature(snapshot.battery?.celsius) { Text("Battery \(battery)") }
            }
        }
        .onReceive(tick) { _ in uptime = UptimeFormatting.current() }
    }

    private var pressure: MemoryPressure? { isWatched(.memory) ? snapshot.memory?.pressure : nil }

    private var memory: String {
        guard isWatched(.memory), let memory = snapshot.memory else { return MetricFormatting.placeholder }
        return "\(MetricFormatting.bytes(memory.used)) of \(MetricFormatting.bytes(memory.total))"
    }

    /// Whole degrees. A tenth of one is noise.
    private func temperature(_ celsius: Double?) -> String? {
        celsius.map { "\(Int($0.rounded()))°" }
    }
}

// MARK: - Network

struct NetworkPanelView: View, MonitorPanel {
    @ObservedObject var feature: SystemMonitorFeature

    var body: some View {
        SettingsModule {
            SplitStat(
                leading: .init(symbolName: "arrow.down", value: MetricFormatting.bytesPerSecond(download),
                               caption: "Download"),
                trailing: .init(symbolName: "arrow.up", value: MetricFormatting.bytesPerSecond(upload),
                                caption: "Upload"))
            chart(.network)
            ModuleSeparator()
            FootnoteRow(text: "This session") { Text(sessionTotals) }
        }
    }

    private var download: Double? {
        isWatched(.network) ? snapshot.network?.downloadPerSecond : nil
    }

    private var upload: Double? {
        isWatched(.network) ? snapshot.network?.uploadPerSecond : nil
    }

    private var sessionTotals: String {
        guard isWatched(.network), let network = snapshot.network else {
            return MetricFormatting.placeholder
        }
        return "↓ \(MetricFormatting.bytes(network.sessionDownloaded))"
            + "   ↑ \(MetricFormatting.bytes(network.sessionUploaded))"
    }
}

// MARK: - Power

struct PowerPanelView: View, MonitorPanel {
    @ObservedObject var feature: SystemMonitorFeature

    var body: some View {
        SettingsModule {
            StatRow(title: flow, value: watts.map { String(format: "%.1f W", abs($0)) } ?? MetricFormatting.placeholder,
                    isMuted: !isWatched(.power))
            chart(.power)
            ModuleSeparator()
            StatRow(title: "Battery", detail: snapshot.battery?.isCharging == true ? "Charging" : nil,
                    value: MetricFormatting.percent(batteryPercent), meter: batteryPercent,
                    isMuted: !isWatched(.battery))
            ModuleSeparator()
            FootnoteRow(text: "Adapter") { Text(adapter) }
            FootnoteRow(text: "Battery health") { Text(health) }
        }
    }

    private var watts: Double? { isWatched(.power) ? snapshot.power?.watts : nil }

    /// In words, because the reading's sign only says which way the power is going.
    private var flow: String {
        guard let watts, abs(watts) >= 0.05 else { return "Battery power" }
        return watts > 0 ? "Into the battery" : "From the battery"
    }

    private var batteryPercent: Double? {
        guard isWatched(.battery), let battery = snapshot.battery, battery.isPresent else { return nil }
        return battery.percent
    }

    private var adapter: String {
        guard isWatched(.power) else { return MetricFormatting.placeholder }
        return snapshot.power?.adapterWatts.map { "\($0) W" } ?? "Not connected"
    }

    private var health: String {
        guard isWatched(.battery), let percent = snapshot.battery?.healthPercent else {
            return MetricFormatting.placeholder
        }
        let cycles = snapshot.battery?.cycleCount.map { ", \($0) cycles" } ?? ""
        return "\(Int(percent.rounded()))%\(cycles)"
    }
}
