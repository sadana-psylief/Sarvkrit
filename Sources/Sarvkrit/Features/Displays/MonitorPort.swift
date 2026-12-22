import Foundation

/// A way to pass bytes to one monitor. Apple silicon and Intel each have their own.
///
/// Every call here blocks, and on a bad cable or a confused monitor may block for a long time.
/// **Never from the main thread**: the event tap's run loop lives there. `MonitorLink` is the only
/// caller, on its own queue.
protocol MonitorPort: AnyObject {
    var identity: MonitorIdentity { get }
    /// Sends a frame that expects no answer. False if the monitor did not acknowledge it.
    func send(_ frame: [UInt8]) -> Bool
    /// Sends a frame and collects the answer. Nil if either half failed.
    func exchange(_ frame: [UInt8], replyLength: Int) -> [UInt8]?
}

/// Asks and tells one monitor about its brightness, allowing for how unreliable they are.
///
/// Monitors drop messages. The processor listening at the other end is also drawing the menu,
/// watching the buttons and negotiating the signal, and a first question that goes unanswered is
/// ordinary. So everything is tried a few times, with the pause the standard asks for in between.
struct MonitorConversation {
    enum Answer: Equatable {
        case value(DDCBrightness)
        case unsupported
        case silence
    }

    static let attempts = 4
    /// DDC/CI asks a host to leave a monitor alone for 50 ms after setting something.
    static let gap: TimeInterval = 0.05

    let port: MonitorPort
    /// Injected so that a test of the retries does not have to sit through them.
    var pause: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }

    func brightness() -> Answer {
        for attempt in 1...Self.attempts {
            if attempt > 1 { pause(Self.gap) }
            guard let bytes = port.exchange(
                DDCMessage.readBrightness(), replyLength: DDCMessage.replyLength) else { continue }
            switch DDCMessage.parse(bytes) {
            case .value(let brightness): return .value(brightness)
            case .unsupported: return .unsupported
            case .garbled: continue
            }
        }
        return .silence
    }

    /// Whether the monitor acknowledged. It is not proof that anything changed: a monitor in HDR
    /// mode, or in a picture preset that locks brightness, acknowledges and does nothing.
    func setBrightness(_ value: UInt16) -> Bool {
        let frame = DDCMessage.writeBrightness(value)
        for _ in 1...Self.attempts {
            let acknowledged = port.send(frame)
            pause(Self.gap)
            if acknowledged { return true }
        }
        return false
    }
}
