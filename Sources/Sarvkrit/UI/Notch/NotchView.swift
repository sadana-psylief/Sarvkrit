import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    let geometry: NotchGeometry
    @Published private(set) var presentation = NotchPriority.Presentation.nothing
    @Published private(set) var ledgeHeight: CGFloat = 0

    init(geometry: NotchGeometry) { self.geometry = geometry }

    func show(_ presentation: NotchPriority.Presentation, ledgeHeight: CGFloat) {
        self.presentation = presentation
        self.ledgeHeight = ledgeHeight
    }
}

/// The line, and the ledge when it is open, drawn from the top of the display down.
struct NotchView: View {
    @ObservedObject var model: NotchViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NotchBody(height: model.ledgeHeight, ledgeHeight: model.ledgeHeight, presentation: model.presentation,
                  geometry: model.geometry, reduceMotion: reduceMotion)
            .animation(shapeAnimation, value: model.ledgeHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var shapeAnimation: Animation? {
        if reduceMotion { return nil }
        return model.presentation.ledge != nil ? Theme.Motion.rimOpen : Theme.Motion.rimClose
    }
}

/// Everything around the notch, at one moment of a move.
///
/// Animates the height itself rather than leaving each part to animate its own frame. A line or a row
/// that arrives half-way has no frame to start from, so it would appear where the notch is going to be
/// and wait there for it.
private struct NotchBody: View, Animatable {
    /// How far the ledge is down right now.
    var height: CGFloat
    /// How far down it is going.
    let ledgeHeight: CGFloat
    let presentation: NotchPriority.Presentation
    let geometry: NotchGeometry
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    private var cutout: CGSize { geometry.cutout.size }
    private var isEmpty: Bool { presentation == .nothing }

    var body: some View {
        ZStack(alignment: .top) {
            // Black behind the line even when closed. The housing's real corners are cut slightly
            // differently from ours, and this hides the sliver of wallpaper between the two.
            RimShape()
                .fill(.black)
                .opacity(isEmpty ? 0 : 1)
                // Solid for as long as it moves, like the housing it comes out of. It goes once it is back.
                .animation(isEmpty ? Theme.Motion.rimVanish(reduceMotion: reduceMotion) : nil, value: isEmpty)
            ledge
            line.allowsHitTesting(false)
        }
        .frame(width: cutout.width, height: cutout.height + max(0, height))
    }

    private func levelColor(_ level: NotchPriority.Level) -> Color {
        if level.isMuted { return Theme.Palette.inkQuiet }
        return level.kind == .brightness ? Theme.Palette.daylight : Theme.Palette.live
    }

    /// Laid out at its full height from the start and uncovered as the notch opens.
    private var ledge: some View {
        ZStack(alignment: .top) {
            if let ledge = presentation.ledge {
                NotchLedge(ledge: ledge)
                    .frame(width: cutout.width, height: ledgeHeight)
                    .padding(.top, cutout.height)
                    // One kind of row crosses into another. Within a kind only what changed does.
                    .id(ledge.kind)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.05)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
        .frame(width: cutout.width, height: cutout.height + max(0, height), alignment: .top)
        .clipShape(RimShape())
    }

    /// Of its own, because the line can change while the height does not.
    private static let lineChange = AnyTransition.opacity.animation(.easeOut(duration: 0.12))

    @ViewBuilder private var line: some View {
        switch presentation.line {
        case .recording(isPaused: true):
            RimLine(fraction: 1, color: Theme.Palette.inkQuiet)
                .transition(Self.lineChange)
        case .recording(isPaused: false):
            BreathingLine(isBreathing: !reduceMotion)
                .outsideTheNotch()
                .transition(Self.lineChange)
        case .countdown(let countdown):
            TimelineView(.periodic(from: .now, by: countdown.tick(along: geometry.lineLength))) { context in
                RimLine(fraction: countdown.fraction(at: context.date), color: Theme.Palette.live,
                        showsTrack: true)
            }
            .transition(Self.lineChange)
        case .drop(let isOver):
            RimLine(fraction: 1, color: Theme.Palette.live)
                .opacity(isOver ? 1 : 0.5)
                .transition(Self.lineChange)
        case .warning:
            RimLine(fraction: 1, color: Theme.Palette.alert)
                .transition(Self.lineChange)
        case .level(let level):
            RimLine(fraction: level.value, color: levelColor(level), showsTrack: true)
                .animation(reduceMotion ? nil : Theme.Motion.level, value: level)
                .transition(Self.lineChange)
        case nil:
            EmptyView()
        }
    }
}

/// The line itself, just outside the shape it goes round.
private struct RimLine: View {
    let fraction: Double
    let color: Color
    var showsTrack = false

