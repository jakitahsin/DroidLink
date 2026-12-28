// Draws the app icon at every size macOS needs.
// Usage: swift Scripts/generate-app-icon.swift macOS/DroidLink/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
let accent = NSColor(srgbRed: 0.18, green: 0.48, blue: 0.92, alpha: 1)

for pixels in [16, 32, 64, 128, 256, 512, 1024] {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

    // Apple's icon grid: the shape fills 824 of 1024 points.
    let inset = Double(pixels) * 100 / 1024
    let unit = (Double(pixels) - 2 * inset) / 100
    func shape(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) -> NSBezierPath {
        let rect = NSRect(x: inset + x * unit, y: inset + (100 - y - height) * unit,
                          width: width * unit, height: height * unit)
        return NSBezierPath(roundedRect: rect, xRadius: radius * unit, yRadius: radius * unit)
    }
    accent.setFill()
    NSColor.white.setStroke()
    shape(0, 0, 100, 100, 23).fill()
    let display = shape(19, 27, 54, 39, 6)
    display.lineWidth = 6.5 * unit
    display.stroke()
    shape(51, 38, 34, 48, 11).fill()
    NSColor.white.setFill()
    shape(56, 43, 24, 38, 6).fill()

    NSGraphicsContext.restoreGraphicsState()
    let png = bitmap.representation(using: .png, properties: [:])!
    try png.write(to: folder.appending(path: "icon_\(pixels).png"))
}
