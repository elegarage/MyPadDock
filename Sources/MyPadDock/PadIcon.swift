import AppKit

/// Icône de la version custom sur l'écran d'accueil de l'iPad : celle de dustyPad, avec un gros point cyan en bas au milieu.
enum PadIcon {
    static let png: Data = draw(pixels: 180)

    private static func draw(pixels: Int) -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: rep) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context

        func gray(_ white: CGFloat) -> NSColor { NSColor(deviceWhite: white, alpha: 1) }
        // Fond plein : iOS arrondit lui-même les coins.
        NSGradient(starting: gray(0.15), ending: gray(0.03))?
            .draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), angle: -90)

        // Origine en bas à gauche : la ligne 0 est celle du bas.
        for row in 0..<3 {
            for column in 0..<3 {
                let isBig = row == 0 && column == 1
                let radius: CGFloat = isBig ? 23 : 17.5
                let x = 90 + CGFloat(column - 1) * 43, y = 90 + CGFloat(row - 1) * 43
                let dot = NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                if isBig {
                    NSGraphicsContext.saveGraphicsState()
                    let glow = NSShadow()
                    glow.shadowColor = NSColor(deviceRed: 0, green: 0.94, blue: 1, alpha: 0.7)
                    glow.shadowBlurRadius = 22
                    glow.set()
                    NSColor(deviceRed: 0, green: 0.8, blue: 0.9, alpha: 1).setFill()
                    dot.fill()
                    NSGraphicsContext.restoreGraphicsState()
                    NSGradient(starting: NSColor(deviceRed: 0.35, green: 0.98, blue: 1, alpha: 1),
                               ending: NSColor(deviceRed: 0, green: 0.72, blue: 0.85, alpha: 1))?.draw(in: dot, angle: -90)
                } else {
                    NSGradient(starting: gray(0.97), ending: gray(0.85))?.draw(in: dot, angle: -90)
                }
            }
        }
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }
}
