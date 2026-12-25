import Foundation

/// Builds the requests the connected widgets make. Parsing stays in `DockProviders`.
enum DockRequests {
    static func probe(_ service: DockService, credential: DockCredential) async throws -> Data {
        switch service {
        case .github:
            return try await DockNetwork.get(
                URL(string: "https://api.github.com/user")!,
                headers: github(credential.token)
            )
        case .linear:
            return try await linear(credential.token, query: "{ viewer { id } }")
        case .shopify:
            guard let shop = shopHost(credential.shopDomain) else { throw URLError(.badURL) }
            return try await DockNetwork.get(
                URL(string: "https://\(shop)/admin/api/2024-10/shop.json")!,
                headers: ["X-Shopify-Access-Token": credential.token]
            )
        case .resend:
            return try await DockNetwork.get(
                URL(string: "https://api.resend.com/domains")!,
                headers: ["Authorization": "Bearer \(credential.token)"]
            )
        case .dub:
            return try await DockNetwork.get(
                URL(string: "https://api.dub.co/links?page=1")!,
                headers: ["Authorization": "Bearer \(credential.token)"]
            )
        case .polar:
            return try await DockNetwork.get(
                URL(string: "https://api.polar.sh/v1/users/me")!,
                headers: ["Authorization": "Bearer \(credential.token)"]
            )
        case .plausible:
            return try await DockNetwork.get(
                URL(string: "https://plausible.io/api/v1/sites")!,
                headers: ["Authorization": "Bearer \(credential.token)"]
            )
        case .datafast:
            return try await DockNetwork.get(
                URL(string: "https://datafa.st/api/v1/websites")!,
                headers: ["Authorization": "Bearer \(credential.token)"]
            )
        }
    }

    static func fetch(_ kind: DockWidgetKind, credential: DockCredential, repo: String) async throws -> DockProviderResult {
        switch kind {
        case .githubNotifications:
            let data = try await DockNetwork.get(URL(string: "https://api.github.com/notifications")!, headers: github(credential.token))
            return DockProviders.githubCount(data, caption: "Unread") ?? DockProviderResult(value: "—", caption: "Unread")
        case .githubReviews:
            let url = URL(string: "https://api.github.com/search/issues?q=is:pr+review-requested:@me")!
            let data = try await DockNetwork.get(url, headers: github(credential.token))
            return DockProviders.githubCount(data, caption: "Waiting on you") ?? DockProviderResult(value: "—", caption: "Waiting on you")
        case .githubIssues:
            let url = URL(string: "https://api.github.com/search/issues?q=is:issue+assignee:@me+is:open")!
            let data = try await DockNetwork.get(url, headers: github(credential.token))
            return DockProviders.githubCount(data, caption: "Assigned") ?? DockProviderResult(value: "—", caption: "Assigned")
        case .githubStars:
            guard let name = repository(repo) else { return DockProviderResult(value: "—", caption: "Set a repo") }
            let data = try await DockNetwork.get(URL(string: "https://api.github.com/repos/\(name)")!, headers: github(credential.token))
            return DockProviders.githubStars(data) ?? DockProviderResult(value: "—", caption: name)
        case .linearIssues:
            let data = try await linear(credential.token, query: "{ viewer { assignedIssues(first: 50) { nodes { id } } } }")
            return DockProviders.linearIssues(data) ?? DockProviderResult(value: "—", caption: "Assigned")
        case .linearCycle:
            let data = try await linear(credential.token, query: "{ cycles(filter: { isActive: { eq: true } }) { nodes { progress } } }")
            return DockProviders.linearCycle(data) ?? DockProviderResult(value: "—", caption: "This cycle")
        case .shopifyOrders, .shopifyRevenue:
            guard let shop = shopHost(credential.shopDomain) else {
                return DockProviderResult(value: "—", caption: "Check the address")
            }
            let start = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: Date()))
            let url = URL(string: "https://\(shop)/admin/api/2024-10/orders.json?status=any&created_at_min=\(start)&fields=id,total_price")!
            let data = try await DockNetwork.get(url, headers: ["X-Shopify-Access-Token": credential.token])
            guard let pair = DockProviders.shopify(data) else { return DockProviderResult(value: "—", caption: "Today") }
            return kind == .shopifyOrders ? pair.orders : pair.revenue
        case .resendEmails:
            let data = try await DockNetwork.get(URL(string: "https://api.resend.com/emails")!, headers: ["Authorization": "Bearer \(credential.token)"])
            return DockProviders.resend(data) ?? DockProviderResult(value: "—", caption: "Sent")
        case .dubClicks:
            let data = try await DockNetwork.get(URL(string: "https://api.dub.co/analytics?event=clicks&interval=24h")!, headers: ["Authorization": "Bearer \(credential.token)"])
            return DockProviders.dubClicks(data) ?? DockProviderResult(value: "—", caption: "Today")
        case .polarRevenue:
            let data = try await DockNetwork.get(URL(string: "https://api.polar.sh/v1/metrics?interval=day")!, headers: ["Authorization": "Bearer \(credential.token)"])
            return DockProviders.polarRevenue(data) ?? DockProviderResult(value: "—", caption: "Today")
        case .plausibleVisitors:
            let site = credential.siteID ?? ""
            let body = try JSONSerialization.data(withJSONObject: ["site_id": site, "period": "day", "metrics": ["visitors"]])
            let data = try await DockNetwork.post(
                URL(string: "https://plausible.io/api/v1/stats/aggregate")!,
                body: body,
                headers: ["Authorization": "Bearer \(credential.token)", "Content-Type": "application/json"]
            )
            return DockProviders.plausible(data) ?? DockProviderResult(value: "—", caption: "Today")
        case .datafastVisitors:
            let data = try await DockNetwork.get(URL(string: "https://datafa.st/api/v1/analytics?period=today")!, headers: ["Authorization": "Bearer \(credential.token)"])
            return DockProviders.dataFast(data) ?? DockProviderResult(value: "—", caption: "Today")
        default:
            return DockProviderResult(value: "—", caption: "")
        }
    }

    /// The shop's own address, or nil. The key goes to whatever this returns, so nothing but a Shopify
    /// address will do, however it was typed.
    static func shopHost(_ typed: String?) -> String? {
        var host = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where host.hasPrefix(scheme) { host.removeFirst(scheme.count) }
        host = String(host.prefix { $0 != "/" })
        if !host.contains(".") { host += ".myshopify.com" }
        let isShop = host.range(of: "^[a-z0-9][a-z0-9-]*\\.myshopify\\.com$", options: .regularExpression) != nil
        return isShop ? host : nil
    }

    /// "owner/name", or nil.
    static func repository(_ typed: String) -> String? {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.range(of: "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", options: .regularExpression) != nil ? name : nil
    }

    private static func github(_ token: String) -> [String: String] {
        [
            "Authorization": "Bearer \(token)",
            "Accept": "application/vnd.github+json",
            "User-Agent": "Sarvkrit",
        ]
    }

    private static func linear(_ token: String, query: String) async throws -> Data {
        let body = try JSONSerialization.data(withJSONObject: ["query": query])
        return try await DockNetwork.post(
            URL(string: "https://api.linear.app/graphql")!,
            body: body,
            headers: ["Authorization": token, "Content-Type": "application/json"]
        )
    }
}
