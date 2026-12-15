import AppKit

let scale = Int(CommandLine.arguments[1])!
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let width = 720 * scale
let height = 420 * scale
let baseFont = NSFont.systemFont(ofSize: 65 * CGFloat(scale), weight: .heavy)
let rounded = baseFont.fontDescriptor.withDesign(.rounded)
let font = rounded.flatMap { NSFont(descriptor: $0, size: baseFont.pointSize) } ?? baseFont
let title = NSAttributedString(string: "BarKit", attributes: [
    .font: font,
    .foregroundColor: NSColor.white,
    .kern: -1.2 * CGFloat(scale)
])
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0
)!
let context = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
NSColor.black.setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
let x = (CGFloat(width) - title.size().width) / 2
title.draw(at: CGPoint(x: x, y: CGFloat(323 * scale)))
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: output)
