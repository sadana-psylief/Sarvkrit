import Foundation
import os

/// Counts this Mac once a day, if its owner is fine with that. See `UsagePing` for what is sent.
///
/// What it keeps, all in preferences and none of it sent: the choice, whether the notice was seen,
/// and the last day it counted.
@MainActor
final class UsageCount: ObservableObject {
    static let shared = UsageCount(
        // Test runs and build folders aren't users.
        isAvailable: !UsagePing.websiteID.isEmpty && !AppIdentity.isRunningTests
            && UpdateCheckAgent.isInstalledLocation())

    /// False hides the switch and the notice as well: a switch for something that can't happen
    /// would only raise the question.
    let isAvailable: Bool

    private let onByDefault: Bool
    private let defaults: UserDefaults
    private let now: () -> Date
    private let send: (URLRequest) async -> Bool
    private var isSending = false
    private var timer: Timer?
    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "UsageCount")

    static let enabledKey = "usageCount.enabled"
    static let answeredKey = "usageCount.noticeAnswered"
    static let shownKey = "usageCount.noticeShownAt"
    static let lastDayKey = "usageCount.lastDay"

    init(isAvailable: Bool,
         onByDefault: Bool = UsagePing.onByDefault,
         defaults: UserDefaults = .standard,
         now: @escaping () -> Date = Date.init,
         send: @escaping (URLRequest) async -> Bool = UsageCount.post) {
        self.isAvailable = isAvailable
        self.onByDefault = onByDefault
        self.defaults = defaults
        self.now = now
        self.send = send
    }

    /// Using the switch answers the notice too.
    var isOn: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? onByDefault }
        set {
            guard newValue != isOn || needsNotice else { return }
            objectWillChange.send()
            defaults.set(newValue, forKey: Self.enabledKey)
            defaults.set(true, forKey: Self.answeredKey)
        }
    }

    var needsNotice: Bool { isAvailable && !defaults.bool(forKey: Self.answeredKey) }

    /// The first time only. Not announced: nothing on screen depends on it.
    func noticeWasShown() {
        guard needsNotice, defaults.object(forKey: Self.shownKey) == nil else { return }
        defaults.set(now(), forKey: Self.shownKey)
    }

    /// Hourly rather than daily, so a Mac that was asleep or offline is still counted that day.
    func start() {
        guard isAvailable, timer == nil else { return }
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.countIfDue() }
        }
        timer.tolerance = 60 * 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Task { await countIfDue() }
    }

    func countIfDue() async {
        let moment = now()
        let lastDay = defaults.string(forKey: Self.lastDayKey)
        guard isAvailable, !isSending,
              UsagePing.isDue(isOn: isOn,
                              noticeAnswered: defaults.bool(forKey: Self.answeredKey),
                              noticeShownAt: defaults.object(forKey: Self.shownKey) as? Date,
                              lastDay: lastDay, now: moment)
        else { return }

        isSending = true
        defer { isSending = false }
        let facts = UsagePing.Facts(
            appVersion: Bundle.main.shortVersionString,
            macOS: UsagePing.macOSVersion(ProcessInfo.processInfo.operatingSystemVersion),
            chip: UsagePing.chip,
            isFirstThisMonth: UsagePing.isFirstThisMonth(lastDay: lastDay, now: moment))
        if await send(UsagePing.request(facts, websiteID: UsagePing.websiteID)) {
            defaults.set(UsagePing.day(of: moment), forKey: Self.lastDayKey)
        } else {
            log.info("not counted; trying again within the hour")
        }
    }

    /// Ephemeral: no cookies, no cache, nothing kept between one day and the next.
    nonisolated static func post(_ request: URLRequest) async -> Bool {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return (200..<300).contains(status)
    }
}
