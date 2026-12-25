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
                DockPlate(width: width, label: widget.kind.title, phase: phase, compact: width <= DockTheme.plateCompact) {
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
        }
    }

    private var blockedPhase: DockWidgetPhase? {
        guard let id = widget.kind.requiredFeatureID, let title = widget.kind.requiredFeatureTitle else { return nil }
        let phase = DockWidgetPhase.forFeature(enabled: feature.featureEnabled(id), title: title)
        return phase == .ready ? nil : phase
    }

    private func plate<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        DockPlate(width: width, label: spoken, compact: width <= DockTheme.plateCompact, content: content)
    }

    private var spoken: String { widget.kind.title }

    private var editDock: some View {
        plate {
            Button {
                feature.beginEditing()
                DockController.shared.toggleLibrary()
            } label: {
                Label("Edit Dock", systemImage: "slider.horizontal.3")
                    .font(.system(size: DockTheme.title, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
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
                            DockCaption(text: identifier.split(separator: "/").last.map(String.init) ?? identifier)
                            Text(Self.time(context.date, zone: identifier))
                                .font(.system(size: DockTheme.title, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                }
            }
        }
    }

    private var pomodoro: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = remaining(at: context.date)
            plate {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        DockHero(text: Self.mmss(remaining))
                        Spacer()
                        Button { feature.togglePomodoro(itemID) } label: {
                            Image(systemName: widget.config.pomodoroRunning ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(.plain)
                        Button { feature.skipPomodoro(itemID) } label: {
                            Image(systemName: "forward.fill")
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)
                    DockCaption(text: widget.config.pomodoroPhase.capitalized)
                    Capsule()
                        .fill(Color.white.opacity(0.5))
                        .frame(height: DockTheme.phaseBar)
                }
            }
        }
    }

    private var water: some View {
        plate {
            VStack(alignment: .leading, spacing: 4) {
                DockCaption(text: waterCaption)
                Button("Done") { feature.markWater(itemID) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .font(.system(size: DockTheme.title, weight: .semibold))
            }
        }
    }

    private var progress: some View {
        let total = max(widget.config.goalTotal, 1)
        let fraction = Double(widget.config.goalCurrent) / Double(total)
        return plate {
            Button { feature.updateWidget(itemID) { $0.goalCurrent += 1 } } label: {
                HStack(spacing: 8) {
                    DockRing(fraction: fraction, label: "\(widget.config.goalCurrent)")
                    VStack(alignment: .leading, spacing: 0) {
                        Text(widget.config.goalName)
                            .font(.system(size: DockTheme.title, weight: .semibold))
                            .foregroundStyle(.white)
                        DockCaption(text: "of \(widget.config.goalTotal)")
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var notes: some View {
        plate {
            TextField("Note", text: noteBinding, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: DockTheme.caption))
                .foregroundStyle(.white)
                .lineLimit(2)
        }
    }

    private var quickNote: some View {
        plate {
            TextField("Capture a thought", text: quickNoteBinding)
                .textFieldStyle(.plain)
                .font(.system(size: DockTheme.caption))
                .foregroundStyle(.white)
                .onSubmit { appendQuickNote() }
        }
    }

    private var search: some View {
        plate {
            if searchOpen || !widget.config.note.isEmpty {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white)
                    TextField("Search", text: searchBinding)
                        .textFieldStyle(.plain)
                        .foregroundStyle(.white)
                        .onSubmit {
                            feature.search(searchBinding.wrappedValue, scope: widget.config.searchScope)
                            feature.flyout = .search(itemID)
                        }
                }
            } else {
                Button { searchOpen = true } label: {
                    Image(systemName: "magnifyingglass")
                        .frame(width: DockTheme.minHit, height: DockTheme.minHit)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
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
            .padding(12)
            .frame(width: 240)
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
        return HStack(spacing: DockTheme.gap) {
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
            .foregroundStyle(.white)
            .font(.system(size: DockTheme.title, weight: .semibold))
        }
    }

    @ViewBuilder
    private var metric: some View {
        let reading = DockBridges.monitor?.reading
        let samples = Self.sparkline(widget.kind, reading: reading)
        if widget.kind == .network {
            let rate = MetricFormatting.bytesPerSecond(reading?.snapshot.network?.downloadPerSecond)
            plate {
                VStack(alignment: .leading, spacing: 4) {
                    DockHero(text: rate)
                    DockCaption(text: "Network")
                    if !samples.isEmpty { DockSparkline(samples: samples) }
                }
            }
        } else {
            let value = Self.metricValue(widget.kind, reading: reading)
            plate {
                HStack(spacing: 8) {
                    DockRing(fraction: (value ?? 0) / 100, label: value.map { "\(Int($0.rounded()))" } ?? "—")
                    VStack(alignment: .leading, spacing: 2) {
                        DockCaption(text: widget.kind.title)
                        if !samples.isEmpty { DockSparkline(samples: samples) }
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

    private var output: some View {
        plate {
            Button {
                DockBridges.output?.cycle(.output)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(DockBridges.outputName)
                        .font(.system(size: DockTheme.title, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    DockCaption(text: "Output")
                }
            }
            .buttonStyle(.plain)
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

    private var keepAwake: some View {
        let featureOn = feature.featureEnabled("keep-awake")
        let on = featureOn && DockBridges.keepAwake?.isRunning == true
        return plate {
            Button {
                guard let keep = DockBridges.keepAwake else { return }
                if featureOn {
                    AppState.shared.setEnabled(keep, false)
                } else {
                    AppState.shared.setEnabled(keep, true)
                }
            } label: {
                Image(systemName: "cup.and.saucer")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(on ? .white : DockTheme.captionColor)
            }
            .buttonStyle(.plain)
        }
    }

    private var emoji: some View {
        plate {
            Button { feature.flyout = .emoji(itemID) } label: {
                Text(feature.recentEmoji.first ?? "☺")
                    .font(.system(size: 22))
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
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(nsColor: NSColor(hex: widget.config.hex) ?? .white))
                        .frame(width: 18, height: 18)
                    Text(widget.config.hex.isEmpty ? "Pick" : widget.config.hex)
                        .font(.system(size: DockTheme.caption, design: .monospaced))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var converter: some View {
        let value = Double(widget.config.fromValue) ?? 0
        let rate = DockCurrencyCache.rate(from: widget.config.fromUnit, to: widget.config.toUnit, cacheURL: feature.store.currencyCacheURL)
        let converted = DockConverter.convert(
            kind: widget.config.unitKind, value: value,
            from: widget.config.fromUnit, to: widget.config.toUnit, rate: rate
        )
        return plate {
            VStack(alignment: .leading, spacing: 2) {
                TextField("0", text: valueBinding)
                    .textFieldStyle(.plain)
                    .foregroundStyle(.white)
                DockCaption(text: converted.map { "\(widget.config.toUnit) \($0.formatted(.number.precision(.fractionLength(1))))" } ?? "—")
            }
        }
    }

    private var voiceMemo: some View {
        plate {
            Button { feature.toggleMemo() } label: {
                HStack(spacing: 6) {
                    Circle().fill(feature.isRecording ? .red : .white).frame(width: 8, height: 8)
                    Text(feature.isRecording ? Self.mmss(feature.recordingDuration) : "Memo")
                        .font(.system(size: DockTheme.title, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
        }
        .popover(isPresented: presented(.memos(itemID))) {
            VStack(alignment: .leading) {
                ForEach(feature.memoURLs(), id: \.path) { url in
                    Button(url.lastPathComponent) { NSWorkspace.shared.open(url) }.buttonStyle(.plain)
                }
            }
            .padding(12)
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
                            Text(event.time).font(.system(size: DockTheme.caption, design: .rounded)).monospacedDigit()
                            Text(event.title).font(.system(size: DockTheme.caption)).lineLimit(1)
                        }
                        .foregroundStyle(.white)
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
                            .font(.system(size: DockTheme.caption))
                            .foregroundStyle(line.overdue ? Color.orange : Color.white)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                TextField("Add", text: $reminderDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: DockTheme.caption))
                    .foregroundStyle(.white)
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
                        Image(nsImage: image).resizable().frame(width: DockTheme.artwork, height: DockTheme.artwork)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.system(size: DockTheme.title, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        DockCaption(text: track.artist)
                        if track.duration > 0 {
                            Capsule().fill(Color.white.opacity(0.5))
                                .frame(width: 80 * min(track.elapsed / track.duration, 1), height: 2)
                        }
                    }
                    HStack(spacing: 4) {
                        transport("backward.fill", DockNowPlayingClient.previous)
                        transport(track.playing ? "pause.fill" : "play.fill", DockNowPlayingClient.toggle)
                        transport("forward.fill", DockNowPlayingClient.next)
                    }
                }
            } else {
                DockStatusText(phase: DockNowPlayingClient.isAvailable ? .empty("—") : .empty("—"))
            }
        }
    }

    private func transport(_ symbol: String, _ command: UInt32) -> some View {
        Button { DockNowPlayingClient.send(command) } label: {
            Image(systemName: symbol).frame(width: DockTheme.minHit, height: DockTheme.minHit)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private var weather: some View {
        plate {
            if let weather = feature.weather, feature.phases[itemID] == .ready || feature.phases[itemID] == nil {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        DockHero(text: "\(Int(weather.celsius.rounded()))°")
                        Image(systemName: DockWeatherCode.symbol(for: weather.code))
                            .foregroundStyle(.white)
                    }
                    HStack(spacing: 6) {
                        ForEach(weather.days, id: \.label) { day in
                            VStack(spacing: 0) {
                                DockCaption(text: day.label)
                                Text("\(Int(day.high.rounded()))°")
                                    .font(.system(size: DockTheme.caption, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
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
                    DockEyebrow(text: widget.kind.account?.title ?? widget.kind.title)
                    if let metric, phase == .ready || phase == .failed("Offline") || isStale(metric) {
                        DockHero(text: metric.value)
                        DockCaption(text: staleOr(metric, fallback: metric.caption))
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

    private var waterCaption: String {
        if let last = widget.config.waterLastDone {
            return "Last \(last.formatted(date: .omitted, time: .shortened))"
        }
        return "Every \(widget.config.waterMinutes) min"
    }

    private var calendarPhase: DockWidgetPhase {
        switch DockCalendarSource().eventsAccess() {
        case .missing: return .needsAccess("Allow Calendar")
        case .denied: return .needsAccess("Allow Calendar")
        case .allowed: return .empty("No events today")
        }
    }

    private var photoPhase: DockWidgetPhase {
        DockPhotoSource().isDenied ? .needsAccess("Allow Photos") : .needsAccess("Allow Photos")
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
        case .clock, .worldClock, .pomodoro, .water, .progress, .search, .githubStars, .weather, .converter:
            return true
        default:
            return false
        }
    }

    private static func sparkline(_ kind: DockWidgetKind, reading: MonitorReading?) -> [Double] {
        let metric: MetricKind?
        switch kind {
        case .cpu: metric = .cpu
        case .memory: metric = .memory
        case .battery: metric = .battery
        case .network: metric = .network
        default: metric = nil
        }
        guard let metric else { return [] }
        return reading?.history[metric]?.samples.compactMap { $0 } ?? []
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

private struct DockSparkline: View {
    var samples: [Double]

    var body: some View {
        GeometryReader { geo in
            let peak = max(samples.max() ?? 1, 0.001)
            Path { path in
                for (index, sample) in samples.enumerated() {
                    let x = geo.size.width * CGFloat(index) / CGFloat(max(samples.count - 1, 1))
                    let y = geo.size.height * (1 - CGFloat(sample / peak))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(Color.white.opacity(0.7), lineWidth: 1)
        }
        .frame(height: 16)
    }
}

private struct DockWidgetEditor: View {
    @ObservedObject var feature: DockFeature
    var itemID: UUID
    var widget: DockWidget

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch widget.kind {
            case .clock:
                field("Timezone", text: optionalString(\.timezoneID))
            case .worldClock:
                field("Zones", text: zones)
            case .pomodoro:
                stepper("Focus", value: int(\.focusMinutes), range: 1...120)
                stepper("Short break", value: int(\.shortBreakMinutes), range: 1...60)
                stepper("Long break", value: int(\.longBreakMinutes), range: 1...60)
            case .water:
                stepper("Minutes", value: int(\.waterMinutes), range: 5...240)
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
                field("owner/repo", text: string(\.repo))
            case .weather:
                field("City", text: string(\.city))
            case .converter:
                Picker("Kind", selection: string(\.unitKind)) {
                    Text("Temperature").tag("temperature")
                    Text("Length").tag("length")
                    Text("Currency").tag("currency")
                }
                field("From", text: string(\.fromUnit))
                field("To", text: string(\.toUnit))
            default:
                EmptyView()
            }
        }
        .padding(12)
        .frame(width: 220)
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).textFieldStyle(.roundedBorder)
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
