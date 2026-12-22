import CoreGraphics
import Foundation
import os

/// What came of asking a monitor about its brightness.
enum MonitorAnswer: Equatable {
    case brightness(DDCBrightness)
    /// It answered, and has no brightness control to offer.
    case unsupported
    /// There is a way to reach it and nothing came back.
    case silent
    /// Another monitor describes itself identically, so there is no telling which is which.
    case twins
    /// No way to reach it: a DisplayLink dock, AirPlay, Sidecar, or a socket that is left alone.
    case unreachable
    /// The connection itself has stopped returning. See `MonitorLink.isStuck`.
    case stuck
}

/// Everything that touches a monitor over the cable, on one queue, one message at a time.
///
/// Three things here are load-bearing:
///
/// **Nothing waits on the main thread.** Each message takes tens of milliseconds when it works, and
/// the event tap's run loop is on the main thread, so waiting there would be felt as lag in
/// whatever is being typed.
///
/// **A drag sends the latest value, not every value.** A slider produces far more values than a
/// monitor can take, and queueing them all would leave the screen still catching up seconds after
/// the finger has stopped. Anything a newer value has overtaken is dropped.
///
/// **A call that never returns cannot be cancelled.** This is the failure that kept DDC out of
/// Sarvkrit at first: some monitors hang the bus instead of reporting an error, and there is no
/// call that interrupts it. What can be done is to notice, stop sending, and let the panel go back
/// to dimming, which does not use the cable. One queue means one stuck thread at worst.
///
/// Call everything from the main thread. Callbacks arrive there too.
final class MonitorLink {
    private let findPorts: () -> [MonitorPort]
    private let pause: (TimeInterval) -> Void
    private let patience: TimeInterval
    private let queue = DispatchQueue(
        label: "\(AppIdentity.bundleID).monitors", qos: .userInitiated)
    private static let log = Logger(subsystem: AppIdentity.logSubsystem, category: "Displays")

    /// A monitor that had been answering has stopped.
    var onSilence: ((CGDirectDisplayID) -> Void)?
    /// The queue has stopped moving. Every monitor is out of reach until it starts again.
    var onStuck: (() -> Void)?

    /// Touched only on `queue`.
    private var conversations: [CGDirectDisplayID: MonitorConversation] = [:]

    // Shared between the main thread and `queue`, under `lock`.
    private let lock = NSLock()
    private var waiting: [CGDirectDisplayID: UInt16] = [:]
    private var isDraining = false
    private var jobs = 0
    /// Goes up each time something on `queue` finishes. If it stands still while there are jobs,
    /// the thing in hand is not coming back.
    private var progress = 0
    private var isWatching = false
    private var stuck = false

    /// - Parameter patience: how long a single exchange may take before the link is called stuck.
    ///   Four attempts at a silent monitor come to well under a second.
    init(findPorts: @escaping () -> [MonitorPort] = { AVServicePort.all() + FramebufferPort.all() },
         pause: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
         patience: TimeInterval = 4) {
        self.findPorts = findPorts
        self.pause = pause
        self.patience = patience
    }

    var isStuck: Bool { locked { stuck } }

    // MARK: - Asking

    /// Finds the monitors and asks each for its brightness.
    ///
    /// While the link is stuck this answers at once, without adding to a queue that is not moving.
    func ask(_ displays: [MonitorMatching.Display],
             completion: @escaping ([CGDirectDisplayID: MonitorAnswer]) -> Void) {
        guard !isStuck else {
            var answers: [CGDirectDisplayID: MonitorAnswer] = [:]
            for display in displays { answers[display.id] = .stuck }
            return completion(answers)
        }
        enqueue { [weak self] in
            guard let self else { return }
            let answers = self.answers(from: displays)
            DispatchQueue.main.async { completion(answers) }
        }
    }

    private func answers(
        from displays: [MonitorMatching.Display]) -> [CGDirectDisplayID: MonitorAnswer] {
        conversations.removeAll()
        let ports = findPorts()
        noteProgress()

        let matches = MonitorMatching.pair(displays, with: ports.map(\.identity))
        var answers: [CGDirectDisplayID: MonitorAnswer] = [:]
        for display in displays {
            switch matches[display.id] {
            case nil: answers[display.id] = .unreachable
            case .twins?: answers[display.id] = .twins
            case .port(let index)?:
                let conversation = MonitorConversation(port: ports[index], pause: pause)
                switch conversation.brightness() {
                case .value(let brightness):
                    conversations[display.id] = conversation
                    answers[display.id] = .brightness(brightness)
                case .unsupported: answers[display.id] = .unsupported
                case .silence: answers[display.id] = .silent
                }
                noteProgress()
            }
        }
        return answers
    }

    // MARK: - Telling

    /// Sets a monitor's brightness, in its own units, as soon as it is free to listen.
    func setBrightness(_ value: UInt16, on id: CGDirectDisplayID) {
        let needsDrain: Bool = locked {
            guard !stuck else { return false }
            waiting[id] = value
            guard !isDraining else { return false }
            isDraining = true
            return true
        }
        if needsDrain { enqueue { [weak self] in self?.drain() } }
    }

    private func drain() {
        while let (id, value) = nextWaiting() {
            guard let conversation = conversations[id] else { continue }
            if conversation.setBrightness(value) {
                noteProgress()
                // Said twice once the drag has settled. Some monitors acknowledge a message and
                // lose it, and the last value is the one that has to stick.
                if !locked({ waiting[id] != nil }) { _ = conversation.setBrightness(value) }
            } else {
                Self.log.notice("a monitor stopped answering; dimming the picture instead")
                conversations[id] = nil
                DispatchQueue.main.async { [weak self] in self?.onSilence?(id) }
            }
            noteProgress()
        }
    }

    private func nextWaiting() -> (CGDirectDisplayID, UInt16)? {
        locked {
            guard let next = waiting.popFirst() else {
                isDraining = false
                return nil
            }
            return (next.key, next.value)
        }
    }

    /// Lets go of every monitor. Their brightness stays where it was put.
    func disconnect() {
        locked { waiting.removeAll() }
        guard !isStuck else { return }
        enqueue { [weak self] in self?.conversations.removeAll() }
    }

    // MARK: - Noticing a call that never returns

    private func enqueue(_ job: @escaping () -> Void) {
        // The mark is taken before the job can start. Taken after, a quick job could already have
        // moved it, and the next one would look as if it had been stuck since then.
        let mark: Int? = locked {
            jobs += 1
            guard !isWatching else { return nil }
            isWatching = true
            return progress
        }
        queue.async { [weak self] in
            job()
            self?.finishJob()
        }
        if let mark { watch(from: mark) }
    }

    private func finishJob() {
        locked {
            jobs -= 1
            progress += 1
            // It came back after all. The next question will be asked properly.
            if stuck {
                stuck = false
                Self.log.notice("the monitor connection is moving again")
            }
        }
    }

    private func noteProgress() {
        locked { progress += 1 }
    }

    /// One watcher at a time, for as long as there is something to watch.
    private func watch(from mark: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self else { return }
            enum Verdict { case idle, moving(Int), stuck }
            let verdict: Verdict = self.locked {
                if self.jobs > 0, self.progress != mark { return .moving(self.progress) }
                self.isWatching = false
                guard self.jobs > 0 else { return .idle }
                self.stuck = true
                self.waiting.removeAll()
                return .stuck
            }
            switch verdict {
            case .idle: break
            case .moving(let mark): self.watch(from: mark)
            case .stuck:
                Self.log.error("a monitor call has not returned; dimming the picture instead")
                self.onStuck?()
            }
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
