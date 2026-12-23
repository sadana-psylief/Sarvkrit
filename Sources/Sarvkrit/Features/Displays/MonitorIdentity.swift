import CoreGraphics
import Foundation

/// Who made a monitor, which model it is, and which one of them this is.
///
/// Core Graphics knows displays by ID and the cable knows them by what they say about themselves.
/// Nothing public joins the two, so these three numbers, which both sides report, are the join.
struct MonitorIdentity: Hashable {
    var vendor: UInt32
    var model: UInt32
    /// Zero where the maker left it blank, which plenty do.
    var serial: UInt32

    init(vendor: UInt32, model: UInt32, serial: UInt32) {
        self.vendor = vendor
        self.model = model
        self.serial = serial
    }

    /// What macOS says about a display it is driving.
    init(display id: CGDirectDisplayID) {
        self.init(vendor: CGDisplayVendorNumber(id),
                  model: CGDisplayModelNumber(id),
                  serial: CGDisplaySerialNumber(id))
    }

    /// Apple's maker number, as Core Graphics reports it.
    static let appleVendor: UInt32 = 0x0610

    var isApple: Bool { vendor == Self.appleVendor }

    static let edidLength = 128

    /// What a monitor says about itself: the first block of its EDID.
    ///
    /// Nil unless the fixed header and the block's checksum are both right. A half-read block would
    /// otherwise produce an identity that belongs to no monitor, or worse, to a different one.
    init?(edid bytes: [UInt8]) {
        guard bytes.count >= Self.edidLength else { return nil }
        let block = Array(bytes.prefix(Self.edidLength))
        guard Array(block.prefix(8)) == [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00],
              block.reduce(UInt8(0), &+) == 0
        else { return nil }

        // The maker is stored high byte first and everything after it low byte first.
        self.init(vendor: UInt32(block[8]) << 8 | UInt32(block[9]),
                  model: UInt32(block[11]) << 8 | UInt32(block[10]),
                  serial: block[12...15].reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
    }
}

/// Works out which port leads to which display.
///
/// The failure this exists to avoid is moving the wrong monitor: the slider says one name and a
/// different screen goes dark. So a display is paired only when there is exactly one candidate on
/// each side, and anything less certain is left to dimming, which goes by display ID and cannot
/// miss.
enum MonitorMatching {
    enum Match: Equatable {
        /// An index into the ports that were offered.
        case port(Int)
        /// Two or more monitors that describe themselves identically.
        case twins
    }

    struct Display: Equatable {
        var id: CGDirectDisplayID
        var identity: MonitorIdentity
    }

    /// A display missing from the result has no port at all, which is what a DisplayLink dock,
    /// AirPlay and Sidecar all look like from here.
    static func pair(_ displays: [Display],
                     with ports: [MonitorIdentity]) -> [CGDirectDisplayID: Match] {
        var matches: [CGDirectDisplayID: Match] = [:]
        var freePorts = Set(ports.indices)

        // Exact first, serial number included, so that two of the same model are told apart
        // whenever their makers made that possible.
        for display in displays {
            let candidates = ports.indices.filter { ports[$0] == display.identity }
            let rivals = displays.filter { $0.identity == display.identity }
            guard candidates.count == 1, rivals.count == 1 else { continue }
            matches[display.id] = .port(candidates[0])
            freePorts.remove(candidates[0])
        }

        // Then by model alone, and only where one side left the serial blank. Two serials that are
        // both present and disagree are two different monitors, however alike they are.
        let unmatched = displays.filter { matches[$0.id] == nil }
        for display in unmatched {
            let candidates = freePorts.filter { couldBeSame(ports[$0], display.identity) }
            guard !candidates.isEmpty else { continue }
            let rivals = unmatched.filter { other in
                candidates.contains { couldBeSame(ports[$0], other.identity) }
            }
            if candidates.count == 1, rivals.count == 1, let only = candidates.first {
                matches[display.id] = .port(only)
            } else {
                matches[display.id] = .twins
            }
        }
        return matches
    }

    private static func couldBeSame(_ a: MonitorIdentity, _ b: MonitorIdentity) -> Bool {
        guard a.vendor == b.vendor, a.model == b.model else { return false }
        return a.serial == b.serial || a.serial == 0 || b.serial == 0
    }
}
