import Foundation

/// Finds the issues and pull requests in a piece of selected text, and which of your links each
/// one belongs to. Pure, so every rule is a test case.
///
/// The selection is messy — "fixed in APP-1234, see PR #512 (2 days ago)" — so this looks for
/// three shapes and ignores everything else:
///
/// - **A web address** whose site is one of your links' sites: opened as it is.
/// - **A key**, `APP-1234`: goes to the link whose pattern is `…{project}-{id}` and whose default
///   project is `APP`. A key in any other project is only offered, to every key-style link, when
///   nothing else was found.
/// - **A reference**, `#512` or `repo#42`: goes to the links that are not key-style (GitHub).
///
/// A number on its own is only taken when it is *all* that was selected; then every link is
/// offered, because nothing says which service it is. Stray numbers inside a sentence are ignored.
enum QuickLinkDetector {

    struct Match: Equatable {
        let linkName: String
        /// What was found, as shown in the menu: `APP-1234`, `#512`, `github.com/…/pull/512`.
        let label: String
        let url: URL
    }

    /// Long selections are cut: a whole document is not an issue reference.
    static let maxLength = 4_000

    static func matches(in selection: String, links: [QuickLink]) -> [Match] {
        let text = sanitize(selection)
        guard !text.isEmpty else { return [] }

        var found: [(position: Int, match: Match)] = []
        found += addresses(in: text, links: links)
        found += keys(in: text, links: links, knownProjectsOnly: true)
        found += references(in: text, links: links)
        // `UTF-8` and `COVID-19` look like keys too. A key in a project you haven't set up is
        // only offered when nothing better was found.
        if found.isEmpty { found = keys(in: text, links: links, knownProjectsOnly: false) }

        if found.isEmpty, let number = loneNumber(text) {
            found = links.compactMap { link in
                guard let url = try? QuickLinkResolver.url(for: number, link: link).get() else { return nil }
                return (0, Match(linkName: link.name, label: number, url: url))
            }
        }

        // In the order they appear, each address once.
        var seen = Set<URL>()
        return found
            .sorted { $0.position < $1.position }
            .map(\.match)
            .filter { seen.insert($0.url).inserted }
    }

    /// For Spotlight, where the service is already chosen: whatever was typed or pasted, find the
    /// issue in it for that one link. Falls back to the plain rules on the cleaned text, so the
    /// error says what is wrong.
    static func bestURL(in text: String, link: QuickLink) -> Result<URL, QuickLinkResolver.Failure> {
        if let first = matches(in: text, links: [link]).first { return .success(first.url) }
        return QuickLinkResolver.url(for: sanitize(text), link: link)
    }

    // MARK: - Cleaning

    /// One line, no invisible characters, no surrounding punctuation, at most `maxLength`.
    static func sanitize(_ selection: String) -> String {
        let invisible = CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}\u{00AD}")
        let cleaned = String(selection.prefix(maxLength))
            .unicodeScalars
            .filter { !invisible.contains($0) }
            .map { CharacterSet.whitespacesAndNewlines.contains($0) ? " " : String($0) }
            .joined()
        let collapsed = cleaned.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        let edges = CharacterSet.whitespaces.union(.punctuationCharacters).subtracting(CharacterSet(charactersIn: "#"))
        return collapsed.trimmingCharacters(in: edges)
    }

    // MARK: - Shapes

    private static func addresses(in text: String, links: [QuickLink]) -> [(Int, Match)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap { result in
            guard let url = result.url,
                  let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  let host = url.host?.lowercased(),
                  let link = links.first(where: { patternHost($0) == host })
            else { return nil }
            let label = url.host.map { $0 + url.path } ?? url.absoluteString
            return (result.range.location, Match(linkName: link.name, label: label, url: url))
        }
    }

    /// `APP-1234`. Letters first, so `2026-12` and `v1-2`-style noise doesn't count.
    private static func keys(in text: String, links: [QuickLink],
                             knownProjectsOnly: Bool) -> [(Int, Match)] {
        let keyLinks = links.filter(isKeyStyle)
        guard !keyLinks.isEmpty else { return [] }
        return regexMatches(#"(?<![\w/#-])([A-Za-z][A-Za-z0-9]{0,15})-(\d{1,7})(?![\w-])"#, in: text)
            .flatMap { position, groups -> [(Int, Match)] in
                let project = groups[0], id = groups[1], label = "\(project.uppercased())-\(id)"
                let owners = keyLinks.filter {
                    $0.defaultProject.caseInsensitiveCompare(project) == .orderedSame
                }
                if knownProjectsOnly, owners.isEmpty { return [] }
                return (owners.isEmpty ? keyLinks : owners).compactMap { link in
                    guard let url = try? QuickLinkResolver.url(for: label, link: link).get() else { return nil }
                    return (position, Match(linkName: link.name, label: label, url: url))
                }
            }
    }

    /// `#512`, `repo#42`.
    private static func references(in text: String, links: [QuickLink]) -> [(Int, Match)] {
        let refLinks = links.filter { !isKeyStyle($0) }
        guard !refLinks.isEmpty else { return [] }
        return regexMatches(#"(?<![\w/#])([A-Za-z0-9][\w.-]{0,99})?#(\d{1,7})(?!\w)"#, in: text)
            .flatMap { position, groups -> [(Int, Match)] in
                let repo = groups[0], id = groups[1]
                let input = repo.isEmpty ? id : "\(repo)#\(id)"
                return refLinks.compactMap { link in
                    guard let url = try? QuickLinkResolver.url(for: input, link: link).get() else { return nil }
                    return (position, Match(linkName: link.name, label: repo.isEmpty ? "#\(id)" : input, url: url))
                }
            }
    }

    /// `1234`, `#1234` — only when the whole selection is that.
    private static func loneNumber(_ text: String) -> String? {
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard !digits.isEmpty, digits.count <= 7, digits.allSatisfy(\.isASCII), digits.allSatisfy(\.isNumber)
        else { return nil }
        return digits
    }

    // MARK: - Helpers

    /// A pattern like `…/issue/{project}-{id}` names its issues `APP-123`.
    static func isKeyStyle(_ link: QuickLink) -> Bool {
        link.pattern.contains("\(QuickLinkResolver.projectPlaceholder)-\(QuickLinkResolver.idPlaceholder)")
    }

    private static func patternHost(_ link: QuickLink) -> String? {
        let sample = link.pattern
            .replacingOccurrences(of: QuickLinkResolver.projectPlaceholder, with: "p")
            .replacingOccurrences(of: QuickLinkResolver.idPlaceholder, with: "1")
        return URL(string: sample)?.host?.lowercased()
    }

    /// Each match's position and its capture groups (an unmatched group is "").
    private static func regexMatches(_ pattern: String, in text: String) -> [(Int, [String])] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { result in
            let groups = (1..<result.numberOfRanges).map { index -> String in
                guard let groupRange = Range(result.range(at: index), in: text) else { return "" }
                return String(text[groupRange])
            }
            return (result.range.location, groups)
        }
    }
}
