// Dessine l'icône de l'app : swift scripts/icon.swift <dossier.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    let night = NSColor(red: 0.10, green: 0.12, blue: 0.27, alpha: 1)
    NSGradient(starting: NSColor(red: 0.33, green: 0.36, blue: 0.80, alpha: 1), ending: night)!
        .draw(in: rounded(100, 100, 824, 824, 185), angle: -90)
    NSColor.white.setFill()
    rounded(232, 350, 560, 400, 56).fill()  // tablette
    rounded(322, 248, 380, 48, 24).fill()   // dock
    night.setFill()
    rounded(272, 390, 480, 320, 24).fill()  // écran

    // Croissant : disque clair, entaillé par un disque couleur écran.
    NSColor(red: 1, green: 0.84, blue: 0.45, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 412, y: 450, width: 200, height: 200)).fill()
    night.setFill()
    NSBezierPath(ovalIn: NSRect(x: 482, y: 490, width: 180, height: 180)).fill()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
