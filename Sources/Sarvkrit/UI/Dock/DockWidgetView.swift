import AppKit
import SwiftUI

struct DockWidgetView: View {
    @ObservedObject var feature: DockFeature
    var itemID: UUID
    var widget: DockWidget
    var width: CGFloat

    @State private var showEditor = false
    @State private var searchOpen = false
    @State private var reminderDraft = ""

    var body: some View {
        Group {
            if let phase = blockedPhase {
                DockPlate(width: width, label: widget.kind.title) {
                    Button { feature.enableFeature(id: widget.kind.requiredFeatureID ?? "") } label: {
                        DockStatusText(phase: phase)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                switch widget.kind {
                case .editDock: editDock
                case .clock: clock
                case .worldClock: worldClock
                case .pomodoro: pomodoro
                case .water: water
                case .progress: progress
                case .notes: notes
                case .quickNote: quickNote
                case .search: search
                case .downloads: downloads
                case .appSwitcher: appSwitcher
                case .shelf: shelf
                case .clipboard: clipboard
                case .screenshots: screenshots
                case .cpu, .memory, .battery, .network: metric
                case .volume: volume
                case .output: output
                case .microphone: microphone
                case .brightness: brightness
                case .keepAwake: keepAwake
                case .emoji: emoji
                case .colorPicker: colorPicker
                case .converter: converter
                case .voiceMemo: voiceMemo
                case .calendar: calendar
                case .reminders: reminders
                case .photos: photos
                case .mail: mail
                case .nowPlaying: nowPlaying
                case .weather: weather
                default: connected
                }
            }
        }
        .contextMenu { widgetMenu }
        .popover(isPresented: $showEditor) {
            DockWidgetEditor(feature: feature, itemID: itemID, widget: widget)
                .onDisappear { feature.settingsChanged() }
        }
    }

    private var blockedPhase: DockWidgetPhase? {
        guard let id = widget.kind.requiredFeatureID, let title = widget.kind.requiredFeatureTitle else { return nil }
        let phase = DockWidgetPhase.forFeature(enabled: feature.featureEnabled(id), title: title)
        return phase == .ready ? nil : phase
    }

    private func plate<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        DockPlate(width: width, label: widget.kind.title, content: content)
    }

    private var editDock: some View {
        plate {
            Button {
                feature.beginEditing()
                DockController.shared.showLibrary()
            } label: {
                Label("Edit Dock", systemImage: "slider.horizontal.3")
            }
        }
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            plate {
                VStack(alignment: .leading, spacing: 0) {
                    DockHero(text: context.date.formatted(date: .omitted, time: .shortened))
                    if let zone = widget.config.timezoneID, let tz = TimeZone(identifier: zone) {
                        DockCaption(text: Self.zoned(context.date, zone: tz))
                    } else {
                        DockCaption(text: context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    }
                }
            }
        }
    }

    private var worldClock: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            plate {
                HStack(spacing: 10) {
                    ForEach(widget.config.timezones.prefix(3), id: \.self) { identifier in
                        VStack(alignment: .leading, spacing: 0) {
                            DockCaption(text: Self.city(identifier))
                            Text(Self.time(context.date, zone: identifier))
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    /// "America/New_York" to "New York".
    private static func city(_ identifier: String) -> String {
        (identifier.split(separator: "/").last.map(String.init) ?? identifier).replacingOccurrences(of: "_", with: " ")
    }

    private var pomodoro: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = remaining(at: context.date)
            let isRunning = widget.config.pomodoroRunning
            plate {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack(spacing: 0) {
                        DockHero(text: Self.mmss(remaining))
                        Spacer(minLength: 0)
                        symbolButton(isRunning ? "pause.fill" : "play.fill", isRunning ? "Pause" : "Start") {
                            feature.togglePomodoro(itemID)
                        }
                        symbolButton("forward.fill", "Skip") { feature.skipPomodoro(itemID) }
                    }
                    MeterBar(value: remaining, ceiling: phaseLength,
                             color: isRunning ? Theme.Palette.live : Theme.Palette.inkQuiet)
                        .accessibilityLabel(widget.config.pomodoroPhase == "focus" ? "Focus" : "Break")
                }
            }
        }
    }

    private var phaseLength: TimeInterval {
        switch widget.config.pomodoroPhase {
        case "short": return TimeInterval(widget.config.shortBreakMinutes * 60)
        case "long": return TimeInterval(widget.config.longBreakMinutes * 60)
        default: return TimeInterval(widget.config.focusMinutes * 60)
        }
    }

    private func symbolButton(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: Theme.Typography.body))
                .frame(width: DockMetrics.minHit, height: DockMetrics.minHit)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .help(name)
    }

