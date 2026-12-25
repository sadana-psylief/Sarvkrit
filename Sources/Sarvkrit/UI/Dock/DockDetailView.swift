import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockDetailView: View {
    @EnvironmentObject private var app: AppState
    @ObservedObject var feature: DockFeature
    @ObservedObject var store: DockStore
    @ObservedObject var accounts: DockAccountStore
    @State private var rename = ""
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
            Section("Show the Dock") {
                Toggle("Show the Dock", isOn: app.binding(for: feature))
                Toggle("Show automatically", isOn: autoHide)
                DockShortcutRecorder(
                    label: DockShortcutDisplay.string(
                        keyCode: store.document.keyCode,
                        carbonModifiers: store.document.carbonModifiers
                    )
                ) { keyCode, modifiers in
                    feature.setShortcut(keyCode: keyCode, modifiers: modifiers)
                }
            }
            Section("Profile") {
                Picker("Profile", selection: profileBinding) {
                    ForEach(store.document.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                TextField("Name", text: $rename)
                    .onSubmit { feature.renameActive(rename) }
                HStack {
                    Button("New") { feature.newProfile(named: "Profile") }
                    Button("Duplicate") { feature.duplicateActive() }
                    Button("Delete") { _ = feature.deleteActive() }
                        .disabled(store.document.profiles.count < 2)
                }
            }
            Section("Layout") {
                Picker("Edge", selection: edge) {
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
                Toggle("Stack to two rows", isOn: stack)
            }
            Section("Appearance") {
                Picker("Shape", selection: corner) {
                    ForEach(DockCornerStyle.allCases) { style in Text(style.title).tag(style) }
                }
                Toggle("Tint", isOn: tintOn)
                if profile.tintHue != nil {
                    Slider(value: tint, in: 0...1)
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
            Section("Widgets") {
                DockLibraryView(feature: feature) {}
                    .frame(height: 360)
                    .listRowInsets(EdgeInsets())
            }
            Section("Accounts") {
                ForEach(DockService.allCases) { service in
                    accountRow(service)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { rename = profile.name }
        .onChange(of: profile.id) { _, _ in rename = profile.name }
    }

    private func accountRow(_ service: DockService) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(service.title).font(.headline)
            if accounts.hasToken(for: service) {
                Text("Saved").foregroundStyle(.secondary)
            } else {
                SecureField(service.tokenLabel, text: draft(service))
            }
            if service.needsShopDomain {
                TextField("Shop domain", text: shopDraft(service))
            }
            if service.needsSiteID {
                TextField("Site id", text: siteDraft(service))
            }
            HStack {
                Button("Save") { save(service) }
                Button("Test") { feature.testAccount(service) }
                Button("Remove") { feature.accounts.remove(service) }
                    .disabled(!accounts.hasToken(for: service))
            }
            if let status = feature.accountStatus[service] {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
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
    }

    private func draft(_ service: DockService) -> Binding<String> {
        Binding(get: { tokenDrafts[service] ?? "" }, set: { tokenDrafts[service] = $0 })
    }

    private func shopDraft(_ service: DockService) -> Binding<String> {
        Binding(get: { shopDrafts[service] ?? "" }, set: { shopDrafts[service] = $0 })
    }

    private func siteDraft(_ service: DockService) -> Binding<String> {
        Binding(get: { siteDrafts[service] ?? "" }, set: { siteDrafts[service] = $0 })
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
        Binding(get: { profile.autoHide }, set: { newValue in feature.store.updateActive { $0.autoHide = newValue } })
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
            set: { value in feature.store.updateActive { $0.namedDisplayID = value; $0.display = .named } }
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

struct DockShortcutRecorder: View {
    var label: String
    var onRecord: (UInt32, UInt32) -> Void
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button(recording ? "Type a shortcut" : label) { toggle() }
            .onDisappear { stop() }
    }

    private func toggle() {
        if recording { stop() } else { start() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let carbon = DockShortcutDisplay.carbon(from: event.modifierFlags)
            guard carbon != 0 else { return nil }
            onRecord(UInt32(event.keyCode), carbon)
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
