import AppKit

/// Icône de la barre des menus : la grille de points de dustyPad, avec le gros point en bas au milieu.
enum MenuBarIcon {
    static let awake = grid(opacity: 1)
    /// Estompée quand l'iPad est en veille.
    static let asleep = grid(opacity: 0.45)

    private static func grid(opacity: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.withAlphaComponent(opacity).setFill()
            for row in 0..<3 {
                for column in 0..<3 {
                    let radius: CGFloat = row == 2 && column == 1 ? 2.9 : 1.65
                    let x = 9 + CGFloat(column - 1) * 5.25, y = 8.5 + CGFloat(row - 1) * 5.25
                    NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
                }
            }
            return true
        }
        image.isTemplate = true // macOS choisit la couleur selon la barre des menus
        return image
    }
}
