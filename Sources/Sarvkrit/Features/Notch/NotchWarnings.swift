import Foundation

/// Trouble with the Mac itself, worth saying once.
enum NotchWarning: Hashable {
    case hot
    case veryHot
    case memoryFull

    var text: String {
        switch self {
        case .hot: return "Your Mac is running hot"
        case .veryHot: return "Your Mac is very hot and is slowing down"
        case .memoryFull: return "Memory is nearly full"
        }
    }

    var symbolName: String {
        switch self {
        case .hot, .veryHot: return "thermometer.high"
        case .memoryFull: return "memorychip"
        }
    }

    static func heat(_ state: ProcessInfo.ThermalState) -> NotchWarning? {
        switch state {
        case .serious: return .hot
        case .critical: return .veryHot
        case .nominal, .fair: return nil
        @unknown default: return nil
        }
    }

    /// Only critical. macOS reports its middle level for hours at a time on a Mac that feels fine,
    /// and a warning that is usually wrong teaches people to ignore the one that isn't.
    static func memory(_ pressure: MemoryPressure) -> NotchWarning? {
        pressure == .critical ? .memoryFull : nil
    }
}

/// Decides whether a warning is news.
///
/// A Mac sitting at the edge of a limit crosses it over and over. Each source speaks when it gets
/// worse, then not again until it has recovered and some time has passed.
struct NotchWarningGate {
    enum Source: Hashable { case heat, memory }

    static let quietTime: TimeInterval = 15 * 60

    private var current: [Source: NotchWarning] = [:]
    private var lastSaid: [NotchWarning: Date] = [:]

    mutating func shouldSay(_ warning: NotchWarning?, from source: Source, at now: Date) -> Bool {
        let previous = current[source]
        current[source] = warning
        guard let warning, warning != previous else { return false }
        // Cooling from very hot to hot is good news, not a second warning.
        if previous == .veryHot { return false }
        if let last = lastSaid[warning], now.timeIntervalSince(last) < Self.quietTime { return false }
        lastSaid[warning] = now
        return true
    }
}

/// Listens for heat and memory trouble. macOS reports both itself, so nothing here polls.
@MainActor
final class NotchWarningMonitor {
    var onWarning: ((NotchWarning) -> Void)?

    private var gate = NotchWarningGate()
    private var thermalObserver: NSObjectProtocol?
    private var memorySource: DispatchSourceMemoryPressure?

    func start() {
        guard thermalObserver == nil else { return }
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.report(.heat(ProcessInfo.processInfo.thermalState), from: .heat)
            }
        }

        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical],
                                                             queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let event = source?.data else { return }
            let pressure: MemoryPressure = event.contains(.critical) ? .critical
                : event.contains(.warning) ? .warning : .normal
            MainActor.assumeIsolated { self?.report(.memory(pressure), from: .memory) }
        }
        source.resume()
        memorySource = source
    }

    func stop() {
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        memorySource?.cancel()
        memorySource = nil
    }

    private func report(_ warning: NotchWarning?, from source: NotchWarningGate.Source) {
        guard gate.shouldSay(warning, from: source, at: Date()), let warning else { return }
        onWarning?(warning)
    }
}
