import SwiftUI

/// Il segno dell'indice delle corti: il tribunale visto dal basso, con le statue sul tetto, la grande bilancia davanti
/// al frontone, le colonne inclinate e la gradinata, di un colore solo. È un disegno nostro, semplificato, con la
/// sagoma presa da un'illustrazione; le coordinate sono quelle dell'originale. La bilancia è un vuoto nella massa del
/// frontone, e gli stacchi sono larghi, per leggersi anche in piccolo.
struct CourtIcon: View {
    var color = Color.indigo

    private static let frame = CGRect(x: 14, y: 24, width: 884, height: 668)

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.frame.width, y: size.height / Self.frame.height)
            context.translateBy(x: -Self.frame.minX, y: -Self.frame.minY)
            // In un livello a parte, così la bilancia e gli stacchi si possono ritagliare.
            context.drawLayer { layer in
                draw(in: &layer)
            }
        }
        .aspectRatio(Self.frame.width / Self.frame.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func polygon(_ points: [(Double, Double)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }

    private func line(_ points: [(Double, Double)]) -> Path {
        var path = Path()
        path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        return path
    }

    /// Una statua del tetto: il corpo che si stringe verso le spalle e la testa, inclinati di `lean`.
    private func statue(x: Double, y: Double, lean: Double) -> Path {
        var path = polygon([
            (x - 12, y + 14), (x - 11 + lean * 0.6, y - 24), (x - 4 + lean, y - 34), (x + 4 + lean, y - 34),
            (x + 11 + lean * 0.6, y - 24), (x + 12, y + 14),
        ])
        path.addEllipse(in: CGRect(x: x + lean - 8, y: y - 45, width: 16, height: 18))
        return path
    }

    /// Una colonna: il fusto che si allarga verso il basso, con il capitello.
    private func column(top: (Double, Double), base: (Double, Double), width: Double) -> Path {
        let (half, foot, tall) = (width * 0.38, width * 0.5, 30.0)
        // Il fusto comincia sotto il capitello, già spostato secondo l'inclinazione.
        let neck = top.0 + (base.0 - top.0) * tall / (base.1 - top.1)
        var path = polygon([
            (neck - half, top.1 + tall - 2), (neck + half, top.1 + tall), (base.0 + foot, base.1 + 3),
            (base.0 - foot, base.1 - 3),
        ])
        path.addPath(polygon([
            (top.0 - half - 13, top.1 - 1), (top.0 + half + 13, top.1 + 1), (top.0 + half + 9, top.1 + 13),
            (neck + half, top.1 + tall + 1), (neck - half, top.1 + tall - 1), (top.0 - half - 15, top.1 + 11),
        ]))
        return path
    }

    /// Un piatto della bilancia, con il bordo dritto e il fondo tondo.
    private func pan(left: (Double, Double), right: (Double, Double), depth: Double) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: left.0, y: left.1))
        path.addLine(to: CGPoint(x: right.0, y: right.1))
        path.addCurve(
            to: CGPoint(x: left.0, y: left.1),
            control1: CGPoint(x: right.0 - 28, y: right.1 + depth), control2: CGPoint(x: left.0 + 28, y: left.1 + depth))
        path.closeSubpath()
        return path
    }

    private func draw(in context: inout GraphicsContext) {
        let ink = GraphicsContext.Shading.color(color)
        let hole = GraphicsContext.Shading.color(.black)
        func paint(_ shape: Path, width: Double?, with shading: GraphicsContext.Shading) {
            if let width {
                context.stroke(
                    shape, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            } else {
                context.fill(shape, with: shading)
            }
        }
        func fill(_ shape: Path, width: Double? = nil) {
            context.blendMode = .normal
            paint(shape, width: width, with: ink)
        }
        func cut(_ shape: Path, width: Double? = nil) {
            context.blendMode = .destinationOut
            paint(shape, width: width, with: hole)
        }

        // Le statue lungo gli spioventi.
        fill(statue(x: 236, y: 206, lean: 8))
        fill(statue(x: 364, y: 146, lean: 8))
        fill(statue(x: 488, y: 87, lean: 6))
        fill(statue(x: 700, y: 88, lean: 0))
        fill(statue(x: 785, y: 151, lean: -2))
        fill(statue(x: 866, y: 212, lean: -3))

        // Il frontone, con il fianco destro in ombra che scende, e la trabeazione.
        fill(polygon([
            (618, 26), (895, 234), (872, 290), (842, 327), (186, 296), (216, 262), (203, 222),
        ]))
        // Lo stacco fra la cornice e il timpano, fin dove comincia la bilancia, e quello sopra la trabeazione.
        cut(line([(446, 141), (617, 62), (690, 116)]), width: 9)
        cut(line([(214, 258), (846, 284)]), width: 9)

        // La bilancia: prima un bordo pieno, che interrompe gli stacchi, poi il vuoto.
        let pans = [
            pan(left: (268, 238), right: (418, 236), depth: 66),
            pan(left: (598, 236), right: (790, 238), depth: 76),
        ]
        let beam = polygon([
            (408, 160), (500, 156), (552, 138), (604, 154), (706, 154), (706, 168), (600, 172), (550, 166), (504, 172),
            (408, 176),
        ])
        let post = polygon([(536, 160), (560, 162), (494, 292), (468, 290)])
        let chains = [line([(276, 236), (408, 166), (408, 236)]), line([(610, 234), (706, 160), (780, 236)])]
        let rings = [(408.0, 160.0), (706.0, 154.0)].map {
            Path(ellipseIn: CGRect(x: $0.0 - 12, y: $0.1 - 12, width: 24, height: 24))
        }
        for shape in pans + [beam, post] + rings { fill(shape, width: 22) }
        for shape in pans + [beam, post] + rings { cut(shape) }
        for chain in chains { cut(chain, width: 9) }

        // Le colonne, che si aprono verso il basso a sinistra.
        fill(column(top: (200, 310), base: (92, 486), width: 44))
        fill(column(top: (290, 314), base: (196, 498), width: 48))
        fill(column(top: (403, 319), base: (322, 513), width: 52))
        fill(column(top: (525, 325), base: (464, 530), width: 54))
        fill(column(top: (656, 331), base: (614, 548), width: 52))
        fill(column(top: (806, 338), base: (806, 570), width: 50))

        // La gradinata, in prospettiva.
        fill(polygon([(58, 494), (850, 588), (855, 610), (48, 515)]))
        fill(polygon([(43, 527), (858, 623), (864, 648), (32, 550)]))
        fill(polygon([(27, 562), (867, 661), (874, 689), (15, 588)]))
    }
}

#Preview {
    CourtIcon().frame(height: 160).padding()
}
