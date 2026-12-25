import Foundation
import XCTest
@testable import Sarvkrit

/// Keeps font sizes and corner radii in `Theme`, where one change reaches every screen.
///
/// Reads the source rather than the running app, because a hard-coded `12` and a token worth 12
/// draw the same pixels. What differs is only what happens the next time the number has to change.
///
/// Padding and frame sizes are left alone on purpose: those are often the measured size of one
/// particular thing, and naming each would bury the scale under exceptions.
final class DesignTokenUsageTests: XCTestCase {

    /// Numbers still written by hand, per file. None of these sizes is on the scale, so replacing
    /// one changes how something looks, and that belongs with the redesign of its screen.
    ///
    /// **Lower a count when you fix one, and never raise one.** A new file starts at zero.
    private let remaining: [String: Int] = [
        "Clipboard/ClipboardPickerView.swift": 4,
        "ScreenshotEditor/BackgroundInspector.swift": 6,
        "ScreenshotEditor/ColourPicker.swift": 2,
        "ScreenshotEditor/EmojiPicker.swift": 3,
        "ScreenshotEditor/ScreenshotEditorView.swift": 8,
        "Screenshots/AllInOnePickerView.swift": 3,
        "Screenshots/CaptureChrome.swift": 1,
        "Screenshots/CaptureHistoryWindow.swift": 4,
        "Screenshots/ColourPickerDetailView.swift": 2,
        "Screenshots/CountdownView.swift": 1,
        "Screenshots/ScrollCaptureHUD.swift": 1,
        "Screenshots/TextResultPanel.swift": 1,
        "Screenshots/WindowPickerList.swift": 3,
        "Shelf/ShelfView.swift": 3,
        "Sound/AudioDeviceTrayView.swift": 2,
        "Sound/VolumeMixerTrayView.swift": 1,
        "Studio/StudioEditorView.swift": 1,
        "Studio/StudioInspectors.swift": 1,
        "Studio/StudioTimelineView.swift": 1,
        "System/DisplaysPanelView.swift": 1,
    ]

    func testViewsTakeFontSizesAndRadiiFromTheme() throws {
        let found = try literalsByFile()
        XCTAssertFalse(found.isEmpty, "found no view source to read")

        for (file, literals) in found.sorted(by: { $0.key < $1.key }) {
            let allowed = remaining[file] ?? 0
            XCTAssertLessThanOrEqual(
                literals.count, allowed,
                "\(file) writes \(literals.joined(separator: ", ")). Use Theme.Typography or Theme.Radius.")
            XCTAssertGreaterThanOrEqual(
                literals.count, allowed,
                "\(file) is down to \(literals.count). Lower its count here so it stays that way.")
        }
        for file in remaining.keys {
            XCTAssertNotNil(found[file], "\(file) is gone. Remove it from the list.")
        }
    }

    func testTheScanSeesLiteralsAndIgnoresTokensAndComments() {
        XCTAssertEqual(literals(in: ".font(.system(size: 13, weight: .medium))").count, 1)
        XCTAssertEqual(literals(in: "RoundedRectangle(cornerRadius: 8)").count, 1)
        XCTAssertEqual(literals(in: ".font(.system(\n    size: 9))").count, 1)
        XCTAssertEqual(literals(in: ".font(.system(size: Theme.Typography.body))"), [])
        XCTAssertEqual(literals(in: "RoundedRectangle(cornerRadius: Theme.Radius.card)"), [])
        XCTAssertEqual(literals(in: "// was cornerRadius: 8"), [])
    }

    // MARK: Reading the source

    /// Every view file, by its path under `UI`, with the literals it contains.
    private func literalsByFile() throws -> [String: [String]] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Sarvkrit/UI").standardizedFileURL
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))

        var result: [String: [String]] = [:]
        for case let url as URL in files where url.pathExtension == "swift" {
            let name = String(url.standardizedFileURL.path.dropFirst(root.path.count + 1))
            result[name] = literals(in: try String(contentsOf: url, encoding: .utf8))
        }
        return result
    }

    private func literals(in source: String) -> [String] {
        let code = source.components(separatedBy: "\n")
            .map { $0.components(separatedBy: "//")[0] }
            .joined(separator: "\n")
        let pattern = #"\.system\(\s*size:\s*[0-9.]+|cornerRadius:\s*[0-9.]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap {
            Range($0.range, in: code).map { String(code[$0]) }
        }
    }
}
