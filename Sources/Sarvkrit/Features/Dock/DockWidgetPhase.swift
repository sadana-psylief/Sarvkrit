import Foundation

/// The one set of states every plate can be in. A failed GitHub widget and an empty calendar do
/// not invent their own layouts.
enum DockWidgetPhase: Equatable {
    case ready
    case loading
    case empty(String)
    case unavailable(String)
    case needsAccess(String)
    case failed(String)
    case stale(String)
    case needsToken(String)

    var caption: String? {
        switch self {
        case .ready: return nil
        case .loading: return "Loading"
        case .empty(let text), .unavailable(let text), .needsAccess(let text),
             .failed(let text), .stale(let text), .needsToken(let text):
            return text
        }
    }

    var showsLock: Bool {
        if case .needsAccess = self { return true }
        if case .needsToken = self { return true }
        return false
    }

    static func forFeature(enabled: Bool, title: String) -> DockWidgetPhase {
        enabled ? .ready : .unavailable("Turn on \(title)")
    }

    static func forConnected(hasToken: Bool, service: String) -> DockWidgetPhase {
        hasToken ? .ready : .needsToken("Connect \(service)")
    }

    static func staleCaption(fetchedAt: Date, now: Date, interval: TimeInterval = DockMetrics.staleAfter) -> String? {
        let age = now.timeIntervalSince(fetchedAt)
        guard age >= interval else { return nil }
        let minutes = max(1, Int(age / 60))
        return "Updated \(minutes)m ago"
    }
}

enum DockConverter {
    /// Nil for money, which has too many to list.
    static let units = ["temperature": ["C", "F", "K"], "length": ["m", "km", "mi", "ft", "in"]]

    static func defaults(for kind: String) -> (from: String, to: String) {
        switch kind {
        case "length": return ("km", "mi")
        case "currency": return ("USD", "EUR")
        default: return ("C", "F")
        }
    }

    static func symbol(_ unit: String, kind: String) -> String {
        kind == "temperature" && unit != "K" ? "°" + unit : unit
    }

    static func convert(kind: String, value: Double, from: String, to: String, rate: Double?) -> Double? {
        switch kind {
        case "temperature":
            let celsius: Double
            switch from {
            case "F": celsius = (value - 32) * 5 / 9
            case "K": celsius = value - 273.15
            default: celsius = value
            }
            switch to {
            case "F": return celsius * 9 / 5 + 32
            case "K": return celsius + 273.15
            default: return celsius
            }
        case "length":
            let meters: Double
            switch from {
            case "km": meters = value * 1000
            case "mi": meters = value * 1609.344
            case "ft": meters = value * 0.3048
            case "in": meters = value * 0.0254
            default: meters = value
            }
            switch to {
            case "km": return meters / 1000
            case "mi": return meters / 1609.344
            case "ft": return meters / 0.3048
            case "in": return meters / 0.0254
            default: return meters
            }
        case "currency":
            guard let rate else { return nil }
            return value * rate
        default:
            return nil
        }
    }
}

struct DockWeatherDay: Equatable {
    var label: String
    var high: Double
}

struct DockWeatherReading: Equatable {
    var celsius: Double
    var code: Int
    var days: [DockWeatherDay]
    var fetchedAt: Date
}

enum DockWeatherCode {
    static func symbol(for code: Int) -> String {
        switch code {
        case 0: return "sun.max"
        case 1, 2: return "cloud.sun"
        case 3: return "cloud"
        case 45, 48: return "cloud.fog"
        case 51, 53, 55, 61, 63, 65, 80, 81, 82: return "cloud.rain"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow"
        case 95, 96, 99: return "cloud.bolt"
        default: return "cloud"
        }
    }

    static func parse(_ data: Data, now: Date = Date()) -> DockWeatherReading? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let temp = current["temperature_2m"] as? Double
        else { return nil }
        let code = current["weather_code"] as? Int ?? 0
        var days: [DockWeatherDay] = []
        if let daily = json["daily"] as? [String: Any],
           let times = daily["time"] as? [String],
           let highs = daily["temperature_2m_max"] as? [Double] {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let weekday = DateFormatter()
            weekday.dateFormat = "EEE"
            for (time, high) in zip(times.dropFirst().prefix(3), highs.dropFirst().prefix(3)) {
                let label = formatter.date(from: time).map { weekday.string(from: $0) } ?? String(time.suffix(5))
                days.append(DockWeatherDay(label: label, high: high))
            }
        }
        return DockWeatherReading(celsius: temp, code: code, days: days, fetchedAt: now)
    }
}

struct DockMetricValue: Equatable {
    var value: String
    var caption: String
    var sparkline: [Double]
    var fetchedAt: Date
}

enum DockJSON {
    static func object(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func int(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let double = value as? Double { return Int(double) }
        if let string = value as? String { return Int(string) }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