    @ViewBuilder
    private var water: some View {
        if let water = DockBridges.water {
            DockWatching(source: water) { water in
                plate {
                    Button { water.logDrink(milliliters: water.glassMilliliters) } label: {
                        HStack(spacing: Theme.Space.md) {
                            DockGauge(fraction: Double(water.consumedToday) / Double(max(1, water.goalMilliliters)),
                                      label: "\(water.consumedToday * 100 / max(1, water.goalMilliliters))%")
                            VStack(alignment: .leading, spacing: 0) {
                                Text(water.unit.format(water.consumedToday)).lineLimit(1)
                                DockCaption(text: "Add a glass")
                            }
                        }
                    }
                }
            }
        }
    }

    private var progress: some View {
        let total = max(widget.config.goalTotal, 1)
        return plate {
            Button { feature.updateWidget(itemID) { $0.goalCurrent += 1 } } label: {
                HStack(spacing: Theme.Space.md) {
                    DockGauge(fraction: Double(widget.config.goalCurrent) / Double(total),
                              label: "\(widget.config.goalCurrent)")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(widget.config.goalName).lineLimit(1)
                        DockCaption(text: "of \(widget.config.goalTotal)")
                    }
                }
            }
        }
    }

    private var notes: some View {
        plate {
            TextField("Note", text: noteBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: Theme.Typography.caption))
                .lineLimit(2)
        }
    }

    private var quickNote: some View {
        plate {
            TextField("Capture a thought", text: quickNoteBinding)
                .textFieldStyle(.plain)
                .font(.system(size: Theme.Typography.caption))
                .onSubmit { appendQuickNote() }
        }
    }

    private var search: some View {
        plate {
            if searchOpen || !widget.config.note.isEmpty {
                HStack {
                    Image(systemName: "magnifyingglass")
                    TextField("Search", text: searchBinding)
                        .textFieldStyle(.plain)
                        .onSubmit {
                            feature.search(searchBinding.wrappedValue, scope: widget.config.searchScope)
                            feature.flyout = .search(itemID)
                        }
                }
            } else {
                Button { searchOpen = true } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text("Search")
                    }
                    .foregroundStyle(Theme.Palette.inkQuiet)
                    .frame(maxWidth: .infinity, minHeight: DockMetrics.minHit, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .popover(isPresented: presented(.search(itemID))) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(feature.searchHits.prefix(8)) { hit in
                    Button(hit.title) { NSWorkspace.shared.open(URL(fileURLWithPath: hit.path)) }
                        .buttonStyle(.plain)
                }
                if feature.searchHits.isEmpty { DockCaption(text: "Nothing matched") }
                Button("Show in Finder") {
                    let urls = feature.searchHits.prefix(8).map { URL(fileURLWithPath: $0.path) }
                    guard !urls.isEmpty else { return }
                    NSWorkspace.shared.activateFileViewerSelecting(urls)
                }
                .buttonStyle(.plain)
            }
            .dockFlyout(width: 260)
        }
    }

    private var downloads: some View {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let count = Self.addedToday(folder)
        return plate {
            Button {
                guard folder != nil else { return }
                feature.flyout = .folder(itemID)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    DockHero(text: "\(count)")
                    DockCaption(text: "Downloads today")
                }
            }
            .buttonStyle(.plain)
        }
        .popover(isPresented: presented(.folder(itemID))) {
            if let folder {
                DockFolderFlyout(path: folder.path)
            }
        }
    }

    private var appSwitcher: some View {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != AppIdentity.bundleID }
            .prefix(6)
        return HStack(spacing: DockMetrics.gap) {
            ForEach(Array(apps), id: \.processIdentifier) { app in
                Button { app.activate(options: [.activateAllWindows]) } label: {
                    Image(nsImage: app.icon ?? NSImage())
                        .resizable()
                        .frame(width: feature.store.document.activeProfile.size.icon,
                               height: feature.store.document.activeProfile.size.icon)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var shelf: some View {
        plate {
            DockShelfBody()
        }
    }

    private var clipboard: some View {
        plate {
            DockClipboardBody()
        }
    }

    private var screenshots: some View {
        plate {
            HStack(spacing: 8) {
                Button("Capture") { DockBridges.screenshot?.captureArea?() }
                Button("History") { DockBridges.screenshot?.showHistory?() }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var metric: some View {
        if let monitor = DockBridges.monitor {
            DockWatching(source: monitor) { monitor in
                plate {
                    HStack(spacing: Theme.Space.md) {
                        if widget.kind == .network {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(MetricFormatting.bytesPerSecond(monitor.reading.snapshot.network?.downloadPerSecond))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                DockCaption(text: "Down")
                            }
                        } else {
                            let value = Self.metricValue(widget.kind, reading: monitor.reading)
                            DockGauge(fraction: value.map { $0 / 100 },
                                      label: value.map { "\(Int(min(100, $0).rounded()))%" } ?? MetricFormatting.placeholder)
                            DockCaption(text: widget.kind.title)
                        }
                    }
                }
            }
        }
    }

    private var volume: some View {
        plate {
            DockVolumeBody()
        }
    }

    @ViewBuilder
    private var output: some View {
        if let output = DockBridges.output {
            DockWatching(source: output) { output in
                plate {
                    Button { output.cycle(.output) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(DockBridges.outputName).lineLimit(1)
                            DockCaption(text: "Output")
                        }
                    }
                }
            }
        }
    }

    private var microphone: some View {
        plate {
            DockMicBody()
        }
    }

    private var brightness: some View {
        plate {
            DockBrightnessBody()
        }
    }

    @ViewBuilder
    private var keepAwake: some View {
        if let keepAwake = DockBridges.keepAwake {
            DockWatching(source: keepAwake) { keepAwake in
                plate {
                    Button { AppState.shared.setEnabled(keepAwake, false) } label: {
                        HStack(spacing: Theme.Space.sm) {
                            Image(systemName: "cup.and.saucer.fill")
                                .font(.system(size: Theme.Typography.metric))
                                .foregroundStyle(Theme.Palette.live)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Awake")
                                DockCaption(text: "Turn off")
                            }
                        }
                    }
                }
            }
        }
    }

    private var emoji: some View {
        plate {
            Button { feature.flyout = .emoji(itemID) } label: {
                HStack(spacing: Theme.Space.sm) {
                    if let emoji = feature.recentEmoji.first { Text(emoji) } else { Image(systemName: "face.smiling") }
                    DockCaption(text: "Emoji")
                }
                .font(.system(size: Theme.Typography.metric))
            }
            .buttonStyle(.plain)
        }
        .popover(isPresented: presented(.emoji(itemID))) {
            DockEmojiFlyout(feature: feature)
        }
    }

    private var colorPicker: some View {
        plate {
            Button { pickColor() } label: {
                HStack(spacing: 8) {
                    if let colour = NSColor(hex: widget.config.hex) {
                        RoundedRectangle(cornerRadius: Theme.Space.xs)
                            .fill(Color(nsColor: colour))
                            .frame(width: Theme.Space.lg, height: Theme.Space.lg)
                        Text(widget.config.hex).font(.system(size: Theme.Typography.caption)).monospacedDigit()
                    } else {
                        Image(systemName: "eyedropper")
                        DockCaption(text: "Pick a colour")
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var converter: some View {
        DockWatching(source: DockCurrencyRates.shared) { rates in
            let config = widget.config
            let isMoney = config.unitKind == "currency"
            let converted = DockConverter.convert(
                kind: config.unitKind, value: Double(config.fromValue) ?? 0, from: config.fromUnit, to: config.toUnit,
                rate: isMoney ? rates.rate(from: config.fromUnit, to: config.toUnit) : nil)
            plate {
                HStack(spacing: Theme.Space.sm) {
                    TextField("0", text: valueBinding)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .frame(width: DockMetrics.gauge.width)
                        .accessibilityLabel("Amount in \(config.fromUnit)")
                    DockCaption(text: DockConverter.symbol(config.fromUnit, kind: config.unitKind))
                    Image(systemName: "arrow.right")
                        .font(.system(size: Theme.Typography.caption))
                        .foregroundStyle(Theme.Palette.inkQuiet)
                        .accessibilityHidden(true)
                    Text(converted.map { $0.formatted(.number.precision(.fractionLength(0...2))) }
                         ?? MetricFormatting.placeholder)
                        .monospacedDigit()
                        .lineLimit(1)
                    DockCaption(text: DockConverter.symbol(config.toUnit, kind: config.unitKind))
                }
            }
            // Only for money. The other units are worked out here.
            .task(id: "\(isMoney)\(config.fromUnit)\(config.toUnit)") {
                if isMoney { await rates.refresh(from: config.fromUnit, to: config.toUnit) }
            }
        }
    }

    private var voiceMemo: some View {
        plate {
            Button { feature.toggleMemo() } label: {
                HStack(spacing: 6) {
                    Circle().fill(feature.isRecording ? Theme.Palette.alert : Theme.Palette.inkQuiet)
                        .frame(width: Theme.Space.sm, height: Theme.Space.sm)
                    Text(feature.isRecording ? Self.mmss(feature.recordingDuration) : "Memo")
                        .monospacedDigit()
                }
            }
            .buttonStyle(.plain)
        }
        .popover(isPresented: presented(.memos(itemID))) {
            VStack(alignment: .leading, spacing: Theme.Space.sm) {
                if feature.memoURLs().isEmpty { DockCaption(text: "No memos yet") }
                ForEach(feature.memoURLs(), id: \.path) { url in
                    Button(url.lastPathComponent) { NSWorkspace.shared.open(url) }
                }
            }
            .dockFlyout(width: 240)
        }
    }

    private var calendar: some View {
        plate {
            VStack(alignment: .leading, spacing: 2) {
                if feature.events.isEmpty {
                    DockStatusText(phase: calendarPhase)
                } else {
                    ForEach(feature.events) { event in
                        HStack {
                            Text(event.time).font(.system(size: Theme.Typography.caption)).monospacedDigit()
                            Text(event.title).font(.system(size: Theme.Typography.caption)).lineLimit(1)
                        }
                    }
                }
            }
        }
        .onTapGesture {
            let source = DockCalendarSource()
            if source.eventsAccess() == .allowed {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
            } else if source.eventsAccess() == .missing {
                source.requestEvents()
            } else {
                openPrivacy("Privacy_Calendars")
            }
        }
    }

    private var reminders: some View {
        plate {
            VStack(alignment: .leading, spacing: 2) {
                if feature.reminderLines.isEmpty {
                    DockStatusText(phase: .empty("Nothing due"))
                }
                ForEach(feature.reminderLines) { line in
                    Button { feature.completeReminder(line.id) } label: {
                        Text(line.title)
                            .font(.system(size: Theme.Typography.caption))
                            .foregroundStyle(line.overdue ? Theme.Palette.alert : Theme.Palette.ink)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                TextField("Add", text: $reminderDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.Typography.caption))
                    .onSubmit { submitReminder() }
            }
        }
    }

    private var photos: some View {
        plate {
            if let image = feature.photo {
                Image(nsImage: image).resizable().scaledToFill().clipped()
            } else {
                DockStatusText(phase: photoPhase)
            }
        }
        .onTapGesture {
            let source = DockPhotoSource()
            if source.isAuthorized {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Photos.app"))
            } else if source.isDenied {
                openPrivacy("Privacy_Photos")
            } else {
                source.request()
            }
        }
    }

    private var mail: some View {
        plate {
            VStack(alignment: .leading, spacing: 0) {
                DockHero(text: feature.mailCount.map(String.init) ?? "—")
                DockCaption(text: feature.mailCaption.isEmpty ? "Unread" : feature.mailCaption)
            }
        }
    }

    private var nowPlaying: some View {
        plate {
            if let track = feature.nowPlaying {
                HStack(spacing: 8) {
                    if let data = track.artwork, let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().frame(width: DockMetrics.artwork, height: DockMetrics.artwork)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).lineLimit(1)
                        DockCaption(text: track.artist)
                        if track.duration > 0 { MeterBar(value: track.elapsed, ceiling: track.duration) }
                    }
                    HStack(spacing: 0) {
                        transport("backward.fill", "Previous", DockNowPlayingClient.previous)
                        transport(track.playing ? "pause.fill" : "play.fill", "Play or Pause", DockNowPlayingClient.toggle)
                        transport("forward.fill", "Next", DockNowPlayingClient.next)
                    }
                }
            } else {
                DockStatusText(phase: .empty("Nothing playing"))
            }
        }
    }

    private func transport(_ symbol: String, _ name: String, _ command: UInt32) -> some View {
        symbolButton(symbol, name) { DockNowPlayingClient.send(command) }
    }

    private var weather: some View {
        plate {
            if let weather = feature.weather, feature.phases[itemID] == .ready || feature.phases[itemID] == nil {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        DockHero(text: "\(Int(weather.celsius.rounded()))°")
                        Image(systemName: DockWeatherCode.symbol(for: weather.code))
                    }
                    HStack(spacing: 6) {
                        ForEach(weather.days, id: \.label) { day in
                            VStack(spacing: 0) {
                                DockCaption(text: day.label)
                                Text("\(Int(day.high.rounded()))°")
                                    .font(.system(size: Theme.Typography.caption, weight: .semibold))
                            }
                        }
                    }
                }
            } else {
                Button { feature.refresh() } label: {
                    DockStatusText(phase: feature.phases[itemID] ?? .empty("Add a city"))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var connected: some View {
        let phase = feature.phases[itemID] ?? (widget.kind.account.map {
            DockWidgetPhase.forConnected(hasToken: feature.accounts.hasToken(for: $0), service: $0.title)
        } ?? .ready)
        let metric = feature.metrics[itemID]
        return plate {
            Button {
                if case .needsToken = phase {
                    MainWindowController.shared.show(selecting: "dock")
                } else if let url = widget.kind.opensURL.flatMap(URL.init(string:)) {
                    NSWorkspace.shared.open(url)
                } else {
                    feature.refresh()
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    if let metric, phase == .ready || phase == .failed("Offline") || isStale(metric) {
                        DockHero(text: metric.value)
                        DockCaption(text: "\(widget.kind.account?.title ?? widget.kind.title) · "
                                    + staleOr(metric, fallback: metric.caption))
                    } else {
                        DockStatusText(phase: phase)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var widgetMenu: some View {
        Button("Refresh") { feature.refresh() }
        if Self.editable(widget.kind) {
            Button("Edit") { showEditor = true }
        }
        if widget.kind == .voiceMemo {
            Button("Recordings") { feature.flyout = .memos(itemID) }
        }
        if widget.kind == .weather {
            Button(widget.config.useLocation ? "Use a city" : "Use my location") {
                feature.updateWidget(itemID) { $0.useLocation.toggle() }
                feature.refresh()
            }
        }
        if feature.isEditing {
            Button("Remove") { feature.remove(itemID) }
        }
    }

    private var noteBinding: Binding<String> {
        Binding(
            get: { widget.config.note },
            set: { newValue in feature.updateWidget(itemID) { $0.note = newValue } }
        )
    }

    private var quickNoteBinding: Binding<String> {
        Binding(get: { widget.config.note }, set: { newValue in feature.updateWidget(itemID) { $0.note = newValue } })
    }

    private var searchBinding: Binding<String> {
        Binding(get: { widget.config.note }, set: { newValue in feature.updateWidget(itemID) { $0.note = newValue } })
    }

    private var valueBinding: Binding<String> {
        Binding(get: { widget.config.fromValue }, set: { newValue in feature.updateWidget(itemID) { $0.fromValue = newValue } })
    }

    private func presented(_ flyout: DockFlyout) -> Binding<Bool> {
        Binding(get: { feature.flyout == flyout }, set: { feature.flyout = $0 ? flyout : nil })
    }

    private var calendarPhase: DockWidgetPhase {
        switch DockCalendarSource().eventsAccess() {
        case .missing: return .needsAccess("Allow Calendar")
        case .denied: return .needsAccess("Allow Calendar")
        case .allowed: return .empty("No events today")
        }
    }

    private var photoPhase: DockWidgetPhase {
        .needsAccess("Allow Photos")
    }

    private func remaining(at date: Date) -> TimeInterval {
        if widget.config.pomodoroRunning, let ends = widget.config.pomodoroEndsAt {
            return max(0, ends.timeIntervalSince(date))
        }
        return widget.config.pomodoroRemaining
    }

    private func appendQuickNote() {
        let line = widget.config.note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        let url = feature.store.quickNoteURL
        let prefix = FileManager.default.fileExists(atPath: url.path) ? "\n" : ""
        if let data = (prefix + line).data(using: .utf8) {
            if FileManager.default.fileExists(atPath: url.path), let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
        feature.updateWidget(itemID) { $0.note = "" }
    }

    private func pickColor() {
        NSColorSampler().show { color in
            guard let color else { return }
            let hex = color.hexString
            feature.updateWidget(itemID) { $0.hex = hex }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
        }
    }

    private func isStale(_ metric: DockMetricValue) -> Bool {
        DockWidgetPhase.staleCaption(fetchedAt: metric.fetchedAt, now: Date()) != nil
    }

    private func staleOr(_ metric: DockMetricValue, fallback: String) -> String {
        DockWidgetPhase.staleCaption(fetchedAt: metric.fetchedAt, now: Date()) ?? fallback
    }

    private static func zoned(_ date: Date, zone: TimeZone) -> String {
        let city = zone.identifier.split(separator: "/").last.map(String.init) ?? zone.identifier
        return "\(city) \(time(date, zone: zone.identifier))"
    }

    private static func time(_ date: Date, zone: String) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.timeZone = TimeZone(identifier: zone)
        return formatter.string(from: date)
    }

    private static func mmss(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private static func addedToday(_ folder: URL?) -> Int {
        guard let folder else { return 0 }
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        let start = Calendar.current.startOfDay(for: Date())
        return urls.filter { url in
            let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return date >= start
        }.count
    }

    private func openPrivacy(_ query: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(query)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func submitReminder() {
        let title = reminderDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let source = DockCalendarSource()
        switch source.remindersAccess() {
        case .missing:
            source.requestReminders()
        case .denied:
            openPrivacy("Privacy_Reminders")
        case .allowed:
            feature.addReminder(title)
            reminderDraft = ""
        }
    }

    private static func editable(_ kind: DockWidgetKind) -> Bool {
        switch kind {
        case .clock, .worldClock, .pomodoro, .progress, .search, .githubStars, .weather, .converter:
            return true
        default:
            return false
        }
    }

    private static func metricValue(_ kind: DockWidgetKind, reading: MonitorReading?) -> Double? {
        switch kind {
        case .cpu: return reading?.snapshot.cpu?.usage
        case .memory: return reading?.snapshot.memory?.usagePercent
        case .battery: return reading?.snapshot.battery?.percent
        case .network:
            let down = reading?.snapshot.network?.downloadPerSecond
            return down
        default: return nil
        }
    }
}

private extension NSColor {
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    var hexString: String {
        guard let converted = usingColorSpace(.sRGB) else { return "" }
        let r = Int(converted.redComponent * 255)
        let g = Int(converted.greenComponent * 255)
        let b = Int(converted.blueComponent * 255)
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

struct DockWidgetEditor: View {
    @ObservedObject var feature: DockFeature
    var itemID: UUID
    var widget: DockWidget

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch widget.kind {
            case .clock:
                field("Time zone. Empty is this Mac's", text: optionalString(\.timezoneID), prompt: "Asia/Kolkata")
            case .worldClock:
                field("Time zones, separated by commas", text: zones, prompt: "Europe/London")
            case .pomodoro:
                stepper("Focus", value: int(\.focusMinutes), range: 1...120)
                stepper("Short break", value: int(\.shortBreakMinutes), range: 1...60)
                stepper("Long break", value: int(\.longBreakMinutes), range: 1...60)
            case .progress:
                field("Name", text: string(\.goalName))
                stepper("Current", value: int(\.goalCurrent), range: 0...10_000)
                stepper("Total", value: int(\.goalTotal), range: 1...10_000)
            case .search:
                Picker("Scope", selection: string(\.searchScope)) {
                    Text("Both").tag("both")
                    Text("Apps").tag("apps")
                    Text("Files").tag("files")
                }
                .pickerStyle(.segmented)
            case .githubStars:
                field("Repository", text: string(\.repo), prompt: "owner/name")
            case .weather:
                field("City", text: string(\.city))
            case .converter:
                Picker("Convert", selection: unitKind) {
                    Text("Temperature").tag("temperature")
                    Text("Length").tag("length")
                    Text("Money").tag("currency")
                }
                if let units = DockConverter.units[widget.config.unitKind] {
                    unit("From", string(\.fromUnit), units)
                    unit("To", string(\.toUnit), units)
                } else {
                    field("From", text: currency(\.fromUnit), prompt: "USD")
                    field("To", text: currency(\.toUnit), prompt: "EUR")
                }
            default:
                EmptyView()
            }
        }
        .buttonStyle(.bordered)
        .dockFlyout(width: 260)
    }

    private func field(_ title: String, text: Binding<String>, prompt: String = "") -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            DockCaption(text: title)
            TextField(title, text: text, prompt: Text(prompt)).textFieldStyle(.roundedBorder).labelsHidden()
        }
    }

    private func unit(_ title: String, _ selection: Binding<String>, _ units: [String]) -> some View {
        Picker(title, selection: selection) {
            ForEach(units, id: \.self) { Text(DockConverter.symbol($0, kind: widget.config.unitKind)).tag($0) }
        }
    }

    /// Changes the units with the kind. Left as they were, it would try to turn degrees into miles.
    private var unitKind: Binding<String> {
        Binding(get: { widget.config.unitKind }, set: { kind in
            feature.updateWidget(itemID) {
                guard kind != $0.unitKind else { return }
                $0.unitKind = kind
                ($0.fromUnit, $0.toUnit) = DockConverter.defaults(for: kind)
            }
        })
    }

    private func currency(_ key: WritableKeyPath<DockWidgetConfig, String>) -> Binding<String> {
        let text = string(key)
        return Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.uppercased().prefix(3)) })
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper("\(title) \(value.wrappedValue)", value: value, in: range)
    }

    private func string(_ key: WritableKeyPath<DockWidgetConfig, String>) -> Binding<String> {
        Binding(
            get: { widget.config[keyPath: key] },
            set: { newValue in feature.updateWidget(itemID) { $0[keyPath: key] = newValue } }
        )
    }

    private func int(_ key: WritableKeyPath<DockWidgetConfig, Int>) -> Binding<Int> {
        Binding(
            get: { widget.config[keyPath: key] },
            set: { newValue in feature.updateWidget(itemID) { $0[keyPath: key] = newValue } }
        )
    }

    private var optionalString: (WritableKeyPath<DockWidgetConfig, String?>) -> Binding<String> {{ key in
        Binding(
            get: { widget.config[keyPath: key] ?? "" },
            set: { newValue in
                feature.updateWidget(itemID) { $0[keyPath: key] = newValue.isEmpty ? nil : newValue }
            }
        )
    }}

    private var zones: Binding<String> {
        Binding(
            get: { widget.config.timezones.joined(separator: ", ") },
            set: { newValue in
                let parts = newValue.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                feature.updateWidget(itemID) { $0.timezones = parts }
            }
        )
    }
}
