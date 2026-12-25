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

    /// Centered on an edge, `DockTheme.inset` in from the usable frame.
    static func origin(edge: DockEdge, barSize: CGSize, visibleFrame: CGRect) -> CGPoint {
        let inset = DockTheme.inset
        switch edge {
        case .bottom:
            return CGPoint(
                x: visibleFrame.midX - barSize.width / 2,
                y: visibleFrame.minY + inset
            )
        case .top:
            return CGPoint(
                x: visibleFrame.midX - barSize.width / 2,
                y: visibleFrame.maxY - inset - barSize.height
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
            return DockTheme.searchWidth
        case .worldClock, .nowPlaying, .quickNote, .converter, .calendar, .reminders, .clipboard:
            return DockTheme.plateWide
        case .editDock, .keepAwake, .emoji, .colorPicker, .voiceMemo, .mail, .downloads,
             .cpu, .memory, .battery, .network, .microphone, .output:
            return DockTheme.plateCompact
        case .clock, .water, .progress, .notes, .pomodoro, .volume, .brightness, .photos,
             .weather, .shelf, .screenshots, .appSwitcher,
             .githubNotifications, .githubReviews, .githubIssues, .githubStars,
             .linearIssues, .linearCycle, .shopifyOrders, .shopifyRevenue,
             .resendEmails, .dubClicks, .polarRevenue, .plausibleVisitors, .datafastVisitors:
            return DockTheme.plateRegular
        }
    }

    /// Plate widths ignore `size` on purpose: changing Compact to Large must not reflow a profile.
    static func itemExtent(_ item: DockItem, size: DockSize) -> CGFloat {
        switch item.kind {
        case .separator:
            return DockTheme.separatorBreadth + DockTheme.separatorMargin * 2
        case .app:
            return size.icon
        case .folder:
            return size.icon + 8
        case .file, .bookmark:
            return DockTheme.plateRegular
        case .widget(let widget):
            if widget.kind == .appSwitcher { return size.icon * 6 + DockTheme.gap * 5 }
            return plateWidth(for: widget.kind)
        }
    }

    static func contentExtent(items: [DockItem], size: DockSize) -> CGFloat {
        guard !items.isEmpty else { return DockTheme.padding * 2 }
        let sum = items.reduce(CGFloat(0)) { $0 + itemExtent($1, size: size) }
        let gaps = DockTheme.gap * CGFloat(items.count - 1)
        return sum + gaps + DockTheme.padding * 2
    }

    static func thickness(size: DockSize, showNames: Bool) -> CGFloat {
        size.content + (showNames ? DockTheme.namesExtra : 0)
    }

    static func rowCount(profile: DockProfile, visibleExtent: CGFloat) -> Int {
        let length = contentExtent(items: profile.items, size: profile.size)
        guard profile.stackRows, shouldScroll(contentExtent: length, visibleExtent: visibleExtent) else {
            return 1
        }
        return 2
    }

    static func fittedSize(profile: DockProfile, visibleFrame: CGRect) -> CGSize {
        let visibleExtent = profile.edge.isVertical ? visibleFrame.height : visibleFrame.width
        let rows = rowCount(profile: profile, visibleExtent: visibleExtent)
        let thick = thickness(size: profile.size, showNames: profile.showNames)
        let length = contentExtent(items: profile.items, size: profile.size)
        let stackedLength = rows == 2 ? (length + DockTheme.gap) / 2 + DockTheme.padding : length
        let limit = max(thick, visibleExtent - 32)
        let fittedLength = min(max(stackedLength, thick), limit)
        let fittedThick = rows == 2 ? thick * 2 + DockTheme.gap : thick
        if profile.edge.isVertical {
            return CGSize(width: fittedThick, height: fittedLength)
        }
        return CGSize(width: fittedLength, height: fittedThick)
    }

    static func cornerRadius(style: DockCornerStyle, thickness: CGFloat) -> CGFloat {
        style == .pill ? thickness / 2 : DockTheme.roundedCorner
    }
}
