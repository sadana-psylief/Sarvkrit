import Foundation

/// Decides what the notch shows. One thing at a time, so it never needs reading, only noticing.
enum NotchPriority {

    /// Everything that could want the notch, on one display, at one moment.
    struct Situation: Equatable {
        var recording: Recording?
        var keepAwake: KeepAwake?
        var message: Message?
        /// Something is being dragged that the shelf could hold.
        var drag: Drag?
        /// What pointing at it offers when nothing is running.
        var actions: [NotchAction] = []
        /// The pointer has rested on it long enough to mean it.
        var isHovered = false
    }

    enum Drag: Equatable {
        case elsewhere
        case overTheNotch
    }

    struct Recording: Equatable {
        var isPaused = false
        var hasDroppedFrames = false
        /// Just started. The controls show themselves once, so it is clear where they went.
        var isFresh = false
        /// False when the recording pill has the buttons instead. Then this is only a line, and does
        /// not open: two sets of the same buttons would raise the question of which one is real.
        var hasControls = true
    }

    struct KeepAwake: Equatable {
        /// Nil when it runs until it is switched off, which leaves nothing to count down.
        var countdown: Countdown?
    }

    struct Countdown: Equatable {
        var endsAt: Date
        var total: TimeInterval

        /// How much is left, from 1 down to 0.
        func fraction(at now: Date) -> Double {
            guard total > 0 else { return 0 }
            return min(1, max(0, endsAt.timeIntervalSince(now) / total))
        }

        /// How often the line needs redrawing to look continuous: once for each half point it moves,
        /// and never more than once a second.
        func tick(along length: Double) -> TimeInterval {
            max(1, total / max(1, length * 2))
        }
    }

    struct Message: Equatable {
        var text: String
        var symbolName: String
        var isWarning = false

        /// Long enough to read. Most are three words, but an error can be two sentences.
        var duration: TimeInterval {
            // A warning arrives while you are looking at something else.
            min(6, (isWarning ? 4 : 1.8) + 0.05 * Double(max(0, text.count - 24)))
        }
    }

    /// The line around the notch.
    enum Line: Equatable {
        case recording(isPaused: Bool)
        case countdown(Countdown)
        /// Faint while the drag is elsewhere, to say that here is a place to let go.
        case drop(isOver: Bool)
        case warning
    }

    /// What the opened part says.
    enum Ledge: Equatable {
        case recording
        /// With the actions below it, or a Mac kept awake all day would have no way to reach them.
        case keepAwake(Countdown?, [NotchAction])
        case actions([NotchAction])
        case drop
        case message(Message)

        /// A message is only for reading, so clicks go through it to the window underneath.
        var takesClicks: Bool {
            if case .message = self { return false }
            return true
        }
    }

    struct Presentation: Equatable {
        var line: Line?
        var ledge: Ledge?

        static let nothing = Presentation()
    }

    static func presentation(for situation: Situation) -> Presentation {
        Presentation(line: line(for: situation), ledge: ledge(for: situation))
    }

    private static func line(for situation: Situation) -> Line? {
        if situation.drag == .overTheNotch { return .drop(isOver: true) }
        if let recording = situation.recording { return .recording(isPaused: recording.isPaused) }
        if situation.drag == .elsewhere { return .drop(isOver: false) }
        if situation.message?.isWarning == true { return .warning }
        return situation.keepAwake?.countdown.map(Line.countdown)
    }

    private static func ledge(for situation: Situation) -> Ledge? {
        if situation.drag == .overTheNotch { return .drop }
        // Hovering wins over a message: the pointer is probably on its way to Stop, and a message
        // sliding in front of it would take the click.
        if situation.isHovered, let live = live(in: situation) { return live }
        if let message = situation.message { return .message(message) }
        guard let recording = situation.recording, recording.hasControls else { return nil }
        // The same three reasons the recording pill comes back to full strength in `HUDDimming`.
        return recording.isFresh || recording.isPaused || recording.hasDroppedFrames ? .recording : nil
    }

    private static func live(in situation: Situation) -> Ledge? {
        if let recording = situation.recording { return recording.hasControls ? .recording : nil }
        if let keepAwake = situation.keepAwake {
            return .keepAwake(keepAwake.countdown, situation.actions)
        }
        return situation.actions.isEmpty ? nil : .actions(situation.actions)
    }

    /// Whether there is anything to find by pointing at the notch, even with no line drawn.
    static func respondsToHover(_ situation: Situation) -> Bool {
        live(in: situation) != nil
    }

    /// Whether it may appear over a full-screen app.
    ///
    /// Keep Awake may not: somebody watching a film asked for the whole screen. A recording, a message
    /// and a drag all belong to something the user is doing right now.
    static func appearsOverFullScreen(_ situation: Situation) -> Bool {
        situation.recording != nil || situation.message != nil || situation.drag != nil
    }

    static func timeLeft(_ seconds: TimeInterval) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded(.up))
        if minutes < 1 { return "Ending now" }
        if minutes < 60 { return "\(minutes) min left" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h left" : "\(minutes / 60) h \(rest) min left"
    }
}
