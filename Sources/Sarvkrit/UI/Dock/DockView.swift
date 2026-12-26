import AppKit
import SwiftUI

struct DockView: View {
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dragOrigin: CGPoint?
    @State private var window: NSWindow?

    private var profile: DockProfile { store.document.activeProfile }

    var body: some View {
        ZStack(alignment: profile.edge.alignment) {
            if isHidden {
                // The same line as the notch's: quiet, and marigold while something in here is running.
                Capsule()
                    .fill(isBusy ? Theme.Palette.live : Theme.Palette.inkQuiet)
                    .frame(width: profile.edge.isVertical ? DockMetrics.lineThickness : nil,
                           height: profile.edge.isVertical ? nil : DockMetrics.lineThickness)
                    // In the middle of its own strip along the edge, whatever size the window is.
                    .frame(width: profile.edge.isVertical ? DockMetrics.lineWindow : nil,
                           height: profile.edge.isVertical ? nil : DockMetrics.lineWindow)
                    .transition(.opacity)
            } else {
                ZStack {
                    DockBarBackground(profile: profile, wallpaperURL: wallpaperURL)
                    items.padding(DockMetrics.padding)
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(profile.edge.towardsEdge)))
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: profile.edge.alignment)
        .animation(isHidden ? Theme.Motion.rimClose : Theme.Motion.rimOpen, value: isHidden)
        .contentShape(Rectangle())
        .environment(\.colorScheme, .dark)
        .tint(Theme.Palette.live)
        .background(DockWindowProbe { window = $0 })
        .onHover { feature.pointer(inside: $0, reduceMotion: reduceMotion) }
        .gesture(drag)
        .contextMenu { barMenu }
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
            handleDrop(providers)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(feature.isEditing ? "Editing dock" : "Dock")
        .focusable()
        .onKeyPress(.leftArrow) { arrow(-1, horizontal: true) }
        .onKeyPress(.rightArrow) { arrow(1, horizontal: true) }
        .onKeyPress(.upArrow) { arrow(-1, horizontal: false) }
        .onKeyPress(.downArrow) { arrow(1, horizontal: false) }
        .onKeyPress(.return) {
            feature.activateSelection()
            return .handled
        }
        .onKeyPress(.escape) {
            if feature.flyout != nil {
                feature.flyout = nil
                return .handled
            }
            if feature.isEditing {
                feature.endEditing()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.delete) {
            guard feature.isEditing, let id = feature.selectedItemID else { return .ignored }
            feature.remove(id)
            return .handled
        }
        .onReceive(NotificationCenter.default.publisher(for: .dockActivateItem)) { note in
            guard let id = note.object as? UUID else { return }
            activate(id)
        }
    }

    private var isHidden: Bool { feature.isCollapsed && profile.autoHide }

    private var isBusy: Bool {
        feature.isRecording || profile.items.contains {
            if case .widget(let widget) = $0.kind { return widget.config.pomodoroRunning }
            return false
        }
    }

    private func arrow(_ delta: Int, horizontal: Bool) -> KeyPress.Result {
        guard horizontal != profile.edge.isVertical else { return .ignored }
        feature.moveSelection(delta)
        return .handled
    }

    @ViewBuilder
    private var items: some View {
        if profile.items.isEmpty {
            Button(action: edit) {
                Image(systemName: "plus").frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.Palette.ink)
            .accessibilityLabel("Add a widget")
        } else if profile.edge.isVertical {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: DockMetrics.gap) { row(profile.items[...]) }
            }
        } else if rows == 2 {
            let mid = (profile.items.count + 1) / 2
            VStack(alignment: .leading, spacing: DockMetrics.gap) {
                HStack(spacing: DockMetrics.gap) { row(profile.items.prefix(mid)) }
                HStack(spacing: DockMetrics.gap) { row(profile.items.dropFirst(mid)) }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DockMetrics.gap) { row(profile.items[...]) }
            }
        }
    }

    /// What the window was sized for. Two rows drawn in a window for one would both be cut off.
    private var rows: Int {
        let screen = window?.screen ?? NSScreen.main
        return DockLayout.rowCount(profile: profile, visibleExtent: screen?.visibleFrame.width ?? .infinity)
    }

    private func row(_ items: ArraySlice<DockItem>) -> some View {
        ForEach(items) { item in
            DockItemView(feature: feature, item: item)
                .overlay(alignment: profile.edge.isVertical ? .top : .leading) {
                    // In the gap, so it takes no room of its own.
                    if DockLayout.needsDivider(before: item, in: Array(items)) {
                        DockDivider(isUpright: profile.edge.isVertical)
                            .offset(x: profile.edge.isVertical ? 0 : -DockMetrics.gap / 2 - DockMetrics.separatorMargin,
                                    y: profile.edge.isVertical ? -DockMetrics.gap / 2 - DockMetrics.separatorMargin : 0)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if feature.isEditing { removeButton(item) }
                }
                .offset(y: feature.draggingID == item.id ? -DockMetrics.lift : 0)
                .onDrag {
                    feature.draggingID = item.id
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: DockReorderDrop(feature: feature, target: item.id))
        }
    }

    private func removeButton(_ item: DockItem) -> some View {
        Button { feature.remove(item.id) } label: {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: Theme.Typography.metric))
                .symbolRenderingMode(.palette)
                .foregroundStyle(Theme.Palette.ink, Theme.Palette.alert)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove \(item.kind.spokenName)")
    }

    private func edit() {
        feature.beginEditing()
        DockController.shared.showLibrary()
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard let window else { return }
                if dragOrigin == nil { dragOrigin = window.frame.origin }
                guard let start = dragOrigin else { return }
                window.setFrameOrigin(CGPoint(
                    x: start.x + value.translation.width,
                    y: start.y - value.translation.height
                ))
            }
            .onEnded { _ in
                defer { dragOrigin = nil }
                guard let screen = window?.screen ?? NSScreen.main else { return }
                let edge = DockLayout.nearestEdge(NSEvent.mouseLocation, in: screen.visibleFrame)
                feature.setEdge(edge)
            }
    }

    @ViewBuilder
    private var barMenu: some View {
        if feature.isEditing {
            Button("Done") { feature.endEditing(); DockController.shared.hideLibrary() }
        } else {
            Button("Edit Dock", action: edit)
        }
        Menu("Profile") {
            ForEach(feature.store.document.profiles) { profile in
                Button(profile.name) { feature.selectProfile(profile.id) }
            }
        }
        Button("Hide") { feature.hideDock?() }
    }

    private var wallpaperURL: URL? {
        guard case .image(let name) = profile.wallpaper else { return nil }
        return feature.store.wallpaperDirectory.appendingPathComponent(name)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard feature.isEditing else { return false }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier("public.file-url") {
                provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                    guard let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    DispatchQueue.main.async { pin(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier("public.plain-text") {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    DispatchQueue.main.async {
                        if let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
                            feature.addBookmark(title: url.host ?? text, url: text)
                        } else {
                            feature.addNote(text)
                        }
                    }
                }
            }
        }
        return true
    }

    private func pin(_ url: URL) {
        if url.pathExtension == "app" {
            feature.addApp(path: url.path)
        } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            feature.addFolder(path: url.path)
        } else {
            feature.addFile(path: url.path)
        }
    }

    private func activate(_ id: UUID) {
        guard let item = profile.items.first(where: { $0.id == id }) else { return }
        DockActions.activate(item, feature: feature)
    }
}

