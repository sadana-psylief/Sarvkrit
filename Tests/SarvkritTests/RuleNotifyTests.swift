import XCTest
@testable import Sarvkrit

/// The Notify action used to write its message to the log and nowhere else.
final class RuleNotifyTests: XCTestCase {
    private var file: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        file = FileManager.default.temporaryDirectory
            .appendingPathComponent("sarvkrit-notify-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: file)
        try super.tearDownWithError()
    }

    private func messages(mode: ActionRunner.Mode) throws -> [String] {
        var sent: [String] = []
        let runner = ActionRunner(notify: { sent.append($0) })
        let snapshot = try XCTUnwrap(FileInspector.snapshot(of: file))
        _ = runner.run([.notify(message: "{fullname} was filed")], on: snapshot, mode: mode)
        return sent
    }

    func testNotifySendsTheExpandedMessage() throws {
        XCTAssertEqual(try messages(mode: .perform), ["\(file.lastPathComponent) was filed"])
    }

    /// The preview must not notify, for the same reason it must not move anything.
    func testAPreviewSendsNothing() throws {
        XCTAssertEqual(try messages(mode: .dryRun), [])
    }
}
