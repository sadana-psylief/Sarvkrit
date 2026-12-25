import AppKit
import XCTest
@testable import Sarvkrit

/// The names on the keystroke pills.
///
/// **Drawn with and without a current `NSGraphicsContext`.** The editor's canvas has one and an
/// export does not, and a label drawn through it was blank in every exported video while the pill
/// behind it looked fine.
final class KeystrokeLabelTests: XCTestCase {

    private let width = 800
    private let height = 500
    private let settings = KeystrokeSettings()

    private var savedContext: NSGraphicsContext?

    override func setUp() {
        super.setUp()
        savedContext = NSGraphicsContext.current
        NSGraphicsContext.current = nil
    }

    override func tearDown() {
        NSGraphicsContext.current = savedContext
        super.tearDown()
    }

    /// The rows, counted from the top, where one pill's label left light pixels. The pill itself
    /// is far darker than the threshold.
    private func labelRows(_ label: String, withCurrentContext: Bool = false) throws -> [Int] {
        let bytesPerRow = width * 4
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        // Top-left origin, as the exporter and the canvas both set up.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        NSGraphicsContext.current = withCurrentContext
            ? NSGraphicsContext(cgContext: context, flipped: true) : nil

        KeystrokeRenderer.draw(
            [KeystrokeOverlay.Pill(label: label, firstPressed: 0, repeatCount: 1, opacity: 1)],
            settings: settings, canvas: CGSize(width: width, height: height), in: context)

        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<height).filter { row in
            (0..<width).contains { bytes[row * bytesPerRow + $0 * 4] > 90 }
        }
    }

    func testTheLabelIsDrawnWithNoCurrentContext() throws {
        XCTAssertFalse(try labelRows("⌘C").isEmpty, "the pill is blank, as it was in exports")
    }

    func testTheLabelIsTheSameInTheEditorAndInAnExport() throws {
        let export = try labelRows("⌘C")
        XCTAssertFalse(export.isEmpty)
        XCTAssertEqual(try labelRows("⌘C", withCurrentContext: true), export)
    }

    /// Underscores sit at the foot of a line, so upside-down text puts them at the top.
    func testTheLabelIsTheRightWayUp() throws {
        let first = try XCTUnwrap(try labelRows("__").first, "no label was drawn")
        let size = CGFloat(height) * CGFloat(settings.sizeFraction)
        // The pill's bottom edge is at 0.95 of the height, and the pill is one and a half sizes tall.
        XCTAssertGreaterThan(CGFloat(first), CGFloat(height) * 0.95 - size * 0.75,
                             "the label is upside down")
    }
}
