import Foundation
import IOKit

/// A monitor on an Apple silicon Mac, reached through `IOAVService`.
///
/// **Private API**, resolved with `dlsym` for the same reasons as the temperature sensors: it is
/// undocumented but unprivileged, with no root and no prompt, and a macOS release that removes it
/// leaves these monitors dimming the picture instead of stopping Sarvkrit from launching. The
/// public I²C calls that Intel Macs use have nothing behind them on Apple silicon.
final class AVServicePort: MonitorPort {
    let identity: MonitorIdentity
    private let service: AnyObject
    private let symbols: Symbols

    private init(identity: MonitorIdentity, service: AnyObject, symbols: Symbols) {
        self.identity = identity
        self.service = service
        self.symbols = symbols
    }

    // MARK: - The private surface

    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?
    private typealias ReadI2C = @convention(c)
        (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias WriteI2C = @convention(c)
        (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private struct Symbols {
        let create: Create
        let read: ReadI2C
        let write: WriteI2C
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen(
            "/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
        guard let create = dlsym(handle, "IOAVServiceCreateWithService"),
              let read = dlsym(handle, "IOAVServiceReadI2C"),
              let write = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return Symbols(create: unsafeBitCast(create, to: Create.self),
                       read: unsafeBitCast(read, to: ReadI2C.self),
                       write: unsafeBitCast(write, to: WriteI2C.self))
    }()

    private static let monitorChip = UInt32(DDCMessage.monitorAddress >> 1)
    /// Where every monitor keeps its EDID.
    private static let edidChip: UInt32 = 0x50

    // MARK: - Talking

    func send(_ frame: [UInt8]) -> Bool {
        // The first byte of the frame is the host's address, which this call takes separately.
        guard let host = frame.first else { return false }
        var body = Array(frame.dropFirst())
        let count = UInt32(body.count)
        return body.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return false }
            return symbols.write(
                service, Self.monitorChip, UInt32(host), base, count) == KERN_SUCCESS
        }
    }

    func exchange(_ frame: [UInt8], replyLength: Int) -> [UInt8]? {
        guard send(frame) else { return nil }
        // The monitor needs time to compose an answer. Read too early and it hands back zeros.
        Thread.sleep(forTimeInterval: MonitorConversation.gap)
        return Self.read(symbols, service, chip: Self.monitorChip, count: replyLength)
    }

    private static func read(_ symbols: Symbols, _ service: AnyObject,
                             chip: UInt32, count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        let result = bytes.withUnsafeMutableBytes { buffer -> IOReturn in
            guard let base = buffer.baseAddress else { return KERN_FAILURE }
            return symbols.read(service, chip, 0, base, UInt32(count))
        }
        return result == KERN_SUCCESS ? bytes : nil
    }

    // MARK: - Finding them

    /// Every external monitor this Mac can talk to. Empty on Intel, where no such service exists.
    static func all() -> [MonitorPort] {
        guard let symbols else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var found: [MonitorPort] = []
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { break }
            defer { IOObjectRelease(entry) }
            if let port = Self.port(for: entry, using: symbols) { found.append(port) }
        }
        return found
    }

    private static func port(for entry: io_service_t, using symbols: Symbols) -> MonitorPort? {
        // The built-in panel has one of these too, and it is not a monitor to be talked to.
        guard string("Location", of: entry) == "External",
              !isBehindHDMIConverter(entry),
              let service = symbols.create(kCFAllocatorDefault, entry)?.takeRetainedValue()
        else { return nil }

        // Twice, because a monitor that is still waking can miss the first.
        for _ in 1...2 {
            if let edid = read(symbols, service, chip: edidChip, count: MonitorIdentity.edidLength),
               let identity = MonitorIdentity(edid: edid) {
                return AVServicePort(identity: identity, service: service, symbols: symbols)
            }
            Thread.sleep(forTimeInterval: MonitorConversation.gap)
        }
        return nil
    }

    /// Whether this is the HDMI socket on an M1 Mac or the entry-level M2 mini.
    ///
    /// Those sockets are fed by a DisplayPort-to-HDMI converter chip which does not pass these
    /// messages through in the ordinary way. Other tools found that trying regardless made some
    /// monitors misbehave, so nothing is sent at all: the monitor dims instead. There is a known
    /// alternative address for that chip, left for someone with the hardware to add.
    private static func isBehindHDMIConverter(_ entry: io_service_t) -> Bool {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(parent) }
        return string("EPICProviderClass", of: parent) == "AppleDCPMCDP29XX"
    }

    private static func string(_ key: String, of entry: io_registry_entry_t) -> String? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
    }
}
