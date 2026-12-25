import XCTest
@testable import Sarvkrit

/// How a colour is written, what is remembered, and what a pick does. The magnifier itself is
/// macOS's and needs a person to click; a stand-in plays it here.
final class ColourPickerTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "test.colour.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    // MARK: - Formats

    func testEachFormat() {
        let blue = RGBAColour(hex: "1E90FF")
        XCTAssertEqual(ColourFormat.hex.string(for: blue), "#1E90FF")
        XCTAssertEqual(ColourFormat.rgb.string(for: blue), "rgb(30, 144, 255)")
        XCTAssertEqual(ColourFormat.hsl.string(for: blue), "hsl(210, 100%, 56%)")
        XCTAssertEqual(ColourFormat.swiftUI.string(for: blue),
                       "Color(red: 0.118, green: 0.565, blue: 1.000)")
    }

    func testHSLAgainstKnownColours() {
        // CSS's own named colours, with the values the standard gives them.
        let known = [
            "000000": "hsl(0, 0%, 0%)", "FFFFFF": "hsl(0, 0%, 100%)", "808080": "hsl(0, 0%, 50%)",
            "FF0000": "hsl(0, 100%, 50%)", "00FF00": "hsl(120, 100%, 50%)",
            "0000FF": "hsl(240, 100%, 50%)", "FF00FF": "hsl(300, 100%, 50%)",
            "DC143C": "hsl(348, 83%, 47%)", "663399": "hsl(270, 50%, 40%)",
            // A hair under 360 degrees, which has to come out as 0.
            "FF0001": "hsl(0, 100%, 50%)",
        ]
        for (hex, expected) in known {
            XCTAssertEqual(ColourFormat.hsl.string(for: RGBAColour(hex: hex)), expected, hex)
        }
    }

    func testAColourOutsideSRGBStopsAtTheEdge() {
        let wide = RGBAColour(r: 1.09, g: -0.23, b: 0.5)
        XCTAssertEqual(ColourFormat.hex.string(for: wide), "#FF0080")
    }

    // MARK: - Remembering

    func testChoicesAreStillThereNextTime() {
        let store = ColourPickerStore(defaults: defaults)
        XCTAssertEqual(store.format, .hex)
        XCTAssertEqual(store.shortcut.displayString, "⌃⇧C")
        store.format = .rgb
        store.shortcut = WindowShortcut(keyCode: 46, modifiers: [.maskCommand, .maskControl])
        store.remember(.black)
        let again = ColourPickerStore(defaults: defaults)
        XCTAssertEqual(again.format, .rgb)
        XCTAssertEqual(again.shortcut, store.shortcut)
        XCTAssertEqual(again.recent, ["#000000"])
    }

    func testRecentIsNewestFirstWithoutRepeatsAndStopsAtTheLimit() {
        let store = ColourPickerStore(defaults: defaults)
        for value in 0..<15 { store.remember(RGBAColour(r: Double(value) / 255, g: 0, b: 0)) }
        XCTAssertEqual(store.recent.count, ColourPickerStore.recentLimit)
        XCTAssertEqual(store.recent.first, "#0E0000")
        store.remember(RGBAColour(r: 10.0 / 255, g: 0, b: 0))
        XCTAssertEqual(store.recent.first, "#0A0000")
        XCTAssertEqual(store.recent.count, ColourPickerStore.recentLimit)
        XCTAssertEqual(Set(store.recent).count, store.recent.count)
    }

    // MARK: - Picking

    private final class FakeSampler: ColourSampling {
        var waiting: [(RGBAColour?) -> Void] = []
        func sample(_ completion: @escaping (RGBAColour?) -> Void) { waiting.append(completion) }
        func finish(_ colour: RGBAColour?) { waiting.removeFirst()(colour) }
    }

    func testAPickIsCopiedInTheChosenFormatAndRemembered() {
        let store = ColourPickerStore(defaults: defaults), sampler = FakeSampler()
        var copied: [String] = [], said: [String] = []
        let feature = ColourPickerFeature(store: store, sampler: sampler,
                                          copy: { copied.append($0) }, announce: { said.append($0) })
        store.format = .rgb
        feature.pick()
        sampler.finish(RGBAColour(hex: "1E90FF"))
        XCTAssertEqual(copied, ["rgb(30, 144, 255)"])
        XCTAssertEqual(said, ["Copied rgb(30, 144, 255)"])
        XCTAssertEqual(store.recent, ["#1E90FF"])
    }

    func testCancellingLeavesTheClipboardAloneAndTheNextPickWorks() {
        let store = ColourPickerStore(defaults: defaults), sampler = FakeSampler()
        var copied: [String] = []
        let feature = ColourPickerFeature(store: store, sampler: sampler,
                                          copy: { copied.append($0) }, announce: { _ in })
        feature.pick()
        feature.pick()
        XCTAssertEqual(sampler.waiting.count, 1, "a second press must not put up a second magnifier")
        sampler.finish(nil)
        XCTAssertEqual(copied, [])
        XCTAssertEqual(store.recent, [])
        feature.pick()
        sampler.finish(.white)
        XCTAssertEqual(copied, ["#FFFFFF"])
    }
}
