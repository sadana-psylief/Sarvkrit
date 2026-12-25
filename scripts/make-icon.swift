// Renders Sarvkrit's app icon into the asset catalog.
//
//     swift Scripts/make-icon.swift [output folder]
//
// The mark is one line that never lifts: the same line the app draws round the notch, in the same
// marigold, on the same warm dark. The menu bar keeps the system's ⌘ symbol as a template image.
import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Sources/Sarvkrit/Resources/Assets.xcassets/AppIcon.appiconset"

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func colour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// The looped square as a single closed line, `extent` wide and centred on the origin.
func loop(extent: CGFloat) -> CGPath {
    // The loops are a little smaller than the square between them, as in the system's own symbol.
    let half = extent * 0.18, radius = (extent / 2 - half) / 2, out = half + radius
    let path = CGMutablePath()
    path.move(to: CGPoint(x: half, y: -out))
    // Each corner goes the long way round, three quarters of a circle.
    for (x, y, start) in [(1.0, 1.0, 180.0), (-1, 1, 270), (-1, -1, 0), (1, -1, 90)] {
        let from = CGFloat(start) * .pi / 180
        path.addArc(center: CGPoint(x: CGFloat(x) * out, y: CGFloat(y) * out), radius: radius,
                    startAngle: from, endAngle: from - 1.5 * .pi, clockwise: true)
    }
    path.closeSubpath()
    return path
}

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    // macOS app icons carry their own shape and sit inset inside the canvas.
    let inset = s * 0.0977
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.2237
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.drawLinearGradient(
        CGGradient(colorsSpace: sRGB, colors: [colour(0x3A302A), colour(0x171311)] as CFArray,
                   locations: [0, 1])!,
        start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY),
        options: [])
    ctx.restoreGState()

    // A hairline round the edge, so the dark shape still has one on a dark Dock.
    let hairline = max(1, s * 0.004)
    ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: hairline / 2, dy: hairline / 2),
                       cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.setStrokeColor(colour(0xFFF3E2, 0.16))
    ctx.setLineWidth(hairline)
    ctx.strokePath()

    // Thin where there is room for it. Below 64 pixels a thin line turns to mush, so it gains weight.
    let weight: CGFloat = size <= 16 ? 0.105 : size <= 32 ? 0.085 : size <= 64 ? 0.066 : size <= 128 ? 0.05 : 0.04
    let line = loop(extent: rect.width * (size <= 32 ? 0.62 : 0.56))
        .copy(strokingWithWidth: rect.width * weight, lineCap: .round, lineJoin: .round, miterLimit: 1)
    ctx.translateBy(x: s / 2, y: s / 2)
    ctx.addPath(line)
    ctx.clip()
    ctx.drawLinearGradient(
        CGGradient(colorsSpace: sRGB, colors: [colour(0xFFC06B), colour(0xE98A2B)] as CFArray,
                   locations: [0, 1])!,
        start: CGPoint(x: -rect.width * 0.28, y: rect.width * 0.28),
        end: CGPoint(x: rect.width * 0.28, y: -rect.width * 0.28),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    guard let image = ctx.makeImage() else { return nil }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
}

let sizes = [16, 32, 64, 128, 256, 512, 1024]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for size in sizes {
    guard let data = renderIcon(size: size) else {
        FileHandle.standardError.write("failed to render \(size)\n".data(using: .utf8)!)
        exit(1)
    }
    let path = "\(outDir)/icon_\(size).png"
    try! data.write(to: URL(fileURLWithPath: path))
    print("wrote \(path)")
}
