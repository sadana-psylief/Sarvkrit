import SwiftUI

/// The one line Sarvkrit is recognised by: down one side, along the bottom and up the other.
///
/// An open path that starts at the top left, so `trim(from: 0, to: 0.4)` is a meter at 40%. In a
/// rectangle with almost no height it is a straight line, which is how it looks where there is no notch.
struct RimShape: Shape {
    var radius: CGFloat = Theme.Radius.rim

    private static let shallowest: CGFloat = 3

    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Too shallow for corners. Drawing them anyway leaves a hook at each end of the line.
        guard rect.height >= Self.shallowest else {
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            return path
        }
        let radius = min(radius, rect.height, rect.width / 2)
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
        path.addArc(center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius), radius: radius,
                    startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), radius: radius,
                    startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