    var body: some View {
        ZStack {
            if showsTrack { stroke(1, Color.white.opacity(0.22)) }
            stroke(fraction, color)
        }
        .outsideTheNotch()
    }

    private func stroke(_ end: Double, _ color: Color) -> some View {
        RimShape.line
            .trim(from: 0, to: end)
            .stroke(color, style: SwiftUI.StrokeStyle(lineWidth: NotchGeometry.lineWidth, lineCap: .round))
    }
}

/// The line while recording, with a slow pulse: the only thing here that repeats.
///
/// A layer rather than a SwiftUI animation. SwiftUI redraws every frame of a repeating animation in
/// the app, which measured 6% of a core for as long as the recording ran. The window server runs this
/// one by itself.
private struct BreathingLine: NSViewRepresentable {
    let isBreathing: Bool

    func makeNSView(context: Context) -> LineView { LineView() }

    func updateNSView(_ view: LineView, context: Context) {
        view.isBreathing = isBreathing
    }

    final class LineView: NSView {
        private let line = CAShapeLayer()
        private static let animationKey = "breathing"

        var isBreathing = false {
            didSet { if isBreathing != oldValue { updateBreathing() } }
        }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            line.fillColor = nil
            line.lineWidth = NotchGeometry.lineWidth
            line.lineCap = .round
            layer?.addSublayer(line)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        /// Top left origin, to match the shape.
        override var isFlipped: Bool { true }

        /// It lies over the whole ledge. Without this it takes every click meant for Stop.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            // Follows the ledge as it opens, so it must not animate towards each step of the way.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            line.frame = bounds
            line.path = RimShape.line.path(in: bounds).cgPath
            effectiveAppearance.performAsCurrentDrawingAppearance {
                line.strokeColor = NSColor(Theme.Palette.alert).cgColor
            }
            CATransaction.commit()
        }

        /// Layers drop their animations when they leave a window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            updateBreathing()
        }

        private func updateBreathing() {
            line.removeAnimation(forKey: Self.animationKey)
            guard isBreathing, window != nil else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 1
            breath.toValue = 0.55
            breath.duration = 1.6
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.add(breath, forKey: Self.animationKey)
        }
    }
}

private extension View {
    func outsideTheNotch() -> some View {
        padding([.horizontal, .bottom], -NotchGeometry.lineWidth / 2)
            .accessibilityHidden(true)
    }
}

private extension RimShape {
    /// Outside the notch by half its own width, so it touches the edge without covering it.
    static let line = RimShape(radius: Theme.Radius.rim + NotchGeometry.lineWidth / 2)
}

/// What the opened notch says. A row or two, or a message of up to six lines.
struct NotchLedge: View {
    let ledge: NotchPriority.Ledge

    private static let rowHeight: CGFloat = 36
    /// How far down it comes without being asked. Pointing at it can bring more.
    static let oneRow = rowHeight + NotchGeometry.margin
    private static let actionsHeight: CGFloat = 52

    @MainActor
    static func height(of ledge: NotchPriority.Ledge, width: CGFloat) -> CGFloat {
        switch ledge {
        case .recording, .drop, .level, .keepAwake(_, []): return rowHeight
        case .keepAwake: return rowHeight + actionsHeight
        case .actions: return actionsHeight
        case .message: break
        }
        let host = NSHostingController(rootView: NotchLedge(ledge: ledge))
        let size = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return max(rowHeight, size.height.rounded(.up))
    }

    var body: some View {
        content
            .font(.system(size: Theme.Typography.body, weight: .medium))
            .foregroundStyle(Theme.Palette.ink)
            .padding(.horizontal, Theme.Space.md)
    }

