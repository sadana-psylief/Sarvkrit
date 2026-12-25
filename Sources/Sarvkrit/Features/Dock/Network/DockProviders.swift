import Foundation

/// What a connected plate draws. Parsers are pure; the HTTP lives in `DockNetwork` and never runs
/// from a test.
struct DockProviderResult: Equatable {
    var value: String
    var caption: String
    var sparkline: [Double] = []
}

enum DockProviders {
    static func githubCount(_ data: Data, caption: String) -> DockProviderResult? {
        if let array = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            return DockProviderResult(value: "\(array.count)", caption: caption)
        }
        guard let json = DockJSON.object(data), let total = DockJSON.int(json["total_count"]) else { return nil }
        return DockProviderResult(value: "\(total)", caption: caption)
    }

    static func githubStars(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data), let stars = DockJSON.int(json["stargazers_count"]) else { return nil }
        let name = json["full_name"] as? String ?? "Stars"
        return DockProviderResult(value: "\(stars)", caption: name)
    }

    static func linearIssues(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data),
              let dataObject = json["data"] as? [String: Any],
              let viewer = dataObject["viewer"] as? [String: Any],
              let issues = viewer["assignedIssues"] as? [String: Any],
              let nodes = issues["nodes"] as? [Any]
        else { return nil }
        return DockProviderResult(value: "\(nodes.count)", caption: "Assigned")
    }

    static func linearCycle(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data),
              let dataObject = json["data"] as? [String: Any],
              let cycles = dataObject["cycles"] as? [String: Any],
              let nodes = cycles["nodes"] as? [[String: Any]],
              let progress = DockJSON.double(nodes.first?["progress"])
        else { return nil }
        return DockProviderResult(value: "\(Int((progress * 100).rounded()))%", caption: "This cycle")
    }

    static func shopify(_ data: Data) -> (orders: DockProviderResult, revenue: DockProviderResult)? {
        guard let json = DockJSON.object(data), let orders = json["orders"] as? [[String: Any]] else { return nil }
        let revenue = orders.reduce(0.0) { partial, order in
            partial + (DockJSON.double(order["total_price"]) ?? 0)
        }
        let formatted = revenue.formatted(.number.precision(.fractionLength(0)))
        return (
            DockProviderResult(value: "\(orders.count)", caption: "Today"),
            DockProviderResult(value: formatted, caption: "Today")
        )
    }

    static func resend(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data) else { return nil }
        let list = json["data"] as? [Any] ?? []
        let more = json["has_more"] as? Bool ?? false
        return DockProviderResult(value: "\(list.count)", caption: more ? "Recent" : "Sent")
    }

    static func dubClicks(_ data: Data) -> DockProviderResult? {
        if let json = DockJSON.object(data), let clicks = DockJSON.int(json["clicks"]) {
            return DockProviderResult(value: "\(clicks)", caption: "Today")
        }
        if let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            let sum = rows.reduce(0) { $0 + (DockJSON.int($1["clicks"]) ?? 0) }
            return DockProviderResult(value: "\(sum)", caption: "Today")
        }
        return nil
    }

    static func polarRevenue(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data) else { return nil }
        let nested = json["metrics"] as? [String: Any]
        let cents = DockJSON.int(json["revenue"]) ?? DockJSON.int(nested?["revenue"])
        guard let cents else { return nil }
        let amount = Double(cents) / 100
        return DockProviderResult(value: amount.formatted(.number.precision(.fractionLength(0))), caption: "Today")
    }

    static func plausible(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data),
              let results = json["results"] as? [String: Any],
              let visitors = results["visitors"] as? [String: Any],
              let value = DockJSON.int(visitors["value"])
        else { return nil }
        return DockProviderResult(value: "\(value)", caption: "Today")
    }

    static func dataFast(_ data: Data) -> DockProviderResult? {
        guard let json = DockJSON.object(data) else { return nil }
        let nested = json["data"] as? [String: Any]
        let visitors = DockJSON.int(json["visitors"]) ?? DockJSON.int(nested?["visitors"])
        guard let visitors else { return nil }
        return DockProviderResult(value: "\(visitors)", caption: "Today")
    }

    static func currencyRate(_ data: Data, to: String) -> Double? {
        guard let json = DockJSON.object(data), let rates = json["rates"] as? [String: Any] else { return nil }
        return DockJSON.double(rates[to])
    }

    static func geocode(_ data: Data) -> (latitude: Double, longitude: Double)? {
        guard let json = DockJSON.object(data),
              let results = json["results"] as? [[String: Any]],
              let first = results.first,
              let lat = DockJSON.double(first["latitude"]),
              let lon = DockJSON.double(first["longitude"])
        else { return nil }
        return (lat, lon)
    }
}

enum DockNetworkError: Error {
    case status(Int)
    case badResponse
}

/// The only URLSession in the dock. Nothing else in Sarvkrit should call it.
enum DockNetwork {
    static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DockNetworkError.badResponse }
        guard (200..<300).contains(http.statusCode) else { throw DockNetworkError.status(http.statusCode) }
        return data
    }

    static func get(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try await data(for: request)
    }

    static func post(_ url: URL, body: Data, headers: [String: String]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try await data(for: request)
    }
}
