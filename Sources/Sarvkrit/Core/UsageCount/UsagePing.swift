import Foundation

/// What the daily count sends, and when. Pure, so the promise in the README is a set of tests.
///
/// **There is no identifier here, and Umami is not allowed to make one.** Left alone, Umami builds
/// a visitor from the sender's IP address and user agent, and files the country, region and city it
/// looks up from that address. So the request names a stand-in address for it to use, and the user
/// agent is the same for everybody. All Macs look like one visitor; what is counted is requests.
/// One per Mac per day makes that the number of Macs in use that day.
enum UsagePing {

    // MARK: - Settings for whoever runs this build

    /// **The Umami website ID, shared with sarvkrit.com.** Empty means the whole feature is absent:
    /// no request, no notice, no switch. Not a secret: it is in the site's page source. The site
    /// keeps its own copy, `UMAMI_WEBSITE_ID` in its `wrangler.toml`; change both together.
    static let websiteID = "788c98cf-d138-439f-a0f8-7c2a12881a01"

    /// What tells the app's counts from the site's. The name is what Umami lists under Events, and
    /// having one at all is what keeps this out of the site's visitors and page views: Umami takes
    /// an event without a name for a page view.
    static let eventName = "app-active-today"
    static let hostname = "sarvkrit-app"
    static let path = "/app"

    /// Whether someone who has not chosen is counted. `false` makes this opt-in; the notice and
    /// the switch follow.
    static let onByDefault = true

    /// Umami Cloud's documented address for events.
    static let endpoint = URL(string: "https://gateway.umami.is/api/send")!

    // MARK: - What is sent

    /// From the range reserved for documentation (RFC 5737), so it is nobody's.
    static let standInAddress = "192.0.2.1"

    /// Browser-shaped on purpose: Umami answers 200 to "Sarvkrit/1.3.0" and throws it away as a
    /// bot. Says nothing about this Mac, and must not start to.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Sarvkrit"

    /// Everything that is about this Mac. A new field belongs in the README and the Settings text.
    struct Facts: Equatable {
        var appVersion: String
        var macOS: String
        var chip: String
        /// How months are counted without an ID: add up the counts that say yes.
        var isFirstThisMonth: Bool
    }

    static func request(_ facts: Facts, websiteID: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        // Otherwise macOS adds the user's own list of preferred languages.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let body: [String: Any] = [
            "type": "event",
            "payload": [
                "website": websiteID,
                "hostname": hostname,
                "url": path,
                "name": eventName,
                "ip": standInAddress,
                "data": [
                    "version": facts.appVersion,
                    "macos": facts.macOS,
                    "chip": facts.chip,
                    "first_this_month": facts.isFirstThisMonth ? "yes" : "no",
                ],
            ] as [String: Any],
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        return request
    }

    // MARK: - When

    /// How long an unanswered notice waits before counting starts.
    static let noticePeriod: TimeInterval = 60 * 60 * 24

    static func isDue(isOn: Bool, noticeAnswered: Bool, noticeShownAt: Date?,
                      lastDay: String?, now: Date) -> Bool {
        guard isOn, lastDay != day(of: now) else { return false }
        if noticeAnswered { return true }
        guard let noticeShownAt else { return false }
        return now.timeIntervalSince(noticeShownAt) >= noticePeriod
    }

    /// `2026-12-23`, in UTC, so travelling can't make one day into two.
    static func day(of date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }

    static func isFirstThisMonth(lastDay: String?, now: Date) -> Bool {
        lastDay?.prefix(7) != day(of: now).prefix(7)
    }

    // MARK: - This Mac

    /// "27.2", without the patch.
    static func macOSVersion(_ version: OperatingSystemVersion) -> String {
        "\(version.majorVersion).\(version.minorVersion)"
    }

    /// The kind of chip, not the model. Asks the hardware, because a build running under Rosetta
    /// would call itself Intel.
    static var chip: String {
        var isARM: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let found = sysctlbyname("hw.optional.arm64", &isARM, &size, nil, 0) == 0
        return found && isARM == 1 ? "Apple silicon" : "Intel"
    }
}