    @ViewBuilder private var content: some View {
        switch ledge {
        case .recording:
            NotchRecordingRow(model: RecordingHUDController.shared.model)
        case .keepAwake(let countdown, let actions):
            VStack(spacing: 0) {
                keepAwake(countdown).frame(height: Self.rowHeight)
                if !actions.isEmpty { QuickActionsRow(actions: actions).frame(height: Self.actionsHeight) }
            }
        case .actions(let actions):
            QuickActionsRow(actions: actions)
        case .drop:
            HStack(spacing: Theme.Space.sm) {
                symbol("tray.and.arrow.down.fill", Theme.Palette.live)
                Text("Drop to keep it here")
            }
        case .level(let level):
            HStack(spacing: Theme.Space.sm) {
                // A fixed box: the speaker gains and loses waves, and the number would shift with it.
                symbol(level.symbolName, level.kind == .brightness ? Theme.Palette.daylight : Theme.Palette.live)
                    .frame(width: Theme.Space.xl, alignment: .leading)
                Text(level.kind == .volume ? "Volume" : "Brightness")
                Spacer(minLength: 0)
                Text(level.text).monospacedDigit()
            }
        case .message(let message):
            HStack(spacing: Theme.Space.sm) {
                symbol(message.symbolName, message.isWarning ? Theme.Palette.alert : Theme.Palette.live)
                Text(message.text)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Theme.Space.sm)
        }
    }

    private func keepAwake(_ countdown: NotchPriority.Countdown?) -> some View {
        HStack(spacing: Theme.Space.sm) {
            symbol("cup.and.saucer.fill", Theme.Palette.live)
            if let countdown {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(NotchPriority.timeLeft(countdown.endsAt.timeIntervalSince(context.date)))
                        .monospacedDigit()
                }
            } else {
                Text("Keeping awake")
            }
            Spacer(minLength: 0)
            NotchButton(symbolName: "xmark", label: "Turn off Keep Awake") {
                NotchController.shared.turnOffKeepAwake()
            }
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name).foregroundStyle(color).accessibilityHidden(true)
    }
}

/// Named, not just drawn. Four bare icons would have to be learned.
private struct QuickActionsRow: View {
    let actions: [QuickAction]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                QuickActionButton(action: action)
                if action != actions.last { Spacer(minLength: 0) }
            }
        }
        // Spread across the notch when there are four, and gathered in the middle when there are not.
        .frame(maxWidth: CGFloat(actions.count) * 44)
        .padding(.horizontal, -Theme.Space.xs)
    }
}

private struct QuickActionButton: View {
    let action: QuickAction
    @State private var isHovered = false

    var body: some View {
        Button { NotchController.shared.choose(action) } label: {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: action.symbolName)
                    .font(.system(size: Theme.Typography.metric))
                    .frame(height: Theme.Space.lg)
                Text(action.title)
                    .font(.system(size: Theme.Typography.fine))
                    .fixedSize()
            }
            .foregroundStyle(isHovered ? Theme.Palette.live : Theme.Palette.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .clickableCursor()
    }
}

private struct NotchRecordingRow: View {
    @ObservedObject var model: RecordingHUDModel

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            VStack(alignment: .leading, spacing: 0) {
                // Recorded time, not wall-clock: paused must not look like running.
                Text(RecordingHUDModel.clock(model.elapsed))
                    .monospacedDigit()
                    .foregroundStyle(model.isPaused ? Theme.Palette.inkQuiet : Theme.Palette.ink)
                if model.dropped > 0 {
                    Text("\(model.dropped) dropped")
                        .font(.system(size: Theme.Typography.fine))
                        .foregroundStyle(Theme.Palette.alert)
                }
            }
            .fixedSize()
            Spacer(minLength: 0)
            NotchButton(symbolName: "trash", label: "Discard this recording") {
                RecordingHUDController.shared.discard()
            }
            NotchButton(symbolName: model.isPaused ? "play.fill" : "pause.fill",
                        label: model.isPaused ? "Resume recording" : "Pause recording") {
                RecordingHUDController.shared.pauseOrResume()
            }
            NotchButton(symbolName: "stop.fill", label: "Stop recording", color: Theme.Palette.alert) {
                RecordingHUDController.shared.stop()
            }
        }
    }
}

private struct NotchButton: View {
    let symbolName: String
    let label: String
    var color = Theme.Palette.ink
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .foregroundStyle(color)
                .frame(width: Theme.Space.xl, height: Theme.Space.xl)
                .background(Color.white.opacity(isHovered ? 0.16 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .clickableCursor()
        .help(label)
        .accessibilityLabel(label)
    }
}