private extension DockEdge {
    /// A short way towards the edge of the screen: where the bar comes from and goes back to.
    var towardsEdge: CGSize {
        let distance = Theme.Space.lg
        switch self {
        case .bottom: return CGSize(width: 0, height: distance)
        case .top: return CGSize(width: 0, height: -distance)
        case .left: return CGSize(width: -distance, height: 0)
        case .right: return CGSize(width: distance, height: 0)
        }
    }

    var alignment: Alignment {
        switch self {
        case .bottom: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }
}

private struct DockReorderDrop: DropDelegate {
    var feature: DockFeature
    var target: UUID

    func performDrop(info: DropInfo) -> Bool {
        feature.draggingID = nil
        return true
    }

    func dropEntered(info: DropInfo) {
        guard let provider = info.itemProviders(for: [.text]).first else { return }
        _ = provider.loadObject(ofClass: String.self) { value, _ in
            guard let value, let id = UUID(uuidString: value) else { return }
            DispatchQueue.main.async { feature.move(id, before: target) }
        }
    }
}

struct DockWindowProbe: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(nsView.window) }
    }
}

@MainActor
enum DockActions {
    static func activate(_ item: DockItem, feature: DockFeature) {
        switch item.kind {
        case .app(let path):
            openApp(path)
        case .file(let path), .folder(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .bookmark(_, let url):
            if let url = URL(string: url) { NSWorkspace.shared.open(url) }
        case .separator:
            break
        case .widget(let widget):
            if widget.kind == .editDock {
                feature.beginEditing()
                DockController.shared.showLibrary()
            }
        }
    }

    static func openApp(_ path: String) {
        let url = URL(fileURLWithPath: path)
        let bundleID = Bundle(url: url)?.bundleIdentifier
        let running = bundleID.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        if NSEvent.modifierFlags.contains(.option) {
            running?.hide()
            return
        }
        if running?.isActive == true { return }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    static func showInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
