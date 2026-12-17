import AppIntents
import AppKit
import Foundation

/// One of your quick links, as Spotlight and Shortcuts see it.
struct QuickLinkEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Quick Link"
    static var defaultQuery = QuickLinkQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ link: QuickLink) {
        id = link.id
        name = link.name.isEmpty ? "Untitled" : link.name
    }
}

struct QuickLinkQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [QuickLinkEntity] {
        QuickLinksStore.shared.links.filter { identifiers.contains($0.id) }.map(QuickLinkEntity.init)
    }

    func suggestedEntities() async throws -> [QuickLinkEntity] {
        QuickLinksStore.shared.links.map(QuickLinkEntity.init)
    }
}

/// "Open Linear" → type 123 → the issue opens in the default browser.
struct OpenQuickLinkIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Quick Link"
    static var description = IntentDescription("Opens an issue or pull request by its number.")
    static var openAppWhenRun = false

    @Parameter(title: "Link")
    var link: QuickLinkEntity

    @Parameter(title: "Number", requestValueDialog: "Which number?")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$text) in \(\.$link)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let feature = AppState.shared.feature(withID: QuickLinksFeature.featureID),
              AppState.shared.isEnabled(feature) else {
            throw QuickLinkIntentError.message("Quick Links is turned off in Sarvkrit.")
        }
        guard let saved = QuickLinksStore.shared.link(withID: link.id) else {
            throw QuickLinkIntentError.message("That link no longer exists in Sarvkrit.")
        }
        switch QuickLinkDetector.bestURL(in: text, link: saved) {
        case .success(let url):
            NSWorkspace.shared.open(url)
            return .result()
        case .failure(let failure):
            throw QuickLinkIntentError.message(failure.message)
        }
    }
}

enum QuickLinkIntentError: Error, CustomLocalizedStringResourceConvertible {
    case message(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .message(let text): return "\(text)"
        }
    }
}

/// One Spotlight action per link: "Open Linear", "Open GitHub".
struct QuickLinksShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenQuickLinkIntent(),
            phrases: ["Open \(\.$link) in \(.applicationName)"],
            shortTitle: "Open Quick Link",
            systemImageName: "link")
    }

    /// Tells the system the list of links changed, so Spotlight shows the new names.
    static func refresh() {
        updateAppShortcutParameters()
    }
}
