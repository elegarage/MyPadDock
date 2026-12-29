import AppKit

/// Icône de la barre des menus : la grille de points de dustyPad, avec le gros point en bas au milieu.
enum MenuBarIcon {
    static let awake = grid(opacity: 1)
    /// Estompée quand l'iPad est en veille.
    static let asleep = grid(opacity: 0.45)
    /// Avec une pastille rouge en haut à droite : une nouvelle version de dustyPad est disponible.
    static let awakeWithBadge = grid(opacity: 1, badge: true)
    static let asleepWithBadge = grid(opacity: 0.45, badge: true)

    private static func grid(opacity: CGFloat, badge: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            // Une image modèle perdrait le rouge : avec la pastille, les points suivent eux-mêmes le thème de la barre.
            let color = badge ? NSColor.labelColor : NSColor.black
            for row in 0..<3 {
                for column in 0..<3 {
                    let isBadge = badge && row == 0 && column == 2
                    let radius: CGFloat = isBadge ? 3.1 : row == 2 && column == 1 ? 2.9 : 1.65
                    (isBadge ? NSColor.systemRed : color.withAlphaComponent(opacity)).setFill()
                    let x = 9 + CGFloat(column - 1) * 5.25, y = 8.5 + CGFloat(row - 1) * 5.25
                    NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
                }
            }
            return true
        }
        image.isTemplate = !badge // macOS choisit la couleur selon la barre des menus
        return image
    }
}
