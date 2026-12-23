import Foundation

/// How a picked colour is written on the clipboard.
///
/// Pure, so each format is a table of cases. Every one starts from the same whole 0–255 values, so
/// a colour copied as HEX and again as RGB is the same colour.
enum ColourFormat: String, CaseIterable, Identifiable {
    case hex
    case rgb
    case hsl
    case swiftUI

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hex: return "HEX"
        case .rgb: return "RGB"
        case .hsl: return "HSL"
        case .swiftUI: return "SwiftUI"
        }
    }

    func string(for colour: RGBAColour) -> String {
        let (r, g, b) = colour.bytes
        switch self {
        case .hex:
            return String(format: "#%02X%02X%02X", r, g, b)
        case .rgb:
            return "rgb(\(r), \(g), \(b))"
        case .hsl:
            let (h, s, l) = Self.hsl(r, g, b)
            return "hsl(\(h), \(s)%, \(l)%)"
        case .swiftUI:
            func part(_ value: Int) -> String { String(format: "%.3f", Double(value) / 255) }
            return "Color(red: \(part(r)), green: \(part(g)), blue: \(part(b)))"
        }
    }

    private static func hsl(_ r: Int, _ g: Int, _ b: Int) -> (Int, Int, Int) {
        let (r, g, b) = (Double(r) / 255, Double(g) / 255, Double(b) / 255)
        let high = max(r, g, b), low = min(r, g, b)
        let spread = high - low
        let lightness = (high + low) / 2
        guard spread > 0 else { return (0, 0, Int((lightness * 100).rounded())) }

        let saturation = spread / (1 - abs(2 * lightness - 1))
        let sixth: Double
        if high == r {
            sixth = ((g - b) / spread).truncatingRemainder(dividingBy: 6)
        } else if high == g {
            sixth = (b - r) / spread + 2
        } else {
            sixth = (r - g) / spread + 4
        }
        // 359.6 rounds to 360, which is the same hue as 0.
        let hue = (Int((sixth * 60).rounded()) + 360) % 360
        return (hue, Int((saturation * 100).rounded()), Int((lightness * 100).rounded()))
    }
}

extension RGBAColour {
    /// Each part as 0–255. A colour outside sRGB, which a wide-colour display can show, is moved to
    /// the nearest edge rather than wrapping round.
    var bytes: (Int, Int, Int) {
        func byte(_ value: Double) -> Int { Int((min(1, max(0, value)) * 255).rounded()) }
        return (byte(r), byte(g), byte(b))
    }
}
