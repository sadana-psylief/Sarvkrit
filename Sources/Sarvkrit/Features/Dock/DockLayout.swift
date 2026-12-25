import CoreGraphics
import Foundation

/// Where the bar sits, and how big each piece of it is.
///
/// Pure. The panel asks these functions what to do; it does not decide for itself. AppKit's
/// origin is the bottom-left, so `visibleFrame.minY` is the bottom of the usable screen — already
/// above the system Dock.
enum DockEdge: String, Codable, CaseIterable, Identifiable {
    case bottom, top, left, right
    var id: String { rawValue }
    var isVertical: Bool { self == .left || self == .right }
    var title: String {
        switch self {
        case .bottom: return "Bottom"
        case .top: return "Top"
        case .left: return "Left"
        case .right: return "Right"
        }
    }
}

enum DockSize: String, Codable, CaseIterable, Identifiable {
    case compact, regular, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .compact: return "Compact"
        case .regular: return "Regular"
        case .large: return "Large"
        }
    }
    /// The bar's thickness before the optional name row. Widths of plates do not come from here.
    var content: CGFloat {
        switch self {
        case .compact: return 56
        case .regular: return 72
        case .large: return 88
        }
    }
    var icon: CGFloat {
        switch self {
        case .compact: return 32
        case .regular: return 40
        case .large: return 52
        }
    }
}

enum DockCornerStyle: String, Codable, CaseIterable, Identifiable {
    case pill, rounded
    var id: String { rawValue }
    var title: String { self == .pill ? "Pill" : "Rounded" }
}

enum DockDisplayChoice: String, Codable, CaseIterable, Identifiable {
    case menuBar
    case pointer
    case named
    var id: String { rawValue }
    var title: String {
        switch self {
        case .menuBar: return "Screen with the menu bar"
        case .pointer: return "Screen under the pointer"
        case .named: return "A chosen screen"
        }
    }
}

enum DockWallpaperChoice: Codable, Equatable, Hashable {
    case none
    case gradient(DockGradient)
    case image(String)

    enum CodingKeys: String, CodingKey { case kind, name }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "gradient":
            let name = try container.decode(String.self, forKey: .name)
            self = .gradient(DockGradient(rawValue: name) ?? .ink)
        case "image":
            self = .image(try container.decode(String.self, forKey: .name))
        default:
            self = .none
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode("none", forKey: .kind)
        case .gradient(let gradient):
            try container.encode("gradient", forKey: .kind)
            try container.encode(gradient.rawValue, forKey: .name)
        case .image(let name):
            try container.encode("image", forKey: .kind)
            try container.encode(name, forKey: .name)
        }
    }
}

enum DockGradient: String, Codable, CaseIterable, Identifiable {
    case dusk, ink, forest, sand
    var id: String { rawValue }
    var title: String {
        switch self {
        case .dusk: return "Dusk"
        case .ink: return "Ink"
        case .forest: return "Forest"
        case .sand: return "Sand"
        }
    }
}

