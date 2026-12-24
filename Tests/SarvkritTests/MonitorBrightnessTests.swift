import Combine
import CoreGraphics
import XCTest
@testable import Sarvkrit

/// Real brightness on external monitors, without a monitor.
///
/// The bytes, the matching and the retries are pure or take a stand-in port. What is left over is
/// whether a particular monitor behaves, and no test here can say.
final class MonitorBrightnessTests: XCTestCase {

    // MARK: - The bytes

    func testTheRequestMatchesTheStandard() {
        // Worked out by hand from DDC/CI: host, length, opcode, control, then everything XORed
        // together with the monitor's own address.
        XCTAssertEqual(DDCMessage.readBrightness(), [0x51, 0x82, 0x01, 0x10, 0xAC])
        XCTAssertEqual(DDCMessage.writeBrightness(50), [0x51, 0x84, 0x03, 0x10, 0x00, 0x32, 0x9A])
    }

    func testAValueAbove255KeepsItsHighByte() {
        let frame = DDCMessage.writeBrightness(0x0123)
        XCTAssertEqual(Array(frame[4...5]), [0x01, 0x23])
        XCTAssertEqual(DDCMessage.checksum(frame, seed: DDCMessage.monitorAddress), 0,
                       "a frame XORed with its own checksum cancels out")
    }

