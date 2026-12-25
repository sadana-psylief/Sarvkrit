import AppKit
import SwiftUI

struct DockItemView: View {
    @ObservedObject var feature: DockFeature
    var item: DockItem

    private var size: DockSize { feature.store.document.activeProfile.size }
    private var showNames: Bool { feature.store.document.activeProfile.showNames }

    var body: some View {
        VStack(spacing: 2) {
            bodyContent
                .frame(height: size.content - DockTheme.padding * 2)
            if showNames, case .app(let path) = item.kind {
                Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                    .font(.system(size: DockTheme.caption))
                    .foregroundStyle(DockTheme.captionColor)
                    .lineLimit(1)
                    .frame(width: size.icon + 8)
            }
        }
        .accessibilityLabel(item.kind.spokenName)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(feature.selectedItemID == item.id ? Color.white.opacity(0.55) : Color.clear, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var bodyContent: some View {
        switch item.kind {
        case .separator:
            Rectangle()
                .fill(DockTheme.separator)
                .frame(width: DockTheme.separatorBreadth)
                .padding(.horizontal, DockTheme.separatorMargin)
        case .app(let path):
            DockAppIcon(path: path, side: size.icon, itemID: item.id, feature: feature)
        case .folder(let path):
            DockFolderIcon(path: path, side: size.icon, itemID: item.id, feature: feature)
        case .file(let path):
            DockFileRow(path: path)
        case .bookmark(let title, let url):
            DockBookmarkRow(title: title, url: url)
        case .widget(let widget):
            DockWidgetView(feature: feature, itemID: item.id, widget: widget, width: DockLayout.plateWidth(for: widget.kind))
        }
    }
}

struct DockAppIcon: View {
    var path: String
    var side: CGFloat
    var itemID: UUID
    @ObservedObject var feature: DockFeature
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let running = Self.isRunning(path)
        Button {
            DockActions.openApp(path)
        } label: {
            VStack(spacing: 2) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .frame(width: side, height: side)
                Circle()
                    .fill(running ? Color.white : Color.clear)
                    .frame(width: DockTheme.runningDot, height: DockTheme.runningDot)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering && !reduceMotion ? DockTheme.hoverScale : 1)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Show in Finder") { DockActions.showInFinder(path) }
            if feature.isEditing {
                Button("Remove") { feature.remove(itemID) }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: hovering)
    }

    private static func isRunning(_ path: String) -> Bool {
        guard let id = Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }
}

struct DockFolderIcon: View {
    var path: String
    var side: CGFloat
    var itemID: UUID
    @ObservedObject var feature: DockFeature

    var body: some View {
        Button {
            feature.flyout = feature.flyout == .folder(itemID) ? nil : .folder(itemID)
        } label: {
            ZStack {
                ForEach(Array(children.prefix(3).enumerated()), id: \.offset) { index, url in
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: side * 0.62, height: side * 0.62)
                        .offset(x: CGFloat(index) * 4 - 4, y: CGFloat(2 - index) * 2)
                }
            }
            .frame(width: side + 8, height: side)
        }
        .buttonStyle(.plain)
        .popover(isPresented: folderPresented) {
            DockFolderFlyout(path: path)
        }
    }

    private var folderPresented: Binding<Bool> {
        Binding(
            get: { feature.flyout == .folder(itemID) },
            set: { feature.flyout = $0 ? .folder(itemID) : nil }
        )
    }

    private var children: [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
    }
}

struct DockFolderFlyout: View {
    var path: String

    private var children: [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 4), spacing: 8) {
            ForEach(children.prefix(16), id: \.path) { url in
                Button {
                    if url.pathExtension == "app" {
                        DockActions.openApp(url.path)
                    } else {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
    }
}

struct DockFileRow: View {
    var path: String
    private var exists: Bool { FileManager.default.fileExists(atPath: path) }

    var body: some View {
        Button { NSWorkspace.shared.open(URL(fileURLWithPath: path)) } label: {
            HStack(spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .frame(width: 28, height: 28)
                Text(URL(fileURLWithPath: path).lastPathComponent)
                    .font(.system(size: DockTheme.caption))
                    .foregroundStyle(.white)
                    .strikethrough(!exists)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .buttonStyle(.plain)
        .frame(width: DockTheme.plateRegular, alignment: .leading)
    }
}

struct DockBookmarkRow: View {
    var title: String
    var url: String

    var body: some View {
        Button {
            if let url = URL(string: url) { NSWorkspace.shared.open(url) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .medium))
                Text(title)
                    .font(.system(size: DockTheme.title, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .frame(width: DockTheme.plateRegular, alignment: .leading)
    }
}
