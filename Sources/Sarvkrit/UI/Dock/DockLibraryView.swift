import SwiftUI

struct DockLibraryView: View {
    @ObservedObject var feature: DockFeature
    var onClose: () -> Void
    @State private var query = ""
    @State private var group: DockLibraryGroup = .apps

    var body: some View {
        HStack(spacing: 0) {
            List(DockLibraryGroup.allCases, selection: $group) { item in
                Text(item.title).tag(item)
            }
            .frame(width: DockTheme.librarySidebar)
            VStack(alignment: .leading, spacing: 12) {
                TextField("Search widgets", text: $query)
                    .textFieldStyle(.roundedBorder)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                        ForEach(kinds) { kind in
                            Button {
                                feature.addWidget(kind)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Image(systemName: kind.symbolName)
                                        .font(.system(size: 16, weight: .medium))
                                    Text(kind.title)
                                        .font(.system(size: Theme.Typography.title, weight: .semibold))
                                        .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                                .padding(10)
                                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Button("Add separator") { feature.addSeparator() }
                    Spacer()
                    Button("Done") {
                        feature.endEditing()
                        onClose()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: DockTheme.libraryWidth, height: DockTheme.libraryHeight)
    }

    private var kinds: [DockWidgetKind] {
        DockWidgetKind.allCases.filter { kind in
            kind != .editDock && kind.libraryGroup == group &&
                (query.isEmpty || kind.title.localizedCaseInsensitiveContains(query))
        }
    }
}

struct DockTrayView: View {
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore

    init(feature: DockFeature) {
        self.feature = feature
        self.store = feature.store
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(store.document.activeProfile.name)
                .font(.system(size: Theme.Typography.title, weight: .semibold))
            HStack {
                Button("Edit Dock") {
                    feature.beginEditing()
                    DockController.shared.show()
                    DockController.shared.toggleLibrary()
                }
                Button("Hide") { feature.hideDock?() }
            }
            .buttonStyle(.plain)
            Picker("Profile", selection: profileBinding) {
                ForEach(store.document.profiles) { profile in
                    Text(profile.name).tag(profile.id)
                }
            }
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var profileBinding: Binding<UUID> {
        Binding(
            get: { store.document.activeProfileID },
            set: { feature.selectProfile($0) }
        )
    }
}
