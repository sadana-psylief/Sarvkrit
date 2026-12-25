import SwiftUI

/// One page of the menu panel, and the row that leads to it.
///
/// A page is a screen, not a feature. System Monitor supplies four, and all the sound features share
/// one, which is what `merged(_:)` is for.
struct TrayPanel: Identifiable {
    let id: String
    let title: String
    let symbolName: String
    /// What the row shows at its end: a live reading, or a switch.
    let accessory: AnyView?
    let content: () -> AnyView

    init(
        id: String,
        title: String,
        symbolName: String,
        accessory: (some View)? = Text?.none,
        @ViewBuilder content: @escaping () -> some View
    ) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.accessory = accessory.map { AnyView($0) }
        self.content = { AnyView(content()) }
    }
}

extension TrayPanel {
    /// Turns pages that share an id into one, their content stacked in the order given.
    ///
    /// The first names it and the first with something to show fills its row. It stays where the first
    /// one was, so switching a feature on never shuffles the rows.
    static func merged(_ panels: [TrayPanel]) -> [TrayPanel] {
        var order: [String] = []
        var grouped: [String: [TrayPanel]] = [:]

        for panel in panels {
            if grouped[panel.id] == nil { order.append(panel.id) }
            grouped[panel.id, default: []].append(panel)
        }

        return order.map { id in
            let group = grouped[id]!
            guard let first = group.first, group.count > 1 else { return group[0] }
            let accessory = group.lazy.compactMap(\.accessory).first
            return TrayPanel(id: id, title: first.title, symbolName: first.symbolName, accessory: accessory) {
                VStack(spacing: Theme.Space.md) {
                    ForEach(Array(group.enumerated()), id: \.offset) { _, panel in
                        panel.content()
                    }
                }
            }
        }
    }
}