    func testAGoodReplyIsRead() {
        let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x32, 0xF2]
        XCTAssertEqual(DDCMessage.parse(reply), .value(DDCBrightness(current: 50, maximum: 100)))
    }

    func testTheHighBytesOfAReplyAreNotLost() {
        XCTAssertEqual(DDCMessage.parse(Self.reply(current: 0x0102, maximum: 0x03E8)),
                       .value(DDCBrightness(current: 0x0102, maximum: 0x03E8)))
    }

    func testSilenceIsNeverMistakenForAnAnswer() {
        // An empty bus reads back as one of these on some machines, and reports success.
        XCTAssertEqual(DDCMessage.parse([UInt8](repeating: 0x00, count: 11)), .garbled)
        XCTAssertEqual(DDCMessage.parse([UInt8](repeating: 0xFF, count: 11)), .garbled)
        XCTAssertEqual(DDCMessage.parse([]), .garbled)
        XCTAssertEqual(DDCMessage.parse(DDCMessage.readBrightness()), .garbled, "an echo")
    }

    func testOneDamagedByteAnywhereIsEnoughToRefuseAReply() {
        let good = Self.reply(current: 50, maximum: 100)
        for index in good.indices {
            var bad = good
            bad[index] ^= 0x04
            XCTAssertEqual(DDCMessage.parse(bad), .garbled, "byte \(index)")
        }
    }

    func testAReplyWithTheHostsAddressInPlaceOfItsLengthIsStillRead() {
        // Seen on an LG 27UP85NP by the authors of m1ddc: the checksum is over the real length.
        var reply = Self.reply(current: 50, maximum: 100)
        reply[1] = DDCMessage.hostAddress
        XCTAssertEqual(DDCMessage.parse(reply), .value(DDCBrightness(current: 50, maximum: 100)))
    }

    func testAReplyAboutAnotherControlIsRefused() {
        XCTAssertEqual(DDCMessage.parse(Self.reply(control: 0x12, current: 50, maximum: 100)),
                       .garbled)
    }

    func testAMonitorWithoutTheControlSaysSo() {
        XCTAssertEqual(DDCMessage.parse(Self.reply(result: 0x01, current: 0, maximum: 0)),
                       .unsupported)
    }

    func testARangeOfNothingIsNotASlider() {
        XCTAssertEqual(DDCMessage.parse(Self.reply(current: 0, maximum: 0)), .unsupported)
    }

    func testAMonitorReportingMoreThanItsMaximumIsAtItsMaximum() {
        XCTAssertEqual(DDCMessage.parse(Self.reply(current: 120, maximum: 100)),
                       .value(DDCBrightness(current: 100, maximum: 100)))
    }

    func testTheSliderIsScaledToTheMonitorsOwnRange() {
        let percent = DDCBrightness(current: 50, maximum: 100)
        XCTAssertEqual(percent.fraction, 0.5, accuracy: 1e-6)
        XCTAssertEqual(percent.raw(for: 0), 0)
        XCTAssertEqual(percent.raw(for: 0.756), 76)
        XCTAssertEqual(percent.raw(for: 1), 100)
        XCTAssertEqual(percent.raw(for: 4), 100)
        XCTAssertEqual(percent.raw(for: -1), 0)
        XCTAssertEqual(DDCBrightness(current: 0, maximum: 255).raw(for: 0.5), 128)
    }

    // MARK: - Who a monitor says it is

    func testAnIdentityIsReadFromTheEDID() {
        let block = Self.edid(vendor: 0x10AC, model: 0xA0C4, serial: 0x4C383433)
        XCTAssertEqual(MonitorIdentity(edid: block),
                       MonitorIdentity(vendor: 0x10AC, model: 0xA0C4, serial: 0x4C383433))
    }

    func testAnUnreadableEDIDNamesNobody() {
        XCTAssertNil(MonitorIdentity(edid: []))
        XCTAssertNil(MonitorIdentity(edid: [UInt8](repeating: 0, count: 128)))
        var damaged = Self.edid(vendor: 0x10AC, model: 1, serial: 1)
        damaged[12] ^= 0x01
        XCTAssertNil(MonitorIdentity(edid: damaged), "a wrong serial would name another monitor")
    }

    // MARK: - Which port is which display

    private let dell = MonitorIdentity(vendor: 0x10AC, model: 1, serial: 7)
    private let lg = MonitorIdentity(vendor: 0x1E6D, model: 2, serial: 9)

    private func pair(_ displays: [CGDirectDisplayID: MonitorIdentity],
                      _ ports: [MonitorIdentity]) -> [CGDirectDisplayID: MonitorMatching.Match] {
        MonitorMatching.pair(displays.map { .init(id: $0.key, identity: $0.value) }, with: ports)
    }

    func testEachDisplayFindsItsOwnPortWhateverTheOrder() {
        XCTAssertEqual(pair([1: dell, 2: lg], [lg, dell]), [1: .port(1), 2: .port(0)])
    }

    func testTwoOfTheSameModelAreToldApartBySerial() {
        var other = dell
        other.serial = 8
        XCTAssertEqual(pair([1: dell, 2: other], [other, dell]), [1: .port(1), 2: .port(0)])
    }

    func testIdenticalMonitorsAreNeverGuessedBetween() {
        // The failure this pins: the slider says one name and a different screen goes dark.
        XCTAssertEqual(pair([1: dell, 2: dell], [dell, dell]), [1: .twins, 2: .twins])
        XCTAssertEqual(pair([1: dell, 2: dell], [dell]), [1: .twins, 2: .twins],
                       "one of the pair is on a dock that can't be reached, and which is unknown")
    }

    func testABlankSerialOnOneSideIsNotADisagreement() {
        var blank = dell
        blank.serial = 0
        XCTAssertEqual(pair([1: blank], [dell]), [1: .port(0)])
        XCTAssertEqual(pair([1: dell], [blank]), [1: .port(0)])
    }

    func testTwoSerialsThatDisagreeAreTwoMonitors() {
        // One of a pair is showing another computer: its port is still here and its display isn't.
        var other = dell
        other.serial = 8
        XCTAssertEqual(pair([1: dell], [other]), [:])
    }

    func testADisplayWithNoPortIsLeftOut() {
        XCTAssertEqual(pair([1: dell, 2: lg], [lg]), [2: .port(0)])
        XCTAssertEqual(pair([1: dell], []), [:])
    }

    // MARK: - Asking more than once

    private func conversation(_ port: FakePort) -> MonitorConversation {
        MonitorConversation(port: port, pause: { _ in })
    }

    func testAMonitorThatMissesTheFirstQuestionIsAskedAgain() {
        let port = FakePort(dell)
        port.replies = [nil, [UInt8](repeating: 0, count: 11), Self.reply(current: 30, maximum: 100)]
        XCTAssertEqual(conversation(port).brightness(),
                       .value(DDCBrightness(current: 30, maximum: 100)))
        XCTAssertEqual(port.questions, 3)
    }

    func testASilentMonitorIsGivenUpOn() {
        let port = FakePort(dell)
        port.replies = []
        XCTAssertEqual(conversation(port).brightness(), .silence)
        XCTAssertEqual(port.questions, MonitorConversation.attempts)
    }

    func testARefusalIsNotArguedWith() {
        let port = FakePort(dell)
        port.replies = [Self.reply(result: 0x01, current: 0, maximum: 0)]
        XCTAssertEqual(conversation(port).brightness(), .unsupported)
        XCTAssertEqual(port.questions, 1)
    }

    func testASettingIsRetriedAndThenReportedAsLost() {
        let port = FakePort(dell)
        port.refusals = 2
        XCTAssertTrue(conversation(port).setBrightness(40))
        XCTAssertEqual(port.written, [40])

        port.refusals = .max
        XCTAssertFalse(conversation(port).setBrightness(60))
        XCTAssertEqual(port.written, [40])
    }

    // MARK: - The queue

    private func makeLink(_ ports: [FakePort], patience: TimeInterval = 4) -> MonitorLink {
        MonitorLink(findPorts: { ports }, pause: { _ in }, patience: patience)
    }

    private func ask(_ link: MonitorLink,
                     _ displays: [CGDirectDisplayID: MonitorIdentity])
        -> [CGDirectDisplayID: MonitorAnswer] {
        let answered = expectation(description: "answered")
        var result: [CGDirectDisplayID: MonitorAnswer] = [:]
        link.ask(displays.map { .init(id: $0.key, identity: $0.value) }) {
            XCTAssertTrue(Thread.isMainThread)
            result = $0
            answered.fulfill()
        }
        wait(for: [answered], timeout: 5)
        return result
    }

    func testEachMonitorAnswersForItself() {
        let good = FakePort(dell), quiet = FakePort(lg)
        quiet.replies = []
        let missing = MonitorIdentity(vendor: 3, model: 3, serial: 3)
        XCTAssertEqual(ask(makeLink([quiet, good]), [1: dell, 2: lg, 3: missing]), [
            1: .brightness(DDCBrightness(current: 50, maximum: 100)),
            2: .silent,
            3: .unreachable,
        ])
    }

    func testNoMonitorIsEverSpokenToOnTheMainThread() {
        let port = FakePort(dell)
        let link = makeLink([port])
        _ = ask(link, [1: dell])
        link.setBrightness(20, on: 1)
        waitUntil { port.written.last == 20 }
        XCTAssertFalse(port.wasUsedOnMainThread)
    }

    func testADragSendsTheLastValueAndSkipsWhatItOvertook() {
        let port = FakePort(dell)
        let link = makeLink([port])
        _ = ask(link, [1: dell])

        port.delay = 0.02
        for value in UInt16(0)...100 { link.setBrightness(value, on: 1) }
        waitUntil { port.written.suffix(2) == [100, 100] }
        XCTAssertLessThan(port.written.count, 20, "a hundred values queued one behind another")
    }

    func testAMonitorThatStopsAnsweringIsReported() {
        let port = FakePort(dell)
        let link = makeLink([port])
        _ = ask(link, [1: dell])

        let lost = expectation(description: "lost")
        link.onSilence = {
            XCTAssertEqual($0, 1)
            lost.fulfill()
        }
        port.refusals = .max
        link.setBrightness(20, on: 1)
        wait(for: [lost], timeout: 5)
    }

    func testACallThatNeverReturnsIsNoticedAndNotPiledOnto() {
        let port = FakePort(dell)
        let link = makeLink([port], patience: 0.1)
        _ = ask(link, [1: dell])

        let stuck = expectation(description: "stuck")
        link.onStuck = { stuck.fulfill() }
        let release = DispatchSemaphore(value: 0)
        port.block = release
        link.setBrightness(20, on: 1)
        wait(for: [stuck], timeout: 5)
        link.onStuck = nil

        XCTAssertTrue(link.isStuck)
        XCTAssertEqual(ask(link, [1: dell]), [1: .stuck], "answered at once, not queued")
        link.setBrightness(30, on: 1)

        port.block = nil
        release.signal()
        waitUntil { !link.isStuck }
        XCTAssertFalse(port.written.contains(30))
        XCTAssertEqual(ask(link, [1: dell]),
                       [1: .brightness(DDCBrightness(current: 50, maximum: 100))],
                       "asked properly once the call has come back")
    }

    func testAMonitorThatIsMerelySlowIsNotCalledStuck() {
        let port = FakePort(dell)
        let link = makeLink([port], patience: 0.5)
        _ = ask(link, [1: dell])
        link.onStuck = { XCTFail("it was answering the whole time") }

        port.delay = 0.03
        let end = Date().addingTimeInterval(1.5)
        var value: UInt16 = 0
        while Date() < end {
            value = (value + 1) % 100
            link.setBrightness(value, on: 1)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    // MARK: - What the feature sees

    private let external = ConnectedDisplay(id: 1, name: "Dell", isBuiltIn: false)

    /// No test here lets a display fall to gamma and then sets it: that would dim the real screen.
    private func makeControl(_ ports: [FakePort],
                         identity: MonitorIdentity? = nil, isInHDRMode: Bool = false,
                         readBacklight: @escaping (CGDirectDisplayID) -> Float? = { _ in nil })
        -> BrightnessControl {
        let identity = identity ?? dell
        return BrightnessControl(
            defaults: UserDefaults(suiteName: "displays.\(UUID())")!,
            link: makeLink(ports), readBacklight: readBacklight, identify: { _ in identity },
            isInHDRMode: { _ in isInHDRMode })
    }

    private func ask(_ control: BrightnessControl, _ displays: [ConnectedDisplay]) {
        let answered = expectation(description: "answered")
        control.askMonitors(displays) { answered.fulfill() }
        wait(for: [answered], timeout: 5)
    }

    func testAMonitorThatAnswersGetsARealSlider() {
        let port = FakePort(dell)
        let control = makeControl([port])
        ask(control, [external])
        XCTAssertEqual(control.channel(for: external), .ddc)
        XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.5, accuracy: 1e-6)

        control.setBrightness(0.8, for: external)
        XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.8, accuracy: 1e-6)
        waitUntil { port.written.last == 80 }
    }

    func testAMonitorThatDoesNotAnswerIsDimmedAndSaysWhy() {
        let port = FakePort(dell)
        port.replies = []
        let control = makeControl([port])
        ask(control, [external])
        XCTAssertEqual(control.channel(for: external), .gamma)
        XCTAssertEqual(control.brightness(of: external), 1)
        XCTAssertEqual(control.answer(from: external), .silent)
    }

    func testThereIsNoLevelToShowUntilTheMonitorHasAnswered() {
        // A slider at 100% that jumps to 40% a moment later, under a finger, is worse than none.
        let control = makeControl([FakePort(dell)])
        let answered = expectation(description: "answered")
        control.askMonitors([external]) { answered.fulfill() }
        XCTAssertTrue(control.isWaiting(for: external))
        XCTAssertNil(control.brightness(of: external))
        wait(for: [answered], timeout: 5)
        XCTAssertFalse(control.isWaiting(for: external))
    }

    func testTheBuiltInPanelAndAppleDisplaysAreNeverAskedOverTheCable() {
        let studio = MonitorIdentity(vendor: 1552, model: 1, serial: 1)
        let port = FakePort(studio)
        let builtIn = ConnectedDisplay(id: 2, name: "Built-in", isBuiltIn: true)
        let control = makeControl([port], identity: studio, readBacklight: { _ in 0.7 })
        ask(control, [external, builtIn])
        XCTAssertEqual(control.channel(for: external), .displayServices)
        XCTAssertEqual(control.brightness(of: external), 0.7)
        ask(makeControl([port], identity: studio), [builtIn])
        XCTAssertEqual(port.questions, 0)
    }

    func testAMonitorMacOSClaimsIsAskedAnywayAndItsAnswerWins() {
        // macOS says 100%, the monitor says 50. The monitor is right.
        for hdr in [false, true] {
            let port = FakePort(dell)
            let control = makeControl([port], isInHDRMode: hdr, readBacklight: { _ in 1 })
            ask(control, [external])
            XCTAssertEqual(control.channel(for: external), .ddc)
            XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.5, accuracy: 1e-6)
            control.setBrightness(0.8, for: external)
            waitUntil { port.written.last == 80 }
        }
    }

    func testMacOSsNumberIsNotShownWhileTheMonitorIsBeingAsked() {
        let control = makeControl([FakePort(dell)], readBacklight: { _ in 1 })
        let answered = expectation(description: "answered")
        control.askMonitors([external]) { answered.fulfill() }
        XCTAssertTrue(control.isWaiting(for: external))
        XCTAssertNil(control.brightness(of: external))
        wait(for: [answered], timeout: 5)
        XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.5, accuracy: 1e-6)
    }

    func testASilentMonitorMacOSClaimsKeepsMacOSsSliderOutsideHDR() {
        let port = FakePort(dell)
        port.replies = []
        var backlight: Float = 0.7
        let control = makeControl([port], readBacklight: { _ in backlight > 0 ? backlight : nil })
        ask(control, [external])
        XCTAssertEqual(control.channel(for: external), .displayServices)
        XCTAssertEqual(control.brightness(of: external), 0.7)

        // Turned right down, which reads as no answer, and the panel opened again.
        backlight = 0
        ask(control, [external])
        XCTAssertEqual(control.channel(for: external), .displayServices)
    }

    func testASilentMonitorMacOSClaimsInHDRIsDimmedAndSaysWhy() {
        let port = FakePort(dell)
        port.replies = []
        let control = makeControl([port], isInHDRMode: true, readBacklight: { _ in 0.7 })
        ask(control, [external])
        XCTAssertEqual(control.channel(for: external), .gamma)
        XCTAssertEqual(control.brightness(of: external), 1)
        XCTAssertEqual(control.answer(from: external), .silent)
    }

    func testAClaimedMonitorThatGoesSilentLaterFollowsTheSameRule() {
        for (hdr, expected) in [(false, BrightnessChannel.displayServices), (true, .gamma)] {
            let port = FakePort(dell)
            let control = makeControl([port], isInHDRMode: hdr, readBacklight: { _ in 0.7 })
            ask(control, [external])
            XCTAssertEqual(control.channel(for: external), .ddc)

            let lost = expectation(description: "lost")
            control.onMonitorLost = { lost.fulfill() }
            port.refusals = .max
            control.setBrightness(0.2, for: external)
            wait(for: [lost], timeout: 5)
            XCTAssertEqual(control.channel(for: external), expected)
            XCTAssertEqual(control.answer(from: external), .silent)
        }
    }

    func testAnAnswerOlderThanTheSliderDoesNotDragItBack() {
        let port = FakePort(dell)
        let control = makeControl([port])
        ask(control, [external])

        let answered = expectation(description: "answered")
        control.askMonitors([external]) { answered.fulfill() }
        control.setBrightness(0.9, for: external)
        wait(for: [answered], timeout: 5)
        XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.9, accuracy: 1e-6)
    }

    func testATouchThatChangesNothingDoesNotHideANewerAnswer() {
        // The monitor's own buttons moved it from 50 to 40, and the slider was nudged but not far
        // enough to be a new setting. The monitor is right.
        let port = FakePort(dell)
        let control = makeControl([port])
        ask(control, [external])

        port.replies = [Self.reply(current: 40, maximum: 100)]
        let answered = expectation(description: "answered")
        control.askMonitors([external]) { answered.fulfill() }
        control.setBrightness(0.501, for: external)
        wait(for: [answered], timeout: 5)
        XCTAssertEqual(try XCTUnwrap(control.brightness(of: external)), 0.4, accuracy: 1e-6)
        XCTAssertEqual(port.written, [])
    }

    func testAnAnswerAboutUnpluggedDisplaysIsIgnored() {
        let control = makeControl([FakePort(dell)])
        control.askMonitors([external]) { XCTFail("nobody is waiting for this any more") }
        control.invalidate()
        ask(control, [])
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertNil(control.answer(from: external))
    }

    // MARK: - Plugging a monitor back in

    /// Plugs the monitor in, on a feature that was running without it.
    @MainActor
    private func plugIn(_ ports: @escaping () -> [FakePort], duration: TimeInterval = 5,
                        interval: TimeInterval = 0.02)
        -> DisplaysFeature {
        let link = MonitorLink(findPorts: ports, pause: { _ in })
        let control = BrightnessControl(
            defaults: UserDefaults(suiteName: "displays.\(UUID())")!, link: link,
            readBacklight: { _ in 1 }, identify: { [dell] _ in dell }, isInHDRMode: { _ in true })
        var connected: [ConnectedDisplay] = []
        let feature = DisplaysFeature(control: control, connectedDisplays: { connected },
                                      settling: .init(duration: duration, interval: interval))
        feature.activate()
        connected = [external]
        feature.screensChanged()
        return feature
    }

    @MainActor
    func testAMonitorStillWakingUpIsNotShownAtFull() {
        let port = FakePort(dell)
        port.replies = []
        let feature = plugIn({ [port] })
        defer { feature.deactivate() }
        // Asked, four times over, and asked again.
        waitUntil { port.questions > MonitorConversation.attempts * 2 }
        XCTAssertNil(feature.levels[external.id])
        XCTAssertTrue(feature.isWaiting(for: external))
        XCTAssertEqual(feature.explanation(for: external), "Asking the monitor…")

        port.replies = nil
        waitUntil { feature.levels[self.external.id] == 0.5 }
        XCTAssertEqual(feature.channel(for: external), .ddc)
    }

    @MainActor
    func testAMonitorWhoseConnectionTurnsUpLateIsStillFound() {
        let port = FakePort(dell)
        let lock = NSLock()
        var looks = 0
        let feature = plugIn({
            lock.lock()
            defer { lock.unlock() }
            looks += 1
            return looks > 3 ? [port] : []
        })
        defer { feature.deactivate() }
        waitUntil { feature.levels[self.external.id] != nil }
        XCTAssertEqual(feature.levels[external.id], 0.5)
    }

    @MainActor
    func testAFirstAnswerThatIsWrongIsNeverShown() {
        let port = FakePort(dell)
        port.replies = [Self.reply(current: 100, maximum: 100)]
            + Array(repeating: Self.reply(current: 41, maximum: 100), count: 500)
        let feature = plugIn({ [port] })
        defer { feature.deactivate() }
        var shown: Set<Float> = []
        let watching = feature.$levels.sink { [external] in
            if let level = $0[external.id] { shown.insert(level) }
        }
        defer { watching.cancel() }
        waitUntil { feature.levels[self.external.id] != nil }
        XCTAssertEqual(shown, [0.41])
    }

    @MainActor
    func testReopeningThePanelDoesNotConfirmAWrongAnswer() {
        let port = FakePort(dell)
        port.replies = Array(repeating: Self.reply(current: 100, maximum: 100), count: 500)
        let feature = plugIn({ [port] }, interval: 60)
        defer { feature.deactivate() }
        for asked in 1...3 {
            waitUntil { port.questions >= asked }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            XCTAssertNil(feature.levels[external.id])
            XCTAssertEqual(feature.explanation(for: external), "Asking the monitor…")
            feature.refresh()
        }
    }

    /// Two answers that never agree still have to end in a slider.
    @MainActor
    func testAMonitorThatNeverAgreesWithItselfGetsASliderInTheEnd() {
        let port = FakePort(dell)
        port.replies = (0..<500).map { Self.reply(current: $0 % 2 == 0 ? 30 : 40, maximum: 100) }
        let feature = plugIn({ [port] }, duration: 0.3)
        defer { feature.deactivate() }
        waitUntil { feature.levels[self.external.id] != nil }
        XCTAssertEqual(feature.channel(for: external), .ddc)
    }

    @MainActor
    func testAMonitorThatNeverAnswersIsDimmedInTheEnd() {
        let port = FakePort(dell)
        port.replies = []
        let feature = plugIn({ [port] }, duration: 0.2)
        defer { feature.deactivate() }
        waitUntil { !feature.isWaiting(for: self.external) }
        XCTAssertEqual(feature.channel(for: external), .gamma)
        XCTAssertEqual(feature.levels[external.id], 1)
    }

    func testEveryReasonForDimmingIsExplained() {
        let reasons: [MonitorAnswer] = [.silent, .twins, .stuck, .unsupported, .unreachable]
        let lines = reasons.map { BrightnessChannel.gamma.explanation(after: $0) }
        XCTAssertFalse(lines.contains(nil))
        XCTAssertEqual(Set(lines).count, reasons.count)
        for line in lines { XCTAssertTrue(line?.hasPrefix("Dims the picture") ?? false) }
        XCTAssertNil(BrightnessChannel.ddc.explanation(
            after: .brightness(DDCBrightness(current: 1, maximum: 1))))
    }

    // MARK: - Helpers

    private static func reply(result: UInt8 = 0, control: UInt8 = 0x10,
                              current: UInt16, maximum: UInt16) -> [UInt8] {
        let body: [UInt8] = [0x6E, 0x88, 0x02, result, control, 0x00,
                             UInt8(maximum >> 8), UInt8(maximum & 0xFF),
                             UInt8(current >> 8), UInt8(current & 0xFF)]
        return body + [DDCMessage.checksum(body, seed: 0x50)]
    }

    private static func edid(vendor: UInt16, model: UInt16, serial: UInt32) -> [UInt8] {
        var block = [UInt8](repeating: 0, count: 128)
        block.replaceSubrange(0..<8, with: [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00])
        block[8] = UInt8(vendor >> 8)
        block[9] = UInt8(vendor & 0xFF)
        block[10] = UInt8(model & 0xFF)
        block[11] = UInt8(model >> 8)
        for byte in 0..<4 { block[12 + byte] = UInt8(truncatingIfNeeded: serial >> (8 * byte)) }
        block[127] = 0 &- block.reduce(UInt8(0), &+)
        return block
    }

    private func waitUntil(_ condition: @escaping () -> Bool,
                           file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < deadline else { return XCTFail("timed out", file: file, line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// A monitor that does what it is told, including misbehave.
    private final class FakePort: MonitorPort {
        let identity: MonitorIdentity
        private let lock = NSLock()

        private var _replies: [[UInt8]?]?
        private var _refusals = 0
        private var _delay: TimeInterval = 0
        private var _block: DispatchSemaphore?
        private var _written: [UInt16] = []
        private var _questions = 0
        private var _usedOnMain = false

        init(_ identity: MonitorIdentity) { self.identity = identity }

        /// Used up in order. Nil, the default, is a monitor at 50 of 100 that always answers; an
        /// empty list is one that never does.
        var replies: [[UInt8]?]? {
            get { locked { _replies } }
            set { locked { _replies = newValue } }
        }
        /// How many writes to refuse before accepting one.
        var refusals: Int {
            get { locked { _refusals } }
            set { locked { _refusals = newValue } }
        }
        var delay: TimeInterval {
            get { locked { _delay } }
            set { locked { _delay = newValue } }
        }
        /// Writes wait on this, and so does the queue behind them.
        var block: DispatchSemaphore? {
            get { locked { _block } }
            set { locked { _block = newValue } }
        }
        var written: [UInt16] { locked { _written } }
        var questions: Int { locked { _questions } }
        var wasUsedOnMainThread: Bool { locked { _usedOnMain } }

        func send(_ frame: [UInt8]) -> Bool {
            let onMain = Thread.isMainThread
            if let block { block.wait() }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            return locked {
                _usedOnMain = _usedOnMain || onMain
                guard _refusals == 0 else {
                    _refusals -= 1
                    return false
                }
                _written.append(UInt16(frame[4]) << 8 | UInt16(frame[5]))
                return true
            }
        }

        func exchange(_ frame: [UInt8], replyLength: Int) -> [UInt8]? {
            let onMain = Thread.isMainThread
            return locked {
                _usedOnMain = _usedOnMain || onMain
                _questions += 1
                guard var scripted = _replies else {
                    return MonitorBrightnessTests.reply(current: 50, maximum: 100)
                }
                guard !scripted.isEmpty else { return nil }
                let next = scripted.removeFirst()
                _replies = scripted
                return next
            }
        }

        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }
    }
}
