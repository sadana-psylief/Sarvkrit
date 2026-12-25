import SwiftUI

/// The notch, drawn inside a window: the top of a screen with whatever the real one would show.
///
/// The same view the real one uses, so the two can't drift apart. Only for looking at: its buttons act
/// on the real recording, so it takes no clicks.
struct NotchPreview: View {
    let presentation: NotchPriority.Presentation

    @StateObject private var model: NotchViewModel

    private static let height: CGFloat = 136
    static let geometry = NotchGeometry(
        frame: CGRect(x: 0, y: 0, width: 600, height: 400), safeAreaTop: 32,
        left: CGRect(x: 0, y: 368, width: 208, height: 32), right: CGRect(x: 392, y: 368, width: 208, height: 32),
        menuBarHeight: 32)

    init(presentation: NotchPriority.Presentation) {
        self.presentation = presentation
        // Already open when the page appears. It moves when a different moment is picked.
        _model = StateObject(wrappedValue: {
            let model = NotchViewModel(geometry: Self.geometry)
            Self.show(presentation, in: model)
            return model
        }())
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.Palette.hairline
            Theme.Palette.paper.opacity(0.6).frame(height: Self.geometry.cutout.height)
            RimShape().fill(.black)
                .frame(width: Self.geometry.cutout.width, height: Self.geometry.cutout.height)
            NotchView(model: model).environment(\.colorScheme, .dark)
        }
        .frame(height: Self.height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: presentation) { _, new in Self.show(new, in: model) }
    }

    private static func show(_ presentation: NotchPriority.Presentation, in model: NotchViewModel) {
        model.show(presentation, ledgeHeight: presentation.ledge.map {
            NotchLedge.height(of: $0, width: geometry.cutout.width)
        } ?? 0)
    }
}

/// The notch page's preview: pick a moment and see what it looks like.
struct NotchMoments: View {
    enum Moment: String, CaseIterable, Identifiable {
        case recording = "Recording", keepAwake = "Keep Awake", drop = "Dropping a file"
        case pointing = "Pointing at it"

        var id: String { rawValue }

        func presentation(at now: Date) -> NotchPriority.Presentation {
            switch self {
            case .recording: return NotchPriority.presentation(for: .init(recording: .init(isFresh: true)))
            case .keepAwake: return NotchPriority.presentation(for: .init(keepAwake: .sample(at: now), isHovered: true))
            case .drop: return NotchPriority.presentation(for: .init(drag: .overTheNotch))
            case .pointing:
                return NotchPriority.presentation(for: .init(actions: QuickAction.allCases, isHovered: true))
            }
        }
    }

    @State private var moment = Moment.keepAwake
    @State private var opened = Date()

    var body: some View {
        VStack(spacing: Theme.Space.md) {
            NotchPreview(presentation: moment.presentation(at: opened))
            Picker("Show", selection: $moment) {
                ForEach(Moment.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }
}

/// Keep Awake's preview: the real countdown while there is one, and an example when there isn't.
struct KeepAwakePreview: View {
    @ObservedObject var feature: KeepAwakeFeature
    @State private var opened = Date()

    var body: some View {
        NotchPreview(presentation: NotchPriority.presentation(for: .init(keepAwake: keepAwake, isHovered: true)))
    }

    private var keepAwake: NotchPriority.KeepAwake {
        guard feature.isRunning else { return .sample(at: opened) }
        return .init(countdown: feature.expiresAt.flatMap { end in
            feature.duration.seconds.map { NotchPriority.Countdown(endsAt: end, total: $0) }
        })
    }
}

extension NotchPriority.KeepAwake {
    /// Twenty minutes left of thirty: enough gone to see that it drains.
    static func sample(at now: Date) -> Self {
        .init(countdown: .init(endsAt: now.addingTimeInterval(20 * 60), total: 30 * 60))
    }
}
