import SwiftUI

/// Everything that can go on the bar, by kind.
struct DockLibraryView: View {
    @ObservedObject var feature: DockFeature
    var onClose: () -> Void
    @State private var query = ""
    @State private var group: DockLibraryGroup = .apps

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.Palette.hairline).frame(width: 1)
            VStack(alignment: .leading, spacing: Theme.Space.md) {
                TextField("Search widgets", text: $query).textFieldStyle(.roundedBorder)
                ScrollView {
                    if kinds.isEmpty {
                        Text("No widget is called that.")
                            .foregroundStyle(Theme.Palette.inkQuiet)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Theme.Space.xl)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.xs), count: 2),
                              spacing: Theme.Space.xs) {
                        ForEach(kinds) { kind in
                            DockLibraryRow(kind: kind, count: count(of: kind)) { feature.addWidget(kind) }
                        }
                    }
                }
                Text("Apps, folders, files and links: drop them on the Dock.")
                    .font(.system(size: Theme.Typography.caption))
                    .foregroundStyle(Theme.Palette.inkQuiet)
                HStack {
                    Button("Add Separator") { feature.addSeparator() }
                    Spacer()
                    Button("Done", action: onClose)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Theme.Space.lg)
            .padding(.top, Self.titleBar)
        }
        .font(.system(size: Theme.Typography.title))
        .foregroundStyle(Theme.Palette.ink)
        .tint(Theme.Palette.live)
        .frame(width: DockMetrics.library.width, height: DockMetrics.library.height)
        .background(Theme.Palette.paper)
        .ignoresSafeArea()
    }

    /// The title bar is see-through, and lies over the top of this.
    private static let titleBar = Theme.Space.lg

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(DockLibraryGroup.allCases) { item in
                let isChosen = item == group && query.isEmpty
                Button {
                    group = item
                    query = ""
                } label: {
                    Text(item.title)
                        .fontWeight(isChosen ? .medium : .regular)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Space.md)
                        .frame(height: Theme.Metrics.menuRowHeight)
                        .overlay(alignment: .leading) {
                            Capsule().fill(isChosen ? Theme.Palette.live : .clear)
                                .frame(width: Theme.Metrics.meterHeight, height: Theme.Space.lg)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Space.lg)
        .padding(.top, Self.titleBar)
        .padding(.horizontal, Theme.Space.sm)
        .frame(width: DockMetrics.librarySidebar)
    }

    /// A search looks through every group. Within one, a widget that exists is reported missing.
    private var kinds: [DockWidgetKind] {
        DockWidgetKind.allCases.filter { kind in
            kind != .editDock && (query.isEmpty ? kind.libraryGroup == group
                                                : kind.title.localizedCaseInsensitiveContains(query))
        }
    }

    private func count(of kind: DockWidgetKind) -> Int {
        feature.store.document.activeProfile.items.filter {
            if case .widget(let widget) = $0.kind { return widget.kind == kind }
            return false
        }.count
    }
}

private struct DockLibraryRow: View {
    let kind: DockWidgetKind
    let count: Int
    let add: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: add) {
            HStack(spacing: Theme.Space.sm) {
                Image(systemName: kind.symbolName)
                    .foregroundStyle(count > 0 ? Theme.Palette.live : Theme.Palette.inkQuiet)
                    .frame(width: Theme.Metrics.iconColumn)
                Text(kind.title).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: count > 0 ? "checkmark" : "plus")
                    .font(.system(size: Theme.Typography.caption))
                    .foregroundStyle(Theme.Palette.inkQuiet)
                    .opacity(count > 0 || isHovering ? 1 : 0)
            }
            .padding(.horizontal, Theme.Space.sm)
            .frame(height: Theme.Metrics.panelRowHeight)
            .background(isHovering ? Theme.Palette.hairline : .clear,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Add \(kind.title)")
        .accessibilityValue(count > 0 ? "On the Dock" : "")
    }
}

/// The Dock's page in the menu panel.
struct DockTrayView: View {
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore

    init(feature: DockFeature) {
        self.feature = feature
        self.store = feature.store
    }

    var body: some View {
        SettingsModule {
            if store.document.profiles.count > 1 {
                ForEach(store.document.profiles) { profile in
                    MenuActionRow(title: profile.name, shortcut: profile.id == store.document.activeProfileID ? "✓" : nil) {
                        feature.selectProfile(profile.id)
                    }
                }
                ModuleSeparator()
            }
            MenuActionRow(title: "Show or Hide", shortcut: store.document.shortcut.displayString) { feature.toggle() }
            MenuActionRow(title: "Edit Dock…") {
                feature.beginEditing()
                DockController.shared.showLibrary()
            }
        }
    }
}
