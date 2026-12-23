import Foundation

/// One saved prompt: what to do to the selected text, and the shortcut that does it.
struct AIPrompt: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// What to do, in plain words: "Fix grammar and spelling…".
    var instruction: String
    var shortcut: WindowShortcut?

    /// The one that ships: ⌃⌥P.
    static let proofread = AIPrompt(
        name: "Proofread",
        instruction: "Fix grammar and spelling. Keep my meaning, tone and language. Change nothing else.",
        shortcut: WindowShortcut(keyCode: 35, modifiers: [.maskControl, .maskAlternate]))   // P

    /// Ready-made prompts you can add with one click. No shortcuts, so none takes a key you
    /// already use; you give them one.
    static let readyMade: [AIPrompt] = [
        AIPrompt(name: "Make Shorter",
                 instruction: "Make this shorter and clearer. Keep the meaning and the tone.",
                 shortcut: nil),
        AIPrompt(name: "Simple English",
                 instruction: "Rewrite this in plain, simple English with short sentences.",
                 shortcut: nil),
        AIPrompt(name: "More Professional",
                 instruction: "Rewrite this in a polite, professional tone. Keep the meaning.",
                 shortcut: nil),
        AIPrompt(name: "More Friendly",
                 instruction: "Rewrite this in a warm, friendly tone. Keep the meaning.",
                 shortcut: nil),
        AIPrompt(name: "Translate to English",
                 instruction: "Translate this into natural English.",
                 shortcut: nil),
        AIPrompt(name: "Bullet Points",
                 instruction: "Turn this into a short bulleted list of the key points.",
                 shortcut: nil),
    ]

    /// A copy to add to your list: its own id, so adding it twice gives two prompts.
    func copyToAdd() -> AIPrompt {
        AIPrompt(name: name, instruction: instruction, shortcut: shortcut)
    }
}

/// The pure parts of running a prompt on a selection.
enum AIPromptText {
    /// Wraps an instruction so the answer is only the new text — nothing that would end up
    /// pasted into the user's document.
    static func systemPrompt(for instruction: String) -> String {
        """
        You rewrite the user's text. Apply this instruction to it:

        \(instruction)

        Reply with only the resulting text. No introduction, no quotes, no notes, no \
        explanation. Keep the text's language unless the instruction says otherwise.
        """
    }

    /// The selection's own leading and trailing spaces and line breaks, put back around the
    /// answer — models trim them, and losing a final newline joins two paragraphs.
    static func keepingEdges(of original: String, around result: String) -> String {
        let leading = original.prefix { $0.isWhitespace }
        let trailing = String(original.reversed().prefix { $0.isWhitespace }.reversed())
        let core = result.trimmingCharacters(in: .whitespacesAndNewlines)
        // All-whitespace selections have nothing to keep twice.
        guard leading.count < original.count else { return core }
        return String(leading) + core + trailing
    }

    /// Some models wrap the whole answer in quotes or a code block anyway.
    static func unwrap(_ result: String, original: String) -> String {
        var text = result.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedOriginal = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalIsFenced = trimmedOriginal.hasPrefix("```") && trimmedOriginal.hasSuffix("```")
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count > 6, !originalIsFenced {
            var lines = text.components(separatedBy: "\n")
            if lines.count >= 2 {
                lines.removeFirst()
                lines.removeLast()
                text = lines.joined(separator: "\n")
            }
        }
        for (open, close) in [("\"", "\""), ("“", "”")] where text.count >= 2 {
            if text.hasPrefix(open), text.hasSuffix(close),
               !(trimmedOriginal.hasPrefix(open) && trimmedOriginal.hasSuffix(close)) {
                text = String(text.dropFirst(open.count).dropLast(close.count))
            }
        }
        return text
    }
}

/// Your saved prompts, in UserDefaults as JSON. Proofread is there until you remove it.
final class AIPromptStore: ObservableObject {
    static let shared = AIPromptStore()

    private static let key = "ai.prompts"
    private let defaults: UserDefaults

    @Published var prompts: [AIPrompt] {
        didSet {
            guard prompts != oldValue, let data = try? JSONEncoder().encode(prompts) else { return }
            defaults.set(data, forKey: Self.key)
            onChange?()
        }
    }

    /// Re-registers the shortcuts after any change.
    var onChange: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.prompts = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([AIPrompt].self, from: $0) }
            ?? [.proofread]
    }
}

/// A prompt's shortcut, as an owner the shared recorder understands.
struct AIPromptShortcut: ShortcutOwner {
    let promptID: UUID
    let name: String
    var shortcutTitle: String { name.isEmpty ? "a saved prompt" : name }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.promptID == rhs.promptID }
    func hash(into hasher: inout Hasher) { hasher.combine(promptID) }
}