enum DockLayout {
    /// The edge whose side is closest to `point`. Ties break toward the bottom, which is the
    /// default the bar ships with.
    static func nearestEdge(_ point: CGPoint, in frame: CGRect) -> DockEdge {
        let distances: [(DockEdge, CGFloat)] = [
            (.bottom, abs(point.y - frame.minY)),
            (.top, abs(point.y - frame.maxY)),
            (.left, abs(point.x - frame.minX)),
            (.right, abs(point.x - frame.maxX)),
        ]
        return distances.min { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0 == .bottom }
            return lhs.1 < rhs.1
        }?.0 ?? .bottom
    }

    /// Centered on an edge, `DockMetrics.inset` in from the usable frame.
    ///
    /// - Parameter notchRoom: how far down the notch opens by itself. A bar along the top starts below
    ///   that, so nothing comes down over it unless you point at the notch.
    static func origin(edge: DockEdge, barSize: CGSize, visibleFrame: CGRect, notchRoom: CGFloat = 0) -> CGPoint {
        let inset = DockMetrics.inset
        switch edge {
        case .bottom:
            return CGPoint(
                x: visibleFrame.midX - barSize.width / 2,
                y: visibleFrame.minY + inset
            )
        case .top:
            return CGPoint(
                x: visibleFrame.midX - barSize.width / 2,
                y: visibleFrame.maxY - inset - max(0, notchRoom) - barSize.height
            )
        case .left:
            return CGPoint(
                x: visibleFrame.minX + inset,
                y: visibleFrame.midY - barSize.height / 2
            )
        case .right:
            return CGPoint(
                x: visibleFrame.maxX - inset - barSize.width,
                y: visibleFrame.midY - barSize.height / 2
            )
        }
    }

    /// True when the row is longer than the usable screen minus a 32pt margin.
    static func shouldScroll(contentExtent: CGFloat, visibleExtent: CGFloat) -> Bool {
        contentExtent > visibleExtent - 32
    }

    static func plateWidth(for kind: DockWidgetKind) -> CGFloat {
        switch kind {
        case .search:
            return DockMetrics.searchWidth
        case .worldClock, .nowPlaying, .quickNote, .converter, .calendar, .reminders, .clipboard:
            return DockMetrics.plateWide
        case .editDock, .keepAwake, .emoji, .colorPicker, .voiceMemo, .mail, .downloads,
             .cpu, .memory, .battery, .network, .microphone, .output:
            return DockMetrics.plateCompact
        case .clock, .water, .progress, .notes, .pomodoro, .volume, .brightness, .photos,
             .weather, .shelf, .screenshots, .appSwitcher,
             .githubNotifications, .githubReviews, .githubIssues, .githubStars,
             .linearIssues, .linearCycle, .shopifyOrders, .shopifyRevenue,
             .resendEmails, .dubClicks, .polarRevenue, .plausibleVisitors, .datafastVisitors:
            return DockMetrics.plateRegular
        }
    }

    /// Plate widths ignore `size` on purpose: changing Compact to Large must not reflow a profile.
    static func itemExtent(_ item: DockItem, size: DockSize) -> CGFloat {
        switch item.kind {
        case .separator:
            return DockMetrics.separatorBreadth + DockMetrics.separatorMargin * 2
        case .app:
            return size.icon
        case .folder:
            return size.icon + 8
        case .file, .bookmark:
            return DockMetrics.plateRegular
        case .widget(let widget):
            if widget.kind == .appSwitcher { return size.icon * 6 + DockMetrics.gap * 5 }
            return plateWidth(for: widget.kind)
        }
    }

    /// Items keep their shape in an upright bar, so there they are as long as they are tall.
    static func itemHeight(_ item: DockItem, size: DockSize) -> CGFloat {
        if case .separator = item.kind { return DockMetrics.separatorBreadth + DockMetrics.separatorMargin * 2 }
        return size.content - DockMetrics.padding * 2
    }

    static func contentExtent(items: [DockItem], size: DockSize, upright: Bool = false) -> CGFloat {
        guard !items.isEmpty else { return DockMetrics.padding * 2 }
        let sum = items.reduce(CGFloat(0)) { $0 + (upright ? itemHeight($1, size: size) : itemExtent($1, size: size)) }
        let gaps = DockMetrics.gap * CGFloat(items.count - 1)
        return sum + gaps + DockMetrics.padding * 2
    }

    /// What is left of a hidden bar, with room round the line to point at.
    static func lineSize(bar: CGSize, edge: DockEdge) -> CGSize {
        edge.isVertical ? CGSize(width: DockMetrics.lineWindow, height: bar.height)
                        : CGSize(width: bar.width, height: DockMetrics.lineWindow)
    }

    /// Beside the bar, towards the middle of the screen, and never off it.
    static func libraryOrigin(size: CGSize, bar: CGRect, edge: DockEdge, visibleFrame: CGRect) -> CGPoint {
        let gap = DockMetrics.inset
        var origin = CGPoint(x: bar.midX - size.width / 2, y: bar.midY - size.height / 2)
        switch edge {
        case .bottom: origin.y = bar.maxY + gap
        case .top: origin.y = bar.minY - gap - size.height
        case .left: origin.x = bar.maxX + gap
        case .right: origin.x = bar.minX - gap - size.width
        }
        origin.x = max(visibleFrame.minX + gap, min(origin.x, visibleFrame.maxX - gap - size.width))
        origin.y = max(visibleFrame.minY + gap, min(origin.y, visibleFrame.maxY - gap - size.height))
        return origin
    }

    /// A hairline sets a widget apart from what is beside it. App icons stand apart by themselves.
    static func needsDivider(before item: DockItem, in items: [DockItem]) -> Bool {
        guard let index = items.firstIndex(of: item), index > 0 else { return false }
        let pair = [items[index - 1].kind, item.kind]
        if pair.contains(.separator) { return false }
        return pair.contains { if case .widget = $0 { return true } else { return false } }
    }

    static func thickness(size: DockSize, showNames: Bool) -> CGFloat {
        size.content + (showNames ? DockMetrics.namesExtra : 0)
    }

    static func rowCount(profile: DockProfile, visibleExtent: CGFloat) -> Int {
        let length = contentExtent(items: profile.items, size: profile.size)
        guard profile.stackRows, !profile.edge.isVertical, shouldScroll(contentExtent: length, visibleExtent: visibleExtent) else {
            return 1
        }
        return 2
    }

    static func fittedSize(profile: DockProfile, visibleFrame: CGRect) -> CGSize {
        let visibleExtent = profile.edge.isVertical ? visibleFrame.height : visibleFrame.width
        let limit = visibleExtent - 32
        if profile.edge.isVertical {
            // As wide as the widest thing in it. A bar as thin as the flat one would cut every widget off.
            let widest = profile.items.map { itemExtent($0, size: profile.size) }.max() ?? 0
            let width = max(profile.size.content, widest + DockMetrics.padding * 2)
            let length = contentExtent(items: profile.items, size: profile.size, upright: true)
            return CGSize(width: width, height: min(max(length, profile.size.content), limit))
        }
        let rows = rowCount(profile: profile, visibleExtent: visibleExtent)
        let thick = thickness(size: profile.size, showNames: profile.showNames)
        let length = contentExtent(items: profile.items, size: profile.size)
        let stackedLength = rows == 2 ? (length + DockMetrics.gap) / 2 + DockMetrics.padding : length
        let fittedLength = min(max(stackedLength, thick), max(thick, limit))
        let fittedThick = rows == 2 ? thick * 2 + DockMetrics.gap : thick
        return CGSize(width: fittedLength, height: fittedThick)
    }

    static func cornerRadius(style: DockCornerStyle, thickness: CGFloat) -> CGFloat {
        style == .pill ? thickness / 2 : Theme.Radius.sheet
    }
}
