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
                .frame(height: DockLayout.itemHeight(item, size: size))
            if showNames, case .app(let path) = item.kind {
                Text(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                    .font(.system(size: Theme.Typography.caption))
                    .foregroundStyle(Theme.Palette.inkQuiet)
                    .lineLimit(1)
                    .frame(width: size.icon + 8)
            }
        }
        .accessibilityLabel(item.kind.spokenName)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                .strokeBorder(feature.selectedItemID == item.id ? Theme.Palette.live : .clear, lineWidth: 2)
        )
    }

    @ViewBuilder
    private var bodyContent: some View {
        switch item.kind {
        case .separator:
            DockDivider(isUpright: feature.store.document.activeProfile.edge.isVertical)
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

struct DockDivider: View {
    let isUpright: Bool

    var body: some View {
        Rectangle()
            .fill(Theme.Palette.hairline)
            .frame(width: isUpright ? nil : DockMetrics.separatorBreadth, height: isUpright ? DockMetrics.separatorBreadth : nil)
            .padding(isUpright ? .vertical : .horizontal, DockMetrics.separatorMargin)
            .accessibilityHidden(true)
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
                    .fill(running ? Theme.Palette.live : .clear)
                    .frame(width: DockMetrics.runningDot, height: DockMetrics.runningDot)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering && !reduceMotion ? DockMetrics.hoverScale : 1)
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

    private static let limit = 12

    private var children: [URL] {
        let found = (try? FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        let children = children
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            if children.isEmpty { DockCaption(text: "Nothing in here") }
            ForEach(children.prefix(Self.limit), id: \.path) { url in
                Button {
                    if url.pathExtension == "app" { DockActions.openApp(url.path) } else { NSWorkspace.shared.open(url) }
                } label: {
                    HStack(spacing: Theme.Space.sm) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .frame(width: Theme.Space.xl, height: Theme.Space.xl)
                        Text(url.deletingPathExtension().lastPathComponent).lineLimit(1).truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
            }
            Button(children.count > Self.limit ? "\(children.count - Self.limit) more in Finder" : "Open in Finder") {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            .foregroundStyle(Theme.Palette.inkQuiet)
        }
        .dockFlyout(width: 260)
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
                    .font(.system(size: Theme.Typography.caption))
                    .foregroundStyle(Theme.Palette.ink)
                    .strikethrough(!exists)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .buttonStyle(.plain)
        .frame(width: DockMetrics.plateRegular, alignment: .leading)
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
                    .font(.system(size: Theme.Typography.title))
                Text(title)
                    .font(.system(size: Theme.Typography.title))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.Palette.ink)
        }
        .buttonStyle(.plain)
        .frame(width: DockMetrics.plateRegular, alignment: .leading)
    }
}
