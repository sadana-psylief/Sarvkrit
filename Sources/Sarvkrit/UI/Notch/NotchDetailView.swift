import SwiftUI

struct NotchDetailView: View {
    @ObservedObject var feature: NotchFeature
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            Section {
                Toggle("Notch", isOn: app.binding(for: feature))
            } footer: {
                footer(feature.details)
            }

            Section {
                Toggle("Open when I point at it", isOn: $feature.opensOnHover)
                Toggle("Warn me when my Mac is very hot or out of memory", isOn: $feature.showsWarnings)
            } footer: {
                footer("""
                    Pointing at the notch offers Capture, Record, Shelf and Clipboard, for the ones you \
                    have switched on. Recording and Keep Awake controls always open, whatever you choose \
                    here. With the Shelf on, you can also drop files, text and links on the notch.
                    """)
            }

            Section {
                Toggle("Show volume and brightness here instead", isOn: $feature.showsLevels)
                if feature.showsLevels, !app.permissions.isTrusted {
                    PermissionBanner(requirement: .accessibility) { app.permissions.request(.accessibility) }
                }
            } footer: {
                footer("""
                    Replaces the macOS display when you press the volume or brightness keys. Sarvkrit has \
                    to catch those keys, so this needs Accessibility access. Anything it can't control, \
                    such as a monitor's own speakers, still goes to macOS.
                    """)
            }
        }
        .formStyle(.grouped)
    }

    private func footer(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }
}
