import Foundation

/// One service you can jump to by number: a name, a link pattern, and the project to assume.
///
/// Nothing here knows about Linear, GitHub or Jira. The pattern carries the service:
/// `https://linear.app/acme/issue/{project}-{id}` or
/// `https://github.com/acme/{project}/issues/{id}`.
struct QuickLink: Codable, Hashable, Identifiable {
    var id = UUID()
    /// Shown in Spotlight and Shortcuts, as in "Open Linear".
    var name: String
    /// A web address with `{id}`, and optionally `{project}`, to fill in.
    var pattern: String
    /// Used when what you type has no project of its own: `123` becomes `APP-123`.
    var defaultProject: String = ""
}

/// Turns what you typed into the address to open. Pure, so every rule is a test case.
enum QuickLinkResolver {

    enum Failure: Error, Equatable {
        case emptyInput
        case missingIDPlaceholder
        case notAWebAddress
        case noProject

        var message: String {
            switch self {
            case .emptyInput: return "Type a number or a key, such as 123 or ABC-123."
            case .missingIDPlaceholder: return "The link pattern needs {id} where the number goes."
            case .notAWebAddress: return "The link pattern must start with https:// or http://."
            case .noProject: return "Type the project too, such as ABC-123, or set a default project."
            }
        }
    }

    static let idPlaceholder = "{id}"
    static let projectPlaceholder = "{project}"

    /// `APP-123`, `repo#42`, `123`, `#42` — or, when the pattern has no `{project}`, any text at
    /// all, so a search address works for services that have no numbers.
    static func url(for input: String, link: QuickLink) -> Result<URL, Failure> {
        let pattern = link.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pattern.contains(idPlaceholder) else { return .failure(.missingIDPlaceholder) }
        let lower = pattern.lowercased()
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://") else {
            return .failure(.notAWebAddress)
        }

        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard !text.isEmpty else { return .failure(.emptyInput) }

        var project = link.defaultProject.trimmingCharacters(in: .whitespacesAndNewlines)
        var id = text
        if pattern.contains(projectPlaceholder), let split = splitProject(text) {
            (project, id) = split
        }
        if pattern.contains(projectPlaceholder), project.isEmpty { return .failure(.noProject) }

        let filled = pattern
            .replacingOccurrences(of: projectPlaceholder, with: encode(project))
            .replacingOccurrences(of: idPlaceholder, with: encode(id))
        guard let url = URL(string: filled), url.host != nil else {
            return .failure(.notAWebAddress)
        }
        return .success(url)
    }

    /// `APP-123` → (`APP`, `123`); `my-repo#42` → (`my-repo`, `42`). The number is always the
    /// digits after the *last* separator, so a project may itself contain `-`.
    static func splitProject(_ text: String) -> (project: String, id: String)? {
        guard let separator = text.lastIndex(where: { $0 == "-" || $0 == "#" }) else { return nil }
        let project = String(text[..<separator])
        let id = String(text[text.index(after: separator)...])
        guard !project.isEmpty, !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return (project, id)
    }

    /// Safe inside a path or a query: letters, digits and `-._~` stay, everything else is escaped.
    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
