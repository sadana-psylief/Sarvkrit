import Foundation

/// The bytes of a conversation with a monitor about its brightness. No hardware in here.
///
/// DDC/CI is a small protocol that runs over the video cable: the Mac asks for a numbered control
/// and the monitor answers with its present value and its maximum. Brightness is control 0x10
/// ("luminance" in the MCCS standard). Everything here is arithmetic on bytes, so a monitor that
/// answers badly can be a row in a test rather than something to go and borrow.
enum DDCMessage {
    /// Control 0x10. The backlight on an LCD, the overall level on an OLED.
    static let brightness: UInt8 = 0x10

    /// Who is speaking, first on every frame. The monitor includes it in the checksum even where
    /// the transport carries it separately.
    static let hostAddress: UInt8 = 0x51
    /// The monitor's address as DDC/CI writes it, with the read/write bit. The I²C calls on Apple
    /// silicon want it without: `0x6E >> 1`.
    static let monitorAddress: UInt8 = 0x6E
    /// What a reply's checksum starts from: the host's address as the monitor sees it.
    private static let replySeed: UInt8 = 0x50

    /// How long a brightness reply is, checksum included.
    static let replyLength = 11

    // MARK: - Asking

    static func readBrightness() -> [UInt8] {
        frame([0x01, brightness])
    }

    static func writeBrightness(_ value: UInt16) -> [UInt8] {
        frame([0x03, brightness, UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    private static func frame(_ body: [UInt8]) -> [UInt8] {
        let unsigned = [hostAddress, 0x80 | UInt8(body.count)] + body
        return unsigned + [checksum(unsigned, seed: monitorAddress)]
    }

    static func checksum(_ bytes: [UInt8], seed: UInt8) -> UInt8 {
        bytes.reduce(seed, ^)
    }

    // MARK: - Answers

    enum Reply: Equatable {
        case value(DDCBrightness)
        /// The monitor understood, and has no such control. Asking again gets the same answer.
        case unsupported
        /// Not an answer to this question: silence, an echo of the request, or a damaged reply.
        /// Worth asking again.
        case garbled
    }

    /// Reads a reply, and believes it only if every fixed part of it is right.
    ///
    /// Strict on purpose. A bus with nobody on it reads back as all zeros or all ones, and some
    /// adapters echo the request. Accepting either would put up a slider that looks like a real
    /// brightness control and moves nothing.
    static func parse(_ bytes: [UInt8]) -> Reply {
        guard bytes.count >= replyLength else { return .garbled }
        var reply = Array(bytes.prefix(replyLength))
        // Some LG monitors put the host's address where the length belongs, and work out the
        // checksum as if they hadn't.
        if reply[1] == hostAddress { reply[1] = 0x88 }
        guard reply[0] == monitorAddress,
              reply[1] == 0x88,
              reply[2] == 0x02,
              reply[4] == brightness,
              reply[10] == checksum(Array(reply.dropLast()), seed: replySeed)
        else { return .garbled }

        switch reply[3] {
        case 0x00: break
        case 0x01: return .unsupported
        default: return .garbled
        }

        let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
        let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
        // A control whose maximum is zero has no range to slide along, and dividing by it is how
        // that would show up.
        guard maximum > 0 else { return .unsupported }
        return .value(DDCBrightness(current: min(current, maximum), maximum: maximum))
    }
}

/// A monitor's brightness in its own units, which are usually but not always 0 to 100.
struct DDCBrightness: Equatable {
    var current: UInt16
    var maximum: UInt16

    var fraction: Float { Float(current) / Float(maximum) }

    /// The nearest setting this monitor actually has.
    func raw(for fraction: Float) -> UInt16 {
        UInt16((min(1, max(0, fraction)) * Float(maximum)).rounded())
    }
}
