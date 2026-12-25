import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockDetailView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore
    @ObservedObject var accounts: DockAccountStore
    @State private var rename = ""
    @State private var isDeleting = false
    @State private var tokenDrafts: [DockService: String] = [:]
    @State private var shopDrafts: [DockService: String] = [:]
    @State private var siteDrafts: [DockService: String] = [:]

    init(feature: DockFeature) {
        self.feature = feature
        self.store = feature.store
        self.accounts = feature.accounts
    }

    private var profile: DockProfile { store.document.activeProfile }

    var body: some View {
        Form {
            Section {
                Toggle("Dock", isOn: app.binding(for: feature))
                Toggle("Hide when I'm not using it", isOn: autoHide)
                LabeledContent("Show or hide") {
                    ShortcutRecorderView(
                        action: DockShortcutAction.toggle, current: store.document.shortcut, existing: [:],
                        // Delete puts the default back, so there is always a way to reach a hidden Dock.
                        onRecord: { feature.setShortcut($0 ?? DockDocument.defaultShortcut) },
                        onRecordingChanged: { _ in })
                }
                Button("Add and Arrange Widgets…") {
                    feature.beginEditing()
                    DockController.shared.showLibrary()
                }
                .disabled(!app.isEnabled(feature))
            } footer: {
                footer(feature.details)
            }

            Section("Profile") {
                Picker("Use", selection: profileBinding) {
                    ForEach(store.document.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                TextField("Name", text: $rename)
                    .onSubmit(applyName)
                HStack {
                    Button("New") { feature.newProfile(named: "Profile \(store.document.profiles.count + 1)") }
                    Button("Duplicate") { feature.duplicateActive() }
                    Spacer()
                    Button("Delete…", role: .destructive) { isDeleting = true }
                        .disabled(store.document.profiles.count < 2)
                }
            }
            Section("Layout") {
                Picker("Side of the screen", selection: edge) {
                    ForEach(DockEdge.allCases) { edge in Text(edge.title).tag(edge) }
                }
                Picker("Size", selection: size) {
                    ForEach(DockSize.allCases) { size in Text(size.title).tag(size) }
                }
                Picker("Display", selection: display) {
                    ForEach(DockDisplayChoice.allCases) { choice in Text(choice.title).tag(choice) }
                }
                if profile.display == .named {
                    Picker("Screen", selection: namedScreen) {
                        ForEach(DockScreens.labeled(), id: \.id) { screen in
                            Text(screen.name).tag(screen.id)
                        }
                    }
                }
                Picker("Position", selection: above) {
                    Text("Above windows").tag(true)
                    Text("On the desktop").tag(false)
                }
                Toggle("Use two rows when it gets long", isOn: stack)
            }
            Section("Appearance") {
                Picker("Shape", selection: corner) {
                    ForEach(DockCornerStyle.allCases) { style in Text(style.title).tag(style) }
                }
                Toggle("Tint", isOn: tintOn)
                if profile.tintHue != nil {
                    Slider(value: tint, in: 0...1) { Text("Colour") }
                }
                Picker("Wallpaper", selection: wallpaperKind) {
                    Text("None").tag("none")
                    ForEach(DockGradient.allCases) { gradient in
                        Text(gradient.title).tag(gradient.rawValue)
                    }
                    Text("Picture").tag("image")
                }
                if wallpaperKind.wrappedValue == "image" {
                    Button("Choose a picture") { choosePicture() }
                }
                Toggle("Show names under icons", isOn: names)
            }
            Section {
                ForEach(DockService.allCases) { service in
                    DisclosureGroup {
                        accountFields(service)
                    } label: {
                        LabeledContent(service.title, value: accounts.hasToken(for: service) ? "Connected" : "")
                    }
                }
            } header: {
                Text("Accounts")
            } footer: {
                footer("""
                    Only for the widgets that need one. A key is kept in your Mac's Keychain and sent to \
                    that service alone, while its widget is on the Dock. It is never in a settings backup.
                    """)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete the profile “\(profile.name)”?", isPresented: $isDeleting) {
            Button("Delete", role: .destructive) { feature.deleteActive() }
        } message: {
            Text("Its widgets and their notes go with it. This can't be undone.")
        }
        .onAppear { rename = profile.name }
        .onChange(of: profile.id) { _, _ in rename = profile.name }
    }

    private func footer(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func applyName() {
        let name = rename.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { rename = profile.name } else { feature.renameActive(name) }
    }

    @ViewBuilder
    private func accountFields(_ service: DockService) -> some View {
        SecureField(service.tokenLabel, text: draft(service),
                    prompt: Text(accounts.hasToken(for: service) ? "Saved. Type to replace it" : "Paste it here"))
        if service.needsShopDomain {
            TextField("Shop address", text: shopDraft(service), prompt: Text("your-shop.myshopify.com"))
        }
        if service.needsSiteID {
            TextField("Site", text: siteDraft(service), prompt: Text("example.com"))
        }
        HStack {
            Button("Save") { save(service) }
            Button("Test") { feature.testAccount(service) }
                .disabled(!accounts.hasToken(for: service) || !app.isEnabled(feature))
            if let status = feature.accountStatus[service] {
                Text(status).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Remove", role: .destructive) { feature.accounts.remove(service) }
                .disabled(!accounts.hasToken(for: service))
        }
    }

    private func save(_ service: DockService) {
        let token = tokenDrafts[service] ?? ""
        guard !token.isEmpty || accounts.hasToken(for: service) else { return }
        let existing = accounts.credential(for: service)
        let credential = DockCredential(
            token: token.isEmpty ? (existing?.token ?? "") : token,
            shopDomain: shopDrafts[service] ?? existing?.shopDomain,
            siteID: siteDrafts[service] ?? existing?.siteID
        )
        accounts.save(credential, for: service)
        tokenDrafts[service] = ""
        feature.accountStatus[service] = nil
        feature.refresh()
    }

    private func draft(_ service: DockService) -> Binding<String> {
        Binding(get: { tokenDrafts[service] ?? "" }, set: { tokenDrafts[service] = $0 })
    }

    private func shopDraft(_ service: DockService) -> Binding<String> {
        Binding(get: { shopDrafts[service] ?? accounts.credential(for: service)?.shopDomain ?? "" }, set: { shopDrafts[service] = $0 })
    }

    private func siteDraft(_ service: DockService) -> Binding<String> {
        Binding(get: { siteDrafts[service] ?? accounts.credential(for: service)?.siteID ?? "" }, set: { siteDrafts[service] = $0 })
    }

    private func choosePicture() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = UUID().uuidString + "." + (url.pathExtension.isEmpty ? "png" : url.pathExtension)
        let destination = feature.store.wallpaperDirectory.appendingPathComponent(name)
        try? FileManager.default.copyItem(at: url, to: destination)
        feature.store.updateActive { $0.wallpaper = .image(name) }
    }

    private var profileBinding: Binding<UUID> {
        Binding(get: { store.document.activeProfileID }, set: { feature.selectProfile($0) })
    }
    private var autoHide: Binding<Bool> {
        Binding(get: { profile.autoHide }, set: { newValue in
            feature.store.updateActive { $0.autoHide = newValue }
            feature.setCollapsed(newValue)
        })
    }
    private var edge: Binding<DockEdge> {
        Binding(get: { profile.edge }, set: { edge in feature.setEdge(edge) })
    }
    private var size: Binding<DockSize> {
        Binding(get: { profile.size }, set: { size in feature.store.updateActive { $0.size = size }; feature.relayout?() })
    }
    private var display: Binding<DockDisplayChoice> {
        Binding(get: { profile.display }, set: { value in feature.store.updateActive { $0.display = value }; feature.relayout?() })
    }
    private var namedScreen: Binding<String> {
        Binding(
            get: { profile.namedDisplayID ?? "" },
            set: { value in
                feature.store.updateActive { $0.namedDisplayID = value; $0.display = .named }
                feature.relayout?()
            }
        )
    }
    private var above: Binding<Bool> {
        Binding(get: { profile.aboveWindows }, set: { value in feature.store.updateActive { $0.aboveWindows = value }; feature.relayout?() })
    }
    private var stack: Binding<Bool> {
        Binding(get: { profile.stackRows }, set: { value in feature.store.updateActive { $0.stackRows = value }; feature.relayout?() })
    }
    private var corner: Binding<DockCornerStyle> {
        Binding(get: { profile.corner }, set: { value in feature.store.updateActive { $0.corner = value } })
    }
    private var names: Binding<Bool> {
        Binding(get: { profile.showNames }, set: { value in feature.store.updateActive { $0.showNames = value }; feature.relayout?() })
    }
    private var tintOn: Binding<Bool> {
        Binding(
            get: { profile.tintHue != nil },
            set: { on in feature.store.updateActive { $0.tintHue = on ? ($0.tintHue ?? 0.6) : nil } }
        )
    }
    private var tint: Binding<Double> {
        Binding(
            get: { profile.tintHue ?? 0.6 },
            set: { value in feature.store.updateActive { $0.tintHue = value } }
        )
    }
    private var wallpaperKind: Binding<String> {
        Binding(
            get: {
                switch profile.wallpaper {
                case .none: return "none"
                case .gradient(let gradient): return gradient.rawValue
                case .image: return "image"
                }
            },
            set: { value in
                feature.store.updateActive { profile in
                    if value == "none" { profile.wallpaper = .none }
                    else if value == "image" { profile.wallpaper = .image("") }
                    else if let gradient = DockGradient(rawValue: value) { profile.wallpaper = .gradient(gradient) }
                }
            }
        )
    }
}
