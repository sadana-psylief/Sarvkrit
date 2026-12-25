import AppKit
import Combine
import OSLog
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Before launch finishes, not in `applicationDidFinishLaunching`: a button tapped on a
    /// notification while the app wasn't running is delivered to the center's delegate during
    /// launch, and a delegate set afterwards never hears about it.
    func applicationWillFinishLaunching(_ notification: Notification) {
        SystemNotifications.shared.install()
    }

    /// An LSUIElement app has no Dock icon and no window of its own, so a first launch would
    /// otherwise be completely silent: the user double-clicks the app they just installed and
    /// nothing happens except a new glyph quietly appearing in the menu bar. Show onboarding
    /// once, then stay out of the way on every later launch.
    func applicationDidFinishLaunching(_ notification: Notification) {
        observeDuplicateLaunches()
        wireClipboardPicker()
        wireShelf()
        wireDock()
        wireCutPasteToasts()
        wireScreenshots()
        wireRecording()
        wireNotch()
        startMenuBar()
        wirePinToScreen()
        // Installed unconditionally, before anything can put a window on screen. This is the one
        // shortcut that must never be missing when it is needed.
        CaptureOverlayGuard.shared.install()
        reconcileKeepAwake()
        reconcileUpdateAgent()
        observeActivation()
        UsageCount.shared.start()

        // Anything the Finder handed us before this point can be opened now. See
        // `application(_:open:)` for why it has to wait.
        hasFinishedLaunching = true
        let waiting = pendingRecordings
        pendingRecordings = []
        for url in waiting { StudioEditorController.shared.open(fileAt: url) }

        guard !AppState.shared.hasCompletedOnboarding else { return }
        MainWindowController.shared.show()
    }

    /// Recordings the Finder asked for before the app had finished starting up.
    ///
    /// **`application(_:open:)` fires before `applicationDidFinishLaunching` returns** when the
    /// app is launched by double-clicking a file — which is the very first thing a Finder user
    /// does. Opening an editor from inside a half-wired app is not worth the risk, so the URL
    /// waits the few milliseconds until launch is done.
    private var pendingRecordings: [URL] = []
    private var hasFinishedLaunching = false

    /// The `sarvkrit://` URL scheme.
    ///
    /// On the delegate rather than as SwiftUI's `.onOpenURL`, which needs a window scene to
    /// attach to — this app has no window most of the time, and a scheme that only works while
    /// Settings happens to be open is worse than none.
    ///
    /// `open sarvkrit://…` against a running copy arrives here as an Apple Event, so
    /// `LSMultipleInstancesProhibited` is not in the way.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            // A recording opened from the Finder, an Open panel or the recordings list. Files
            // arrive down the same delegate method as the URL scheme, so they are sorted here.
            if url.isFileURL, url.pathExtension == RecordingBundle.fileExtension {
                Self.urlLog.info("open recording via file")
                if hasFinishedLaunching {
                    StudioEditorController.shared.open(fileAt: url)
                } else {
                    pendingRecordings.append(url)
                }
                continue
            }
            guard let command = CaptureURLCommand.parse(url) else {
                Self.urlLog.error("ignored \(url.absoluteString, privacy: .public)")
                continue
            }
            Self.urlLog.info("\(command.name, privacy: .public) via URL")
            switch command {
            case .cancel:
                CaptureOverlayGuard.shared.dismissEverything()
            case .capturePreviousArea:
                guard let screenshots = AppState.shared.features
                    .compactMap({ $0 as? ScreenshotFeature }).first else { return }
                Task { @MainActor in
                    await Self.capture(.area, with: screenshots,
                                       reopeningLastSelection: true)
                }
            case .openAnnotate(let file):
                openEditor(with: file)
            case .openFromClipboard:
                openEditorFromClipboard()
            case .openSettings(let pane):
                if let pane { AppState.shared.pendingSidebarSelection = pane }
                MainWindowController.shared.show()
            case .action(let action):
                guard let screenshots = AppState.shared.features
                    .compactMap({ $0 as? ScreenshotFeature }).first else { return }
                screenshots.perform(action)
            case .captureWindowByID(let id):
                guard let screenshots = AppState.shared.features
                    .compactMap({ $0 as? ScreenshotFeature }).first else { return }
                Task { @MainActor in await Self.captureWindow(id: id, with: screenshots) }
            case .recogniseRect(let rect, let displayIndex):
                guard let screenshots = AppState.shared.features
                    .compactMap({ $0 as? ScreenshotFeature }).first else { return }
                Task { @MainActor in
                    await Self.captureRect(rect, displayIndex: displayIndex,
                                           as: .textRecognition, with: screenshots)
                }
            case .captureRect(let rect, let displayIndex):
                guard let screenshots = AppState.shared.features
                    .compactMap({ $0 as? ScreenshotFeature }).first else { return }
                Task { @MainActor in
                    await Self.captureRect(rect, displayIndex: displayIndex, with: screenshots)
                }
            case .showRecordBar:
                guard let recording = AppState.shared.features
                    .compactMap({ $0 as? ScreenRecordingFeature }).first else { return }
                Self.toggleRecording(recording)
            case .aimRecording:
                guard let recording = AppState.shared.features
                    .compactMap({ $0 as? ScreenRecordingFeature }).first else { return }
                PreRecordBarController.shared.dismiss()
                Self.aim(recording, setup: recording.setup)
            case .record(let source, let windowID):
                guard let recording = AppState.shared.features
                    .compactMap({ $0 as? ScreenRecordingFeature }).first else { return }
                Task { @MainActor in await Self.record(source, windowID: windowID, with: recording) }
            case .addPicture(let file):
                if !StudioEditorController.shared.addPicture(from: file) {
                    Self.urlLog.error("could not add that picture")
                }
            case .editorCommand(let command):
                if !StudioEditorController.shared.perform(command) {
                    Self.urlLog.error("editor command with no editor open")
                }
            case .exportEditor(let destination, let preset):
                if !StudioEditorController.shared.export(to: destination, preset: preset) {
                    Self.urlLog.error("export refused: no editor open, or that file is being written")
                }
            case .playPause:
                if !StudioEditorController.shared.togglePlayback() {
                    Self.urlLog.error("play with no editor open")
                }
            case .seek(let seconds):
                if !StudioEditorController.shared.seek(to: seconds) {
                    Self.urlLog.error("seek with no editor open")
                }
            case .stopRecording:
                guard let recording = AppState.shared.features
                    .compactMap({ $0 as? ScreenRecordingFeature }).first else { return }
                guard recording.recorder.isRecording else {
                    Self.urlLog.error("stop-recording with nothing recording")
                    return
                }
                Self.stopRecording(recording)
            }
        }
    }

    /// Opens an image in the editor, defaulting to the newest capture.
    private func openEditor(with file: URL?) {
        guard let screenshots = AppState.shared.features
            .compactMap({ $0 as? ScreenshotFeature }).first else { return }
        let url = file ?? screenshots.store.items.first.map { screenshots.store.url(for: $0) }
        guard let url else {
            ToastPresenter.shared.show("No capture to annotate yet",
                                       symbolName: "photo.on.rectangle")
            return
        }
        do {
            try ScreenshotEditorController.shared.open(fileURL: url)
        } catch {
            Self.urlLog.error("open-annotate failed: \(String(describing: error), privacy: .public)")
            ToastPresenter.shared.show("Couldn't open that image", symbolName: "exclamationmark.triangle")
        }
    }

    private func openEditorFromClipboard() {
        guard let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self])?
            .compactMap({ $0 as? NSImage }).first,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            ToastPresenter.shared.show("No image on the clipboard", symbolName: "doc.on.clipboard")
            return
        }
        ScreenshotEditorController.shared.open(image: cgImage)
    }

    private static let urlLog = Logger(subsystem: AppIdentity.logSubsystem, category: "URLScheme")
    private static let captureLog = Logger(subsystem: AppIdentity.logSubsystem, category: "Capture")
    private static let recordingLog = Logger(subsystem: AppIdentity.logSubsystem,
                                             category: "Recording")

    /// Registers the background update check, and repairs it when it has gone missing.
    ///
    /// It goes missing for real reasons: `install.sh` updates by deleting the bundle and copying
    /// the new one over it, and the signing identity changes the day there is a paid Developer
    /// account. Reconciling costs one cheap status read and fixes both. It runs in the other
    /// direction too, so a preference turned off while a stale registration survived is repaired
    /// rather than left contradicting itself.
    ///
    /// Three gates, each for its own reason:
    ///
    /// - Not during tests. A test run must not plant login items on the machine running it.
    /// - Not before onboarding is done. Registering during the first few seconds fires a
    ///   "Background Items Added" notification from nowhere, on top of the Accessibility prompt
    ///   the user is already being asked about. It waits for a launch they arrive at themselves.
    /// - Not from outside /Applications. Registering a build directory plants a record pointing
    ///   at a path `make clean` deletes, leaving an orphan row in the user's Login Items forever.
    private func reconcileUpdateAgent() {
        guard !AppIdentity.isRunningTests,
              AppState.shared.hasCompletedOnboarding,
              UpdateCheckAgent.isInstalledLocation() else { return }
        UpdateCheckAgent.reconcile(userWants: AppState.shared.wantsAutomaticUpdateChecks)
        AppState.shared.refreshUpdateAgentStatus()
    }

    /// One of the four places the update feed is re-read. The others are launch (above), the menu
    /// bar panel appearing, and the main window opening.
    ///
    /// All four are needed, and this one alone is not enough: Sarvkrit runs as an accessory app,
    /// so opening the menu bar panel does not make it active and this never fires. A user who
    /// lives in the tray and never opens the window would otherwise never see a notice at all.
    private func observeActivation() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppState.shared.updates.refresh() }
        }
    }

    /// Launching Sarvkrit while it's already running has to do *something* visible —
    /// especially when the menu bar icon is hidden, since re-launching is then the only way
    /// back in.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // A Spotlight or Shortcuts action reopens the app too; that must not pop the window.
        guard ReopenSource.shouldShowWindow(senderProcessName: ReopenSource.currentSenderName())
        else { return false }
        MainWindowController.shared.show()
        return true
    }

    /// Closing the window must not quit: Sarvkrit's whole job happens in the background.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clipboard writes are coalesced onto a background queue so a copy never stalls the main
    /// thread. That trade is only safe if quitting waits for the last one — otherwise the most
    /// recent copies would be lost on the way out.
    /// **An export is work somebody is waiting for, so quitting asks.** And if they quit anyway,
    /// every export is cancelled and given a moment to stop — which is what removes its file. A
    /// half-written video has no header, and left on the Desktop it looks exactly like the export
    /// having produced a broken file.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let queue = ExportQueue.shared
        guard queue.isBusy else { return .terminateNow }

        let alert = NSAlert()
        alert.messageText = queue.jobs.count == 1
            ? "An export is still running"
            : "\(queue.jobs.count) exports are still running or waiting"
        alert.informativeText = "Quitting stops them, and nothing is kept of the ones that have not finished."
        alert.addButton(withTitle: "Keep Exporting")
        alert.addButton(withTitle: "Quit")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }

        queue.stopAll { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        // The export's own clean-up runs on a task that may never get its turn once the process is
        // going; this one is synchronous, so a stopped export cannot outlive the app as a file.
        if let running = ExportQueue.shared.running {
            try? FileManager.default.removeItem(at: running.work.destination)
        }

        // Belt and braces. Floating windows die with the process anyway, but quitting is exactly
        // the moment a user reaches for when something is stuck, and it must not leave anything
        // behind — including a hidden cursor.
        CaptureOverlayGuard.shared.dismissEverything()

        AppState.shared.features
            .compactMap { $0 as? ClipboardFeature }
            .forEach { $0.store.flush() }
        AppState.shared.features
            .compactMap { $0 as? ShelfFeature }
            .forEach { $0.store.flush() }
        AppState.shared.features
            .compactMap { $0 as? ScreenshotFeature }
            .forEach { $0.store.flush() }
        AppState.shared.features
            .compactMap { $0 as? WaterReminderFeature }
            .forEach { $0.flush() }
    }

    /// Same closure-wiring as the clipboard picker, for the same reason: the feature never imports
    /// the UI layer.
    private func wireShelf() {
        guard let shelf = AppState.shared.features
            .compactMap({ $0 as? ShelfFeature }).first else { return }

        ShelfController.shared.configure(feature: shelf)
        shelf.showShelf = {
            MainActor.assumeIsolated { ShelfController.shared.show() }
        }
        shelf.installEdgeStrips = { edge, thickness in
            MainActor.assumeIsolated {
                ShelfController.shared.installEdgeStrips(on: edge, thickness: thickness)
            }
        }
        shelf.removeEdgeStrips = {
            MainActor.assumeIsolated { ShelfController.shared.removeEdgeStrips() }
        }
        shelf.setEdgeStripsArmed = { armed in
            MainActor.assumeIsolated {
                ShelfController.shared.setEdgeStripsArmed(armed)
                if armed { NotchController.shared.dragBegan() } else { NotchController.shared.dragEnded() }
            }
        }
    }

    private var notchForDock: AnyCancellable?

    private func wireDock() {
        guard let dock = AppState.shared.features
            .compactMap({ $0 as? DockFeature }).first else { return }
        let notch = AppState.shared.features.compactMap { $0 as? NotchFeature }.first
        DockController.shared.configure(feature: dock) { notch?.isActive == true }
        // Along the top, the Dock makes room for the notch, so it moves when the notch is switched.
        notchForDock = notch?.$isActive.dropFirst().receive(on: DispatchQueue.main).sink { _ in dock.relayout?() }
    }

    /// The clipboard feature raises the picker through a closure so it never has to know about the
    /// UI layer — the same separation that keeps `Feature` free of SwiftUI.
    private func wireClipboardPicker() {
        guard let clipboard = AppState.shared.features
            .compactMap({ $0 as? ClipboardFeature }).first else { return }

        ClipboardPickerController.shared.configure(feature: clipboard)
        clipboard.showPicker = {
            MainActor.assumeIsolated { ClipboardPickerController.shared.show() }
        }
    }

    private func wireNotch() {
        let features = AppState.shared.features
        guard let notch = features.compactMap({ $0 as? NotchFeature }).first,
              let keepAwake = features.compactMap({ $0 as? KeepAwakeFeature }).first else { return }
        let controller = NotchController.shared
        controller.availableActions = Self.availableActions
        controller.perform = Self.perform
        controller.park = { ShelfController.shared.park($0) }
        controller.start(notch: notch, keepAwake: keepAwake)
    }

    /// What the notch and the menu panel both offer.
    private static func availableActions() -> [QuickAction] {
        let app = AppState.shared
        return QuickAction.allCases.filter { action in
            app.features.contains { $0.id == action.featureID && app.isEnabled($0) && !app.isBlocked($0) }
        }
    }

    private static func perform(_ action: QuickAction) {
        let features = AppState.shared.features
        switch action {
        case .capture: features.compactMap { $0 as? ScreenshotFeature }.first?.captureArea?()
        case .record: features.compactMap { $0 as? ScreenRecordingFeature }.first?.startStop?()
        case .shelf: ShelfController.shared.toggle()
        case .clipboard: ClipboardPickerController.shared.show()
        }
    }

    private func startMenuBar() {
        let app = AppState.shared
        let controller = MenuBarController.shared
        controller.start(app: app) { sources in
            // The panel goes first, so it is neither in the capture nor holding the keyboard.
            let actions = MenuBarView.Actions(
                available: Self.availableActions(),
                perform: { controller.close(); Self.perform($0) },
                openWindow: { controller.close(); MainWindowController.shared.show() })
            return AnyView(MenuBarView(sources: sources, actions: actions).environmentObject(app))
        }
    }

    /// Fullscreen capture, wired the same way — the feature knows nothing about toasts or windows.
    ///
    /// The capture itself is async because ScreenCaptureKit is; the hotkey fires on the main
    /// thread and hands off to a Task rather than blocking it, since a capture of a large display
    /// takes long enough to be felt as a stutter if it ran inline.
    /// The recorder reaches its HUD through these closures. Nothing under `Features/` imports
    /// the UI layer, which is why they exist at all.
    private func wireRecording() {
        guard let feature = AppState.shared.features
            .compactMap({ $0 as? ScreenRecordingFeature }).first else { return }

        feature.startStop = { MainActor.assumeIsolated { Self.toggleRecording(feature) } }
        // ⌃⇧⎋ takes everything down, and a running recording is part of everything. It stops and
        // keeps the take rather than discarding it: an escape hatch should not destroy work.
        CaptureOverlayGuard.shared.stopRecording = {
            MainActor.assumeIsolated {
                guard feature.recorder.isRecording else { return }
                Self.stopRecording(feature)
            }
        }
        // The dedicated shortcut skips straight to the area picker rather than making somebody
        // change the segmented control every time.
        feature.recordArea = {
            MainActor.assumeIsolated { Self.toggleRecording(feature, forcing: .area) }
        }
        feature.pauseResume = {
            MainActor.assumeIsolated {
                guard feature.recorder.isRecording else { return }
                RecordingHUDController.shared.onPauseResume?()
            }
        }
        feature.markMoment = {
            MainActor.assumeIsolated {
                guard feature.recorder.isRecording else { return }
                feature.recorder.flag()
                ToastPresenter.shared.show("Marked", symbolName: "flag")
            }
        }

        RecordingHUDController.shared.onStop = {
            MainActor.assumeIsolated { Self.stopRecording(feature) }
        }
        RecordingHUDController.shared.onPauseResume = {
            MainActor.assumeIsolated {
                let recorder = feature.recorder
                guard recorder.isRecording else { return }
                if recorder.isPaused { recorder.resume() } else { recorder.pause() }
            }
        }
        RecordingHUDController.shared.onDiscard = {
            Task { @MainActor in
                await feature.recorder.discard()
                RecordingHUDController.shared.dismiss()
                feature.noteRecording(false)
                ToastPresenter.shared.show("Discarded", symbolName: "trash")
            }
        }
    }

    /// **A second press stops rather than starting a second recording** — the same rule the
    /// screenshot path applies to a scrolling capture already in progress.
    @MainActor
    private static func toggleRecording(_ feature: ScreenRecordingFeature,
                                        forcing source: RecordingSource? = nil) {
        guard !feature.recorder.isRecording else { return stopRecording(feature) }
        // A start already in flight is neither a stop nor a reason to put the bar back up.
        // `isRecording` is only set once the stream is live, two `await`s later.
        guard !feature.recorder.isStarting else { return }
        if PreRecordBarController.shared.isShowing {
            return PreRecordBarController.shared.dismiss()
        }

        if let source { feature.setup.source = source }
        PreRecordBarController.shared.onRecord = { setup in
            MainActor.assumeIsolated { aim(feature, setup: setup) }
        }
        PreRecordBarController.shared.show(setup: feature.setup)
    }

    /// Works out *what* to record, then counts down, then starts.
    ///
    /// Area and window both need something chosen on screen first. Area reuses the frozen-screen
    /// overlay the screenshot path already has — the screen is captured once and the selection is
    /// drawn over a still, which is why an open menu stays put while you aim at it.
    @MainActor
    private static func aim(_ feature: ScreenRecordingFeature, setup: RecordingSetup) {
        let capturer = AppState.shared.features
            .compactMap { $0 as? ScreenshotFeature }.first?.capturer ?? SCKScreenCaptureService()

        switch setup.source {
        case .display:
            begin(feature, setup: setup, areaRect: nil, display: nil, window: nil)

        case .area:
            Task { @MainActor in
                let frames: [DisplayFrame]
                do {
                    frames = try await capturer.snapshotAllDisplays(options: CaptureOptions())
                } catch {
                    // Swallowed with `try?` until now, so a refused screen grant put nothing at
                    // all on screen — which is exactly the "I do not see the area" report.
                    let described = String(describing: error)
                    recordingLog.error("couldn't freeze the screen to aim: \(described, privacy: .public)")
                    let failure = RecordingFailureMessage.describe(error)
                    ToastPresenter.shared.show(failure.text, symbolName: failure.symbolName)
                    return
                }
                // Opens with a rectangle already on screen — last time's, or a centred default
                // the first time — so aiming is an adjustment rather than a drag from nothing.
                let seed = RecordingArea.seed(remembered: setup.lastArea,
                                              displays: frames.map(\.geometry.frame))
                CaptureOverlayController.shared.present(
                    frames: frames,
                    chrome: .init(showsCrosshair: true, showsMagnifier: true,
                                  showsDimensions: true,
                                  hint: seed == nil
                                      ? "Drag the area to record"
                                      : "Resize the area, then click inside it to record",
                                  initialSelection: seed)
                ) { _, display, rect in
                    MainActor.assumeIsolated {
                        guard let display, let rect else { return }
                        begin(feature, setup: setup, areaRect: rect, display: display, window: nil)
                    }
                }
            }

        case .window:
            Task { @MainActor in
                let windows: [CapturableWindow]
                do {
                    windows = try await capturer.shareableWindows()
                } catch {
                    let described = String(describing: error)
                    recordingLog.error("couldn't list windows to aim: \(described, privacy: .public)")
                    let failure = RecordingFailureMessage.describe(error)
                    ToastPresenter.shared.show(failure.text, symbolName: failure.symbolName)
                    return
                }
                WindowPickerListController.shared.present(
                    windows: windows,
                    thumbnail: { _ in nil }
                ) { window in
                    MainActor.assumeIsolated {
                        guard let window else { return }
                        begin(feature, setup: setup, areaRect: nil, display: nil, window: window)
                    }
                }
            }
        }
    }

    @MainActor
    private static func begin(_ feature: ScreenRecordingFeature, setup: RecordingSetup,
                              areaRect: CGRect?, display: DisplaySnapshotGeometry?,
                              window: CapturableWindow?) {
        // The countdown is the screenshot path's, unchanged: it already knows how to place itself
        // and how to be cancelled by ⌃⇧⎋.
        CountdownPresenter.shared.run(seconds: setup.countdownSeconds) { proceed in
            MainActor.assumeIsolated {
                guard proceed else { return }
                start(feature, setup: setup, areaRect: areaRect, display: display, window: window)
            }
        }
    }

    @MainActor
    private static func start(_ feature: ScreenRecordingFeature, setup: RecordingSetup,
                              areaRect: CGRect?, display: DisplaySnapshotGeometry?,
                              window: CapturableWindow?) {
        // **Unique, because `RecordingBundle.create` would otherwise reuse the directory.** The
        // name is only accurate to the second and `createDirectory(withIntermediateDirectories:)`
        // succeeds silently on one that already exists — so two recordings started inside the same
        // second wrote into one bundle, the second's screen.mov replacing the first's while the
        // first's project.json and event log survived. Two takes silently merged into one. The
        // screenshot export path has always called `unique` for exactly this reason; this one
        // simply never did.
        let destination = CaptureFilename.unique(
            base: recordingName(),
            extension: RecordingBundle.fileExtension,
            in: RecordingBundle.defaultDirectory()) { FileManager.default.fileExists(atPath: $0.path) }
        var request = setup.request(fps: feature.framesPerSecond,
                                    hidesDesktopIcons: feature.hidesDesktopIcons,
                                    destination: destination)
        request.areaRect = areaRect
        request.display = display
        request.window = window

        Task { @MainActor in
            do {
                try FileManager.default.createDirectory(
                    at: RecordingBundle.defaultDirectory(), withIntermediateDirectories: true)
                try await feature.recorder.start(request, setup: setup)
                // Remembered only now that a recording is really running. A cancelled or refused
                // aim must not overwrite the rect the user still wants back.
                if let areaRect { setup.lastArea = areaRect }
                feature.noteRecording(true)
                RecordingHUDController.shared.show(
                    elapsed: { feature.recorder.elapsed },
                    dropped: { feature.recorder.droppedFrames })
                // Nil when this take has no camera, so no window appears for a screen-only
                // recording rather than an empty circle.
                if let preview = feature.recorder.cameraPreviewLayer() {
                    CameraPreviewWindowController.shared.show(preview)
                }
            } catch RecordingError.noDisplays {
                // Denial has no error to catch; ScreenCaptureKit just reports nothing. macOS does
                // not hand a running process a new grant either, so the answer is a relaunch.
                if ScreenRecordingRelaunch.looksLikeStaleGrant(
                    preflightGranted: AppState.shared.permissions.canCaptureScreen,
                    capturedDisplayCount: 0) {
                    // Said out loud first. `relaunch()` terminates us, and an app that quits and
                    // reappears with no explanation is indistinguishable from one that crashed.
                    recordingLog.error("screen grant looks stale — relaunching")
                    ToastPresenter.shared.show("Restarting to pick up screen access",
                                               symbolName: "arrow.clockwise")
                    ScreenRecordingRelaunch.relaunch()
                } else {
                    AppState.shared.permissions.request(.screenRecording)
                }
            } catch {
                // Logged as well as shown, like the screenshot path: the toast tells the user
                // something went wrong, and only this says what. Diagnosing the last failure took
                // a crash report because this line did not exist.
                let described = String(describing: error)
                recordingLog.error("couldn't start recording: \(described, privacy: .public)")
                let failure = RecordingFailureMessage.describe(error)
                ToastPresenter.shared.show(failure.text, symbolName: failure.symbolName)
            }
        }
    }

    /// Starts a recording without the pre-record bar, for `sarvkrit://record`.
    ///
    /// Skips the bar and the countdown deliberately: a script that has asked to record has already
    /// made both of those decisions, and an unattended run should not wait for a click.
    @MainActor
    private static func record(_ source: RecordingSource, windowID: CGWindowID?,
                               with feature: ScreenRecordingFeature) async {
        guard !feature.recorder.isRecording, !feature.recorder.isStarting else {
            urlLog.error("record while one is already starting or running")
            return
        }
        let capturer = AppState.shared.features
            .compactMap { $0 as? ScreenshotFeature }.first?.capturer ?? SCKScreenCaptureService()

        var window: CapturableWindow?
        if source == .window {
            do {
                let windows = try await capturer.shareableWindows()
                // Named by id, or else the frontmost window that is not one of ours — a script
                // has no way to learn a window id ahead of time, and refusing without one would
                // make the common case unreachable.
                window = windowID.flatMap { id in windows.first { $0.id == id } }
                    ?? WindowListFilter.presentable(windows)
                        .first { $0.owningBundleID != AppIdentity.bundleID }
            } catch {
                let described = String(describing: error)
                urlLog.error("couldn't list windows for record: \(described, privacy: .public)")
            }
            guard window != nil else {
                ToastPresenter.shared.show("No window to record",
                                           symbolName: "macwindow.badge.plus")
                return
            }
        }

        // Area from a script means the whole display: there is nobody to drag a selection.
        let effective: RecordingSource = source == .area ? .display : source
        feature.setup.source = effective
        start(feature, setup: feature.setup, areaRect: nil, display: nil, window: window)
    }

    @MainActor
    private static func stopRecording(_ feature: ScreenRecordingFeature) {
        Task { @MainActor in
            let dropped = feature.recorder.droppedFrames
            let bundle = try? await feature.recorder.finish()
            RecordingHUDController.shared.dismiss()
            CameraPreviewWindowController.shared.dismiss()
            feature.noteRecording(false)
            guard let bundle else { return }
            if dropped > 0 {
                ToastPresenter.shared.show("\(dropped) frames dropped",
                                           symbolName: "exclamationmark.triangle")
            }
            // **The moment the feature turns on.** What you want after a recording is to watch it;
            // what you want after a screenshot is to send it. So this opens the editor rather than
            // revealing a file in Finder.
            StudioEditorController.shared.open(bundle)
        }
    }

    private static func recordingName() -> String {
        CaptureFilename.make(pattern: "Recording {date} at {time}", mode: .fullscreen,
                             date: Date(), counter: 0)
    }

    private func wireScreenshots() {
        guard let screenshots = AppState.shared.features
            .compactMap({ $0 as? ScreenshotFeature }).first else { return }

        screenshots.captureFullscreen = { [weak screenshots] in
            guard let screenshots else { return }
            Task { @MainActor in await Self.capture(.fullscreen, with: screenshots) }
        }
        screenshots.captureArea = { [weak screenshots] in
            guard let screenshots else { return }
            Task { @MainActor in await Self.capture(.area, with: screenshots) }
        }
        screenshots.captureWindow = { [weak screenshots] in
            guard let screenshots else { return }
            Task { @MainActor in await Self.capture(.window, with: screenshots) }
        }
        screenshots.showAllInOne = { [weak screenshots] in
            guard let screenshots else { return }
            MainActor.assumeIsolated {
                guard !AllInOneController.shared.isPresenting else {
                    AllInOneController.shared.dismiss()
                    return
                }
                Task { @MainActor in
                    await Self.allInOne(with: screenshots)
                }
            }
        }
        screenshots.showHistory = {
            MainActor.assumeIsolated { CaptureHistoryWindowController.shared.toggle() }
        }
        screenshots.pinClipboardImage = {
            MainActor.assumeIsolated { Self.pinClipboardOrUnlock() }
        }
        screenshots.recognizeText = { [weak screenshots] in
            guard let screenshots else { return }
            Task { @MainActor in await Self.capture(.textRecognition, with: screenshots) }
        }
        screenshots.captureScrolling = { [weak screenshots] in
            guard let screenshots else { return }
            Task { @MainActor in await Self.capture(.scrolling, with: screenshots) }
        }
        screenshots.restoreLastOverlay = {
            MainActor.assumeIsolated { QuickAccessController.shared.restoreLastClosed() }
        }
        screenshots.hideOverlays = {
            MainActor.assumeIsolated { QuickAccessController.shared.hideAll() }
        }

        // Pinning from the overlay, if the Pin feature exists. Wired through a closure so the
        // Screenshots feature knows nothing about pinned windows.
        QuickAccessController.shared.pinToScreen = { [weak screenshots] item in
            guard let screenshots,
                  let image = NSImage(contentsOf: screenshots.store.url(for: item)) else { return }
            MainActor.assumeIsolated {
                PinnedShotController.shared.pin(image: image, sourceRect: item.sourceRect)
            }
        }

        // The editor half. Until this is wired the Annotate button is hidden rather than present
        // and inert — a nil closure is how an absent half is absent.
        QuickAccessController.shared.openEditor = { [weak screenshots] item in
            guard let screenshots else { return }
            MainActor.assumeIsolated {
                guard let data = try? Data(contentsOf: screenshots.store.url(for: item)),
                      let contents = try? CaptureDocumentFile.decode(data) else { return }
                ScreenshotEditorController.shared.open(
                    image: contents.base ?? contents.flattened,
                    document: contents.document,
                    historyItemID: item.id)
            }
        }
        // Saving an edit rewrites the history entry in place rather than adding a second one:
        // the store is the sole writer of that directory, and the overlay and the history row are
        // both pointing at this id while the edit happens.
        ScreenshotEditorController.shared.commitEdit = {
            [weak screenshots] image, document, base, id in
            guard let screenshots, let id else { return }
            MainActor.assumeIsolated {
                // The document and base go with it, so reopening this entry finds the annotations
                // as elements rather than as pixels they have already become.
                screenshots.store.replaceImage(of: id, with: image,
                                               document: document, base: base)
            }
        }

        CaptureHistoryWindowController.shared.store = screenshots.store
        CaptureHistoryWindowController.shared.openEditor = QuickAccessController.shared.openEditor
        CaptureHistoryWindowController.shared.pinToScreen = QuickAccessController.shared.pinToScreen

        QuickAccessController.shared.store = screenshots.store
        QuickAccessController.shared.corner = screenshots.quickAccessCorner
        QuickAccessController.shared.autoCloseAfter = screenshots.quickAccessAutoClose
    }

    @MainActor
    private static func capture(_ mode: CaptureMode,
                                with feature: ScreenshotFeature,
                                timerSeconds: Int = 0,
                                memory: CaptureModeMemory? = nil,
                                showsBarImmediately: Bool = false,
                                reopeningLastSelection: Bool = false) async {
        // Pressing the shortcut again while the overlay is up should dismiss it, not stack a
        // second full-screen overlay on top of the first.
        if CaptureOverlayController.shared.isPresenting {
            CaptureOverlayController.shared.dismiss()
            return
        }
        // Pressing the scrolling shortcut again finishes the capture in progress, which is a more
        // useful second press than starting a competing session.
        if ScrollCaptureSession.shared.isRunning {
            ScrollCaptureSession.shared.finish()
            return
        }

        do {
            let options = feature.captureOptions

            // The modes aimed by dragging all go down one path, which is also the path that puts
            // the confirm bar on screen. `deliver` uses the mode that came *back*, not the one
            // that went in: the bar can change it mid-capture, and delivering as the original
            // would file a text lookup as a screenshot.
            if mode.aimsByDragging {
                var chosen = memory ?? feature.modeMemory
                chosen.mode = mode
                let (result, finalMode) = try await CaptureSession.captureInteractive(
                    startingMode: mode,
                    memory: chosen,
                    timerSeconds: timerSeconds,
                    showsBarImmediately: showsBarImmediately,
                    initialSelection: reopeningLastSelection ? feature.lastSelection : nil,
                    choosesWindowFromList: feature.choosesWindowFromList,
                    using: feature.capturer,
                    options: options,
                    chrome: feature.overlayChrome,
                    onChoice: { memory, seconds in
                        feature.modeMemory = memory
                        feature.selfTimerSeconds = seconds
                    })
                guard let result else { return }
                // Remembered so it can be retaken. Only a real capture updates it — a cancelled
                // one must not overwrite the rect the user still wants back.
                if let rect = result.sourceRect { feature.lastSelection = rect }
                deliver(result, mode: finalMode, with: feature)
                return
            }

            let result: CaptureSession.Result?
            switch mode {
            case .window:
                result = try await CaptureSession.captureWindow(
                    using: feature.capturer, options: options,
                    fromList: feature.choosesWindowFromList)
            default:
                result = try await CaptureSession.captureFullscreen(using: feature.capturer,
                                                                    options: options)
            }
            // Cancelling is an ordinary outcome, not a failure — no toast.
            guard let result else { return }
            deliver(result, mode: mode, with: feature)
        } catch {
            // Logged as well as shown. A toast tells the user something went wrong; only this says
            // *what*, and "the screenshot shortcut does nothing" is unanswerable without it.
            captureLog.error("capture \(String(describing: mode), privacy: .public) failed: \(String(describing: error), privacy: .public)")
            reportFailure()
        }
    }

    @MainActor
    private static func deliver(_ result: CaptureSession.Result,
                                mode: CaptureMode,
                                with feature: ScreenshotFeature) {
        let plan = CaptureDestination.plan(for: mode, settings: feature.destinationSettings)

        // Text recognition's output is text, not a picture — filing a PNG of it would leave junk
        // in the capture folder after every lookup. `CaptureDestination` already routes it to the
        // pasteboard alone; this is what it puts there.
        if mode == .textRecognition {
            deliverRecognisedText(from: result.image)
            return
        }

        var item: CaptureHistoryItem?
        if plan.writesFile {
            item = feature.store.add(image: result.image, mode: mode,
                                     sourceRect: result.sourceRect,
                                     displayID: result.display?.displayID)
            guard item != nil else {
                ToastPresenter.shared.show("Couldn't save the screenshot",
                                           symbolName: "exclamationmark.triangle")
                return
            }
        }
        if plan.writesClipboard {
            CaptureWriter.copyToPasteboard(result.image)
        }

        // The overlay stands in for the toast when it is on — two confirmations of the same event
        // is one too many, and the overlay says more.
        if plan.showsOverlay, let item {
            let controller = QuickAccessController.shared
            controller.corner = feature.quickAccessCorner
            controller.autoCloseAfter = feature.quickAccessAutoClose
            controller.allowShowingAgain()
            controller.show(item)
            return
        }

        let verb = plan.writesFile && plan.writesClipboard ? "saved and copied"
                 : plan.writesFile ? "saved" : "copied"
        ToastPresenter.shared.show("Screenshot \(verb)", symbolName: "camera.viewfinder")
    }

    @MainActor
    private static func deliverRecognisedText(from image: CGImage) {
        let recognised = TextRecognizer.recognize(image)
        let text = recognised.text

        if !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            TextResultController.shared.show(text: text, isBarcode: false)
            return
        }

        if let code = recognised.barcodes.first {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.payload, forType: .string)
            // The payload goes to the pasteboard and stops there. Opening a URL scanned off the
            // screen automatically is a phishing vector — a person has to choose to follow it,
            // which is what the panel's "Open Link" button is and why it is only ever an offer.
            TextResultController.shared.show(text: code.payload, isBarcode: true)
            return
        }

        ToastPresenter.shared.show("No text found", symbolName: "text.viewfinder")
    }

    /// One window, named by a script rather than pointed at.
    @MainActor
    private static func captureWindow(id: CGWindowID?,
                                      with feature: ScreenshotFeature) async {
        do {
            guard let result = try await CaptureSession.captureWindow(
                id: id, using: feature.capturer, options: feature.captureOptions) else { return }
            deliver(result, mode: .window, with: feature)
        } catch {
            captureLog.error("capture window failed: \(String(describing: error), privacy: .public)")
            reportFailure()
        }
    }

    @MainActor
    /// A rect handed over by a script: capture it and deliver it like any other capture.
    private static func captureRect(_ rect: CGRect, displayIndex: Int?,
                                    as mode: CaptureMode = .area,
                                    with feature: ScreenshotFeature) async {
        do {
            guard let result = try await CaptureSession.captureRect(
                rect, displayIndex: displayIndex, pointer: NSEvent.mouseLocation,
                using: feature.capturer,
                options: feature.captureOptions) else {
                // **Nil means something different here than it does interactively.** In the
                // hand-aimed path it is "the user cancelled", which deserves no toast. A script
                // cannot cancel: nil means the rect is not on any display, and staying silent
                // makes a typo in someone's coordinates indistinguishable from a capture that
                // worked. Driving this from a URL is exactly how it was found.
                captureLog.error("capture rect \(rect.debugDescription, privacy: .public) is not on any display")
                ToastPresenter.shared.show("That area isn't on any screen",
                                           symbolName: "rectangle.dashed")
                return
            }
            // `.area` by default, because that is what it is — the same destination rules, the
            // same history entry, the same overlay afterwards. Only the aiming was different.
            // `.textRecognition` routes the very same capture to the pasteboard as text instead,
            // which `CaptureDestination` already decides on its own.
            deliver(result, mode: mode, with: feature)
        } catch {
            captureLog.error("capture rect failed: \(String(describing: error), privacy: .public)")
            reportFailure()
        }
    }

    /// One shortcut, every mode — the same interactive capture, with the bar up before anything
    /// is drawn, because choosing the mode is the point of this one.
    private static func allInOne(with feature: ScreenshotFeature) async {
        // Pressing it again while it is up puts it away rather than stacking a second one.
        if CaptureOverlayController.shared.isPresenting || AllInOneController.shared.isPresenting {
            AllInOneController.shared.dismiss()
            CaptureOverlayController.shared.dismiss()
            return
        }
        let remembered = feature.modeMemory
        await capture(remembered.mode.aimsByDragging ? remembered.mode : .area,
                      with: feature,
                      timerSeconds: feature.selfTimerSeconds,
                      memory: remembered,
                      showsBarImmediately: true)
    }

    /// Unlock everything if anything is locked; otherwise pin whatever image is on the clipboard.
    ///
    /// Unlocking comes first and must: a locked pin takes no clicks, so this is the way out, and
    /// letting the pinning behaviour shadow it would leave someone with a dead window and a
    /// shortcut that made another one.
    ///
    /// Lives here rather than on `PinToScreenFeature` because it has two callers now — that
    /// feature's ⌃⇧P, and `sarvkrit://pin`, which has to work whether or not the feature is on.
    ///
    /// `pasteboard` is a parameter so a test can use one of its own instead of the user's clipboard.
    @MainActor
    static func pinClipboardOrUnlock(pasteboard: NSPasteboard = .general) {
        let controller = PinnedShotController.shared
        // One or the other, never both: someone unlocking a pin didn't ask for a second one.
        guard !controller.hasLockedPins else {
            controller.unlockAll()
            return
        }
        guard let image = pasteboard.readObjects(
            forClasses: [NSImage.self], options: nil)?.first as? NSImage else {
            ToastPresenter.shared.show("No image on the clipboard to pin", symbolName: "pin.slash")
            return
        }
        controller.pin(image: image, sourceRect: nil)
    }

    private static func reportFailure() {
        // A denied grant arrives as `noDisplays`, not as a permission error — there is no
        // permission error to catch. If the preflight disagrees, the grant landed after launch and
        // only a relaunch can pick it up.
        let stale = ScreenRecordingRelaunch.looksLikeStaleGrant(
            preflightGranted: AppState.shared.permissions.canCaptureScreen,
            capturedDisplayCount: 0)
        ToastPresenter.shared.show(
            stale ? "Quit and reopen Sarvkrit to finish enabling screenshots"
                  : "Couldn't take a screenshot",
            symbolName: "exclamationmark.triangle")
    }

    /// ⌃⇧P unlocks everything if anything is locked, and otherwise pins the clipboard image.
    ///
    /// Unlocking takes priority because a locked pin accepts no clicks, so this shortcut is the
    /// only way out of Lock Mode — letting the pinning behaviour shadow it would strand the user.
    private func wirePinToScreen() {
        guard let pin = AppState.shared.features
            .compactMap({ $0 as? PinToScreenFeature }).first else { return }

        pin.pinFromClipboardOrUnlock = {
            MainActor.assumeIsolated { Self.pinClipboardOrUnlock() }
        }
    }

    /// Cut & Paste raises its confirmation through a closure, so the feature never imports SwiftUI.
    private func wireCutPasteToasts() {
        guard let cutPaste = AppState.shared.features
            .compactMap({ $0 as? CutPasteFeature }).first else { return }

        cutPaste.showToast = { message, symbol in
            MainActor.assumeIsolated { ToastPresenter.shared.show(message, symbolName: symbol) }
        }
    }

    /// Checks whether a system-wide sleep override survived from a previous session.
    ///
    /// Reading is free; clearing would cost a password, so this only ever *reports* — the pane
    /// offers a button. Firing an auth dialog at launch would be worse than the problem.
    private func reconcileKeepAwake() {
        AppState.shared.features
            .compactMap { $0 as? KeepAwakeFeature }
            .forEach { $0.reconcile() }
    }

    /// A second copy of Sarvkrit that started up, found us, and exited posts this on its way
    /// out. Reopening the app has to surface *something*, and we're the instance that survived.
    private func observeDuplicateLaunches() {
        DistributedNotificationCenter.default().addObserver(
            forName: AppIdentity.showWindowNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { MainWindowController.shared.show() }
        }
    }
}
