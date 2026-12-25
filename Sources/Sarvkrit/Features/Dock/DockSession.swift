import AppKit
import CoreLocation
import Foundation
import UserNotifications

/// Timers and requests the dock owns while it is switched on. Stopping it is the whole of
/// "off means off" for anything the bar started.
final class DockSession: NSObject, CLLocationManagerDelegate {
    private weak var feature: DockFeature?
    private var timer: Timer?
    private var location: CLLocationManager?
    private var locationWait: ((CLLocation?) -> Void)?
    private let calendar = DockCalendarSource()
    private let photos = DockPhotoSource()
    private let metadataSearch = DockMetadataSearch()
    private var memo: DockVoiceMemo?
    private var lastMailRefresh = Date.distantPast
    private var pomodoroEnd: Timer?
    private var asked: [UUID: Asked] = [:]

    /// When a widget last went to the network, and with which settings. Changed settings ask again.
    private struct Asked {
        var at: Date
        var config: DockWidgetConfig
    }

    init(feature: DockFeature) {
        self.feature = feature
        super.init()
        memo = DockVoiceMemo(directory: feature.store.memoDirectory) { [weak feature] recording, duration in
            feature?.isRecording = recording
            feature?.recordingDuration = duration
        }
    }

    func start() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refreshNow()
        reconcilePomodoro()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pomodoroEnd?.invalidate()
        pomodoroEnd = nil
        memo?.stop()
        location?.stopUpdatingLocation()
        location = nil
    }

    /// - Parameter force: ask the network again now, because somebody pressed Refresh.
    func refreshNow(force: Bool = false) {
        guard let feature else { return }
        if force { asked = [:] }
        let items = feature.store.document.activeProfile.items
        refreshWeather(items, feature: feature)
        refreshConnected(items, feature: feature)
        refreshCalendar(items, feature: feature)
        refreshReminders(items, feature: feature)
        refreshPhotos(items, feature: feature)
        refreshMail(items, feature: feature)
        refreshNowPlaying(items, feature: feature)
        checkPomodoro(items, feature: feature)
    }

    func toggleMemo() {
        memo?.toggle()
    }

    func memoURLs() -> [URL] {
        memo?.recordings() ?? []
    }

    func search(_ query: String, scope: String) {
        let fallback = DockSearch.hits(matching: query, scope: scope)
        feature?.searchHits = fallback
        metadataSearch.run(matching: query, scope: scope) { [weak feature] hits in
            DispatchQueue.main.async {
                if !hits.isEmpty { feature?.searchHits = Array(hits.prefix(8)) }
            }
        }
    }

    func finishPomodoro(itemID: UUID) {
        guard let feature, var config = feature.widgetConfig(itemID) else { return }
        let phase = config.pomodoroPhase
        switch phase {
        case "focus":
            config.pomodoroCount += 1
            if config.pomodoroCount >= 4 {
                config.pomodoroCount = 0
                config.pomodoroPhase = "long"
                config.pomodoroRemaining = TimeInterval(config.longBreakMinutes * 60)
            } else {
                config.pomodoroPhase = "short"
                config.pomodoroRemaining = TimeInterval(config.shortBreakMinutes * 60)
            }
        default:
            config.pomodoroPhase = "focus"
            config.pomodoroRemaining = TimeInterval(config.focusMinutes * 60)
        }
        config.pomodoroRunning = false
        config.pomodoroEndsAt = nil
        feature.updateWidget(itemID) { $0 = config }
        notify(id: "dock.pomodoro", title: "Pomodoro", body: phase == "focus" ? "Time for a break." : "Back to it.")
    }

    func togglePomodoro(itemID: UUID) {
        guard let feature, var config = feature.widgetConfig(itemID) else { return }
        if config.pomodoroRunning {
            if let ends = config.pomodoroEndsAt {
                config.pomodoroRemaining = max(0, ends.timeIntervalSinceNow)
            }
            config.pomodoroRunning = false
            config.pomodoroEndsAt = nil
        } else {
            config.pomodoroRunning = true
            config.pomodoroEndsAt = Date().addingTimeInterval(config.pomodoroRemaining)
        }
        feature.updateWidget(itemID) { $0 = config }
        schedulePomodoroEnd()
    }

    func skipPomodoro(itemID: UUID) {
        finishPomodoro(itemID: itemID)
    }

    func completeReminder(id: String) {
        calendar.complete(reminderID: id)
        refreshNow()
    }

    func addReminder(title: String) {
        calendar.add(title: title)
        refreshNow()
    }

    func test(_ service: DockService) async -> String {
        guard let feature else { return "Dock is off" }
        guard let credential = feature.accounts.credential(for: service), !credential.token.isEmpty else {
            return "Add a token first"
        }
        do {
            _ = try await DockRequests.probe(service, credential: credential)
            return "Connected"
        } catch DockNetworkError.status(let code) {
            return "Couldn’t connect (\(code))"
        } catch {
            return "Couldn’t connect"
        }
    }

    // MARK: - Pieces

    private func isDue(_ item: DockItem, _ widget: DockWidget) -> Bool {
        if let last = asked[item.id], last.config == widget.config,
           Date().timeIntervalSince(last.at) < DockMetrics.refreshInterval { return false }
        asked[item.id] = Asked(at: Date(), config: widget.config)
        return true
    }

    private func refreshWeather(_ items: [DockItem], feature: DockFeature) {
        guard let item = widget(items, .weather), isDue(item.item, item.widget) else { return }
        let config = item.widget.config
        if config.useLocation {
            requestLocation { [weak self] location in
                guard let location else {
                    feature.phases[item.item.id] = .needsAccess("Allow Location")
                    return
                }
                self?.fetchWeather(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, item: item.item.id, feature: feature)
            }
            return
        }
        let city = config.city.trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty else {
            feature.phases[item.item.id] = .empty("Add a city")
            return
        }
        feature.phases[item.item.id] = feature.weather == nil ? .loading : .ready
        Task { [weak self] in
            do {
                var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
                components.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1")]
                let data = try await DockNetwork.get(components.url!)
                guard let place = DockProviders.geocode(data) else {
                    await MainActor.run { feature.phases[item.item.id] = .empty("No such city") }
                    return
                }
                self?.fetchWeather(latitude: place.latitude, longitude: place.longitude, item: item.item.id, feature: feature)
            } catch {
                await MainActor.run { feature.phases[item.item.id] = .failed("Offline") }
            }
        }
    }

    private func fetchWeather(latitude: Double, longitude: Double, item: UUID, feature: DockFeature) {
        Task {
            do {
                var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
                components.queryItems = [
                    URLQueryItem(name: "latitude", value: String(latitude)),
                    URLQueryItem(name: "longitude", value: String(longitude)),
                    URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
                    URLQueryItem(name: "daily", value: "temperature_2m_max"),
                    URLQueryItem(name: "forecast_days", value: "4"),
                    URLQueryItem(name: "timezone", value: "auto"),
                ]
                let data = try await DockNetwork.get(components.url!)
                guard let reading = DockWeatherCode.parse(data) else {
                    await MainActor.run { feature.phases[item] = .failed("Offline") }
                    return
                }
                await MainActor.run {
                    feature.weather = reading
                    feature.phases[item] = .ready
                }
            } catch {
                await MainActor.run { feature.phases[item] = .failed("Offline") }
            }
        }
    }

    private func refreshConnected(_ items: [DockItem], feature: DockFeature) {
        for item in items {
            guard case .widget(let widget) = item.kind, let service = widget.kind.account else { continue }
            guard feature.accounts.hasToken(for: service) else {
                feature.phases[item.id] = DockWidgetPhase.forConnected(hasToken: false, service: service.title)
                continue
            }
            guard let credential = feature.accounts.credential(for: service), isDue(item, widget) else { continue }
            if feature.metrics[item.id] == nil { feature.phases[item.id] = .loading }
            let kind = widget.kind
            let repo = widget.config.repo
            Task {
                do {
                    let result = try await DockRequests.fetch(kind, credential: credential, repo: repo)
                    await MainActor.run {
                        feature.metrics[item.id] = DockMetricValue(
                            value: result.value,
                            caption: result.caption,
                            sparkline: result.sparkline,
                            fetchedAt: Date()
                        )
                        feature.phases[item.id] = .ready
                    }
                } catch {
                    await MainActor.run {
                        feature.phases[item.id] = .failed("Offline")
                    }
                }
            }
        }
    }

    private func refreshCalendar(_ items: [DockItem], feature: DockFeature) {
        guard widget(items, .calendar) != nil else { return }
        switch calendar.eventsAccess() {
        case .missing:
            feature.events = []
            return
        case .denied:
            return
        case .allowed:
            feature.events = calendar.today()
        }
    }

    private func refreshReminders(_ items: [DockItem], feature: DockFeature) {
        guard widget(items, .reminders) != nil else { return }
        guard calendar.remindersAccess() == .allowed else { return }
        calendar.dueToday { [weak feature] lines in
            feature?.reminderLines = lines
        }
    }

    private func refreshPhotos(_ items: [DockItem], feature: DockFeature) {
        guard widget(items, .photos) != nil else { return }
        guard photos.isAuthorized else { return }
        feature.photo = photos.latest()
    }

    private func refreshMail(_ items: [DockItem], feature: DockFeature) {
        guard widget(items, .mail) != nil else { return }
        if feature.mailCount != nil, Date().timeIntervalSince(lastMailRefresh) < DockMetrics.mailInterval {
            return
        }
        lastMailRefresh = Date()
        let mail = DockMail.unread()
        feature.mailCount = mail.count
        feature.mailCaption = mail.caption
    }

    private func refreshNowPlaying(_ items: [DockItem], feature: DockFeature) {
        guard widget(items, .nowPlaying) != nil else { return }
        DockNowPlayingClient.fetch { track in
            DispatchQueue.main.async { feature.nowPlaying = track }
        }
    }

    private func reconcilePomodoro() {
        guard let feature else { return }
        for item in feature.store.document.activeProfile.items {
            guard case .widget(let widget) = item.kind, widget.kind == .pomodoro else { continue }
            var config = widget.config
            if config.pomodoroRunning, let ends = config.pomodoroEndsAt {
                let remaining = ends.timeIntervalSinceNow
                if remaining <= 0 {
                    finishPomodoro(itemID: item.id)
                } else {
                    config.pomodoroRemaining = remaining
                    feature.updateWidget(item.id) { $0.pomodoroRemaining = remaining }
                }
            }
        }
    }

    private func checkPomodoro(_ items: [DockItem], feature: DockFeature) {
        for item in items {
            guard case .widget(let widget) = item.kind, widget.kind == .pomodoro,
                  widget.config.pomodoroRunning,
                  let ends = widget.config.pomodoroEndsAt,
                  ends.timeIntervalSinceNow <= 0
            else { continue }
            finishPomodoro(itemID: item.id)
        }
        schedulePomodoroEnd()
    }

    /// The tick is every 30 seconds, and a break that starts half a minute late is a broken timer.
    private func schedulePomodoroEnd() {
        pomodoroEnd?.invalidate()
        let ends = feature?.store.document.activeProfile.items.compactMap { item -> Date? in
            guard case .widget(let widget) = item.kind, widget.config.pomodoroRunning else { return nil }
            return widget.config.pomodoroEndsAt
        }
        guard let next = ends?.min() else { return pomodoroEnd = nil }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.refreshNow() }
        RunLoop.main.add(timer, forMode: .common)
        pomodoroEnd = timer
    }

    private func notify(id: String, title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { _, _ in }
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        center.add(request)
    }

    private func requestLocation(_ done: @escaping (CLLocation?) -> Void) {
        let manager = location ?? CLLocationManager()
        location = manager
        manager.delegate = self
        if manager.authorizationStatus == .notDetermined {
            locationWait = done
            manager.requestWhenInUseAuthorization()
            return
        }
        guard manager.authorizationStatus == .authorizedAlways else {
            done(nil)
            return
        }
        locationWait = done
        manager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        locationWait?(locations.last)
        locationWait = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationWait?(nil)
        locationWait = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus == .authorizedAlways else { return }
        manager.requestLocation()
    }

    private struct FoundWidget {
        var item: DockItem
        var widget: DockWidget
    }

    private func widget(_ items: [DockItem], _ kind: DockWidgetKind) -> FoundWidget? {
        for item in items {
            if case .widget(let widget) = item.kind, widget.kind == kind {
                return FoundWidget(item: item, widget: widget)
            }
        }
        return nil
    }
}
