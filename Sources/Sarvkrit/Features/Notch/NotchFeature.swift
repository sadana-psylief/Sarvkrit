import Combine
import Foundation
import SwiftUI

/// Shows what Sarvkrit is doing on a line around the notch.
///
/// Only a switch. What to show is decided by `NotchPriority`, where by `NotchGeometry`, and both are
/// drawn by `NotchController`, which watches `isActive` because nothing under `Features/` imports
/// the UI layer.
final class NotchFeature: Feature, ObservableObject {
    let id = "notch"
    let category = FeatureCategory.system
    let title = "Notch"
    let summary = "See what's running around the notch"
    let details = """
        Draws a thin line around your Mac's notch while Sarvkrit is busy: red while you record, and \
        orange for the time left on Keep Awake. Point at it to see the details and the controls. \
        Short messages appear there too.

        When nothing is running, nothing is drawn. It opens downwards, so it never covers your menu \
        bar icons. On a display without a notch, the line sits just under the menu bar, \
        and a recording keeps its floating controls.
        """
    let symbolName = "rectangle.topthird.inset.filled"
    let requirements: Set<Requirement> = []

    @Published private(set) var isActive = false

    /// Whether pointing at a notch with nothing running offers `QuickAction`. The controls of something
    /// that *is* running open either way, or there would be no way to reach them.
    @Published var opensOnHover: Bool {
        didSet { defaults.set(opensOnHover, forKey: Self.hoverKey) }
    }
    @Published var showsWarnings: Bool {
        didSet { defaults.set(showsWarnings, forKey: Self.warningsKey) }
    }

    /// Off unless asked for. It takes the keys from macOS, and needs Accessibility access to do it.
    @Published var showsLevels: Bool {
        didSet { defaults.set(showsLevels, forKey: Self.levelsKey) }
    }

    private let defaults: UserDefaults
    private static let hoverKey = "notch.opensOnHover"
    private static let warningsKey = "notch.showsWarnings"
    private static let levelsKey = "notch.showsLevels"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        opensOnHover = defaults.object(forKey: Self.hoverKey) as? Bool ?? true
        showsLevels = defaults.bool(forKey: Self.levelsKey)
        showsWarnings = defaults.object(forKey: Self.warningsKey) as? Bool ?? true
    }

    @MainActor
    func makeDetailView() -> AnyView? { AnyView(NotchDetailView(feature: self)) }
    @MainActor
    func makePreview() -> AnyView? { AnyView(NotchMoments()) }

    func activate() { isActive = true }
    func deactivate() { isActive = false }
}
