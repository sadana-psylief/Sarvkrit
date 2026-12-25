import Combine
import Foundation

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

    func activate() { isActive = true }
    func deactivate() { isActive = false }
}
