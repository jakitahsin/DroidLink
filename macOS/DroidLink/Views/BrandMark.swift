import SwiftUI

/// A phone overlapping a Mac display. Scripts/generate-app-icon.swift draws the same shapes.
struct BrandMark: View {
    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / 100
            func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
                CGRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit)
            }
            func rounded(_ rect: CGRect, _ radius: Double) -> Path {
                Path(roundedRect: rect, cornerRadius: radius * unit, style: .continuous)
            }
            context.fill(rounded(rect(0, 0, 100, 100), 23), with: .color(.accentColor))
            context.stroke(rounded(rect(19, 27, 54, 39), 6), with: .color(.white), lineWidth: 6.5 * unit)
            // An accent-coloured edge separates the phone from the display behind it.
            context.fill(rounded(rect(51, 38, 34, 48), 11), with: .color(.accentColor))
            context.fill(rounded(rect(56, 43, 24, 38), 6), with: .color(.white))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
