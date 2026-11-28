import AppKit
import DeckCore
import SwiftUI

/// Simboli alchemici usati da Sorcery: fuoco △, acqua ▽, aria △ barrato, terra ▽ barrato.
/// Sono immagini "template", così si colorano e funzionano anche in pulsanti ed etichette AppKit.
enum ElementSymbol {
    private static let size = NSSize(width: 12, height: 11)

    static let images: [DeckCore.Element: NSImage] = Dictionary(
        uniqueKeysWithValues: DeckCore.Element.allCases.map { ($0, draw($0)) })

    private static func draw(_ element: DeckCore.Element) -> NSImage {
        let pointsUp = element == .fire || element == .air
        let barred = element == .air || element == .earth
        let image = NSImage(size: size, flipped: false) { rect in
            let area = rect.insetBy(dx: 0.9, dy: 0.9)
            let base = pointsUp ? area.minY : area.maxY
            let apex = pointsUp ? area.maxY : area.minY

            let triangle = NSBezierPath()
            triangle.move(to: NSPoint(x: area.minX, y: base))
            triangle.line(to: NSPoint(x: area.maxX, y: base))
            triangle.line(to: NSPoint(x: area.midX, y: apex))
            triangle.close()
            triangle.lineWidth = 1.3
            triangle.lineJoinStyle = .round
            NSColor.black.setStroke()
            triangle.stroke()

            if barred {
                // La barra sta verso la punta e sporge di poco dal triangolo.
                let y = base + (apex - base) * 0.55
                let bar = NSBezierPath()
                bar.move(to: NSPoint(x: rect.minX + 0.6, y: y))
                bar.line(to: NSPoint(x: rect.maxX - 0.6, y: y))
                bar.lineWidth = 1.1
                bar.lineCapStyle = .round
                bar.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = element.label
        return image
    }
}

extension DeckCore.Element {
    var icon: Image { Image(nsImage: ElementSymbol.images[self]!).renderingMode(.template) }
}
