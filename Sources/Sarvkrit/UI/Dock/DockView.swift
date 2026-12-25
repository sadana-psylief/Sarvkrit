import AppKit
import SwiftUI

struct DockView: View {
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var dragOrigin: CGPoint?
    @State private var window: NSWindow?

    private var profile: DockProfile { store.document.activeProfile }

    var body: some View {
        let thickness = DockLayout.thickness(size: profile.size, showNames: profile.showNames)
        ZStack {
            if feature.isCollapsed && profile.autoHide {
                Capsule().fill(Color.white.opacity(0.35))
            } else {
                DockBarBackground(
                    profile: profile,
                    thickness: thickness,
                    wallpaperURL: wallpaperURL
                )
                items
                    .padding(DockTheme.padding)
            }
        }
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

    private func arrow(_ delta: Int, horizontal: Bool) -> KeyPress.Result {
        guard horizontal != profile.edge.isVertical else { return .ignored }
        feature.moveSelection(delta)
        return .handled
    }

    @ViewBuilder
    private var items: some View {
        let content = ForEach(profile.items) { item in
            DockItemView(feature: feature, item: item)
                .overlay(alignment: .topTrailing) {
                    if feature.isEditing {
                        Button {
                            feature.remove(item.id)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: DockTheme.removeBadge))
                                .foregroundStyle(.white, .red)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 4, y: -4)
                    }
                }
                .offset(y: feature.draggingID == item.id ? -DockTheme.lift : 0)
                .onDrag {
                    feature.draggingID = item.id
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .onDrop(of: [.text], delegate: DockReorderDrop(feature: feature, target: item.id))
        }
        if profile.edge.isVertical {
            VStack(spacing: DockTheme.gap) { content }
        } else if profile.stackRows {
            let mid = max(1, profile.items.count / 2)
            VStack(spacing: DockTheme.gap) {
                HStack(spacing: DockTheme.gap) {
                    ForEach(Array(profile.items.prefix(mid))) { item in rowItem(item) }
                }
                HStack(spacing: DockTheme.gap) {
                    ForEach(Array(profile.items.dropFirst(mid))) { item in rowItem(item) }
                }
            }
        } else {
            ScrollView(profile.edge.isVertical ? .vertical : .horizontal, showsIndicators: false) {
                HStack(spacing: DockTheme.gap) { content }
            }
        }
    }

    private func rowItem(_ item: DockItem) -> some View {
        DockItemView(feature: feature, item: item)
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
        Button("Edit Dock") { feature.beginEditing(); DockController.shared.toggleLibrary() }
        if feature.isEditing {
            Button("Done") { feature.endEditing(); DockController.shared.toggleLibrary() }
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
                DockController.shared.toggleLibrary()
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
