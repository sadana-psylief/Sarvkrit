import XCTest
@testable import Sarvkrit

final class AudioProcessIconTests: XCTestCase {

    func testAHelperInsideAnAppShowsTheOuterApp() {
        let helper = URL(fileURLWithPath: "/Applications/Chat.app/Contents/Helpers/View.app/Contents/Helper.app")
        XCTAssertEqual(AudioProcesses.outermostApp(of: helper)?.path, "/Applications/Chat.app")
    }

    func testAnAppShowsItself() {
        let app = URL(fileURLWithPath: "/Applications/Music.app")
        XCTAssertEqual(AudioProcesses.outermostApp(of: app)?.path, "/Applications/Music.app")
    }

    func testAServiceOutsideAnyAppHasNone() {
        let service = URL(fileURLWithPath: "/System/Library/Frameworks/WebKit.framework/XPCServices/GPU.xpc")
        XCTAssertNil(AudioProcesses.outermostApp(of: service))
    }
}
