import Foundation

/// The four things worth reaching for without opening the menu.
///
/// Four, and no more. They are the tools that begin with the pointer already moving, and each one
/// added makes the others slower to find.
enum NotchAction: String, CaseIterable, Identifiable {
    case capture
    case record
    case shelf
    case clipboard

    var id: String { rawValue }

    /// The feature that has to be running for this to do anything.
    var featureID: String {
        switch self {
        case .capture: return "screenshot"
        case .record: return "screen-recording"
        case .shelf: return "shelf"
        case .clipboard: return "clipboard-history"
        }
    }

    var title: String {
        switch self {
        case .capture: return "Capture"
        case .record: return "Record"
        case .shelf: return "Shelf"
        case .clipboard: return "Clipboard"
        }
    }

    var symbolName: String {
        switch self {
        case .capture: return "camera.viewfinder"
        case .record: return "record.circle"
        case .shelf: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        }
    }
}
