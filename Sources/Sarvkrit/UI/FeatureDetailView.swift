import SwiftUI

/// Written once, renders any `Feature`. Adding a feature never touches this file.
///
/// Deliberately observes nothing. An `@EnvironmentObject` here would re-run this body on every change to
/// `AppState`, a switch in the menu panel included, and rebuild whichever page was open. The header and
/// the generic page each observe what they need.
struct FeatureDetailView: View {
    let feature: any Feature

    var body: some View {
        VStack(spacing: 0) {
            FeatureHeader(feature: feature)
            // A feature may substitute its own page when the generic one can't express it: a rules
            // editor, say. Most return nil and get the generic one for free.
            if let custom = feature.makeDetailView() { custom } else { GenericFeatureDetailView(feature: feature) }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Palette.paper)
        // `makeDetailView` hands back a fresh `AnyView` each call, which erases the view's static type.
        // Keying on the feature gives SwiftUI something stable to match on.
        .id(feature.id)
        .navigationTitle(feature.title)
    }
}

/// The same top for every page: what it is, in one line, and what it looks like where there is
/// something to see.
private struct FeatureHeader: View {
    let feature: any Feature
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.lg) {
            HStack(spacing: Theme.Space.md) {
                Image(systemName: feature.symbolName)
                    .font(.system(size: Theme.Typography.stat))
                    .foregroundStyle(app.isEnabled(feature) && !app.isBlocked(feature)
                                     ? Theme.Palette.live : Theme.Palette.inkQuiet)
                    .frame(width: Theme.Size.iconTile)
                    .standardMotion(value: app.isEnabled(feature))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.title)
                        .font(.system(size: Theme.Typography.stat, weight: .semibold))
                        .foregroundStyle(Theme.Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(feature.summary)
                        .font(.system(size: Theme.Typography.body))
                        .foregroundStyle(Theme.Palette.inkQuiet)
                }
            }
            if let preview = feature.makePreview() { preview }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.xl)
        .padding(.top, Theme.Space.lg)
    }
}

/// Title, toggle, prose and permission status — everything a feature needs when it has no special
/// controls of its own.
private struct GenericFeatureDetailView: View {
    @EnvironmentObject private var app: AppState
    let feature: any Feature

    var body: some View {
        Form {
            Section {
                Toggle("Enable", isOn: app.binding(for: feature))
                    .disabled(app.isBlocked(feature))
            } footer: {
                if app.isBlocked(feature) {
                    Text(app.blockingRequirement(for: feature).map {
                        "Grant \($0.title) below to turn this on."
                    } ?? "Grant the permission below to turn this on.")
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.alert)
                }
            }

            Section("How it works") {
                Text(feature.details)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let hint = feature.shortcutHint {
                    LabeledContent("Try it") {
                        Text(hint).font(.callout.monospaced())
                    }
                }
            }

            // Driven by `requirements`, not by a hardcoded Accessibility check. A feature that
            // needs Screen Recording used to render here as "Accessibility access: Not granted",
            // which is worse than saying nothing — it sends the user to the wrong settings pane.
            // Only queryable grants appear: one we cannot ask about has no honest answer to show.
            let shown = feature.requirements.filter(\.isQueryable).sorted { $0.sortOrder < $1.sortOrder }
            if !shown.isEmpty {
                Section("Requirements") {
                    ForEach(shown, id: \.self) { requirement in
                        let granted = app.permissions.isGranted(requirement)
                        LabeledContent(requirement.title) {
                            HStack(spacing: Theme.Space.sm) {
                                Image(systemName: granted ? "checkmark" : "exclamationmark.circle.fill")
                                    .foregroundStyle(granted ? Theme.Palette.inkQuiet : Theme.Palette.alert)
                                    .accessibilityHidden(true)
                                Text(granted ? "Granted" : "Not granted")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !granted {
                            Button(requirement.isRequestable
                                   ? "Allow \(requirement.title)…" : "Open System Settings") {
                                app.permissions.request(requirement)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}
