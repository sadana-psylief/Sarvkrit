import Foundation

/// Exchange rates for the converter, asked for once a day per pair and only while one shows money.
@MainActor
final class DockCurrencyRates: ObservableObject {
    static let shared = DockCurrencyRates()

    private struct Rate {
        var value: Double?
        var askedAt: Date
    }

    @Published private var rates: [String: Rate] = [:]
    private let fetch: (URL) async throws -> Data
    private static let day: TimeInterval = 24 * 60 * 60

    init(fetch: @escaping (URL) async throws -> Data = { try await DockNetwork.get($0) }) {
        self.fetch = fetch
    }

    func rate(from: String, to: String) -> Double? { rates[from + to]?.value }

    func refresh(from: String, to: String, now: Date = Date()) async {
        guard let url = Self.url(from: from, to: to) else { return }
        let last = rates[from + to]
        // A failure is tried again sooner, but never on every redraw.
        let wait = last?.value == nil ? DockMetrics.refreshInterval : Self.day
        if let last, now.timeIntervalSince(last.askedAt) < wait { return }
        rates[from + to] = Rate(value: last?.value, askedAt: now)
        guard let data = try? await fetch(url), let value = DockProviders.currencyRate(data, to: to) else { return }
        rates[from + to] = Rate(value: value, askedAt: now)
    }

    static func url(from: String, to: String) -> URL? {
        let isCode = { (text: String) in text.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil }
        guard isCode(from), isCode(to), from != to else { return nil }
        return URL(string: "https://api.frankfurter.app/latest?from=\(from)&to=\(to)")
    }
}
