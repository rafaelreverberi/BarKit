import AppKit
import CoreText
import SwiftUI

private struct WordmarkShape: Shape {
    let outline: Path

    func path(in rect: CGRect) -> Path {
        let bounds = outline.boundingRect
        let transform = CGAffineTransform(
            a: 1, b: 0, c: 0, d: 1,
            tx: rect.midX - bounds.midX, ty: rect.midY - bounds.midY
        )
        return outline.applying(transform)
    }

    static func roundedBarKit() -> Self {
        let base = NSFont.systemFont(ofSize: 65, weight: .heavy)
        let font = base.fontDescriptor.withDesign(.rounded)
            .flatMap { NSFont(descriptor: $0, size: base.pointSize) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: "BarKit", attributes: [.font: font, .kern: -1.2]
        ))
        let outline = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                if let contour = CTFontCreatePathForGlyph(font, glyph, nil) {
                    outline.addPath(contour, transform: CGAffineTransform(
                        a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: -position.y
                    ))
                }
            }
        }
        return Self(outline: Path(outline))
    }
}

private struct InstallerArtwork: View {
    let backdrop: NSImage
    let wordmark = WordmarkShape.roundedBarKit()

    var body: some View {
        ZStack(alignment: .top) {
            Image(nsImage: backdrop)
                .resizable()
                .frame(width: 720, height: 420)

            Color.clear
                .frame(width: 240, height: 76)
                .glassEffect(.clear, in: wordmark)
                .opacity(0.86)
                .padding(.top, 22)
        }
        .environment(\.colorScheme, .dark)
    }
}

private final class ArtworkWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@main
struct GlassWordmarkRenderer {
    @MainActor
    static func main() throws {
        guard CommandLine.arguments.count == 2,
              let backdrop = NSImage(contentsOfFile: CommandLine.arguments[1]) else {
            throw CocoaError(.fileReadInvalidFileName)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = ArtworkWindow(
            contentRect: CGRect(x: 0, y: 0, width: 720, height: 420),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.contentView = NSHostingView(rootView: InstallerArtwork(backdrop: backdrop))
        window.hasShadow = false
        window.center()
        app.activate()
        window.makeKeyAndOrderFront(nil)
        print(window.windowNumber)
        fflush(stdout)
        withExtendedLifetime(window) { app.run() }
    }
}
