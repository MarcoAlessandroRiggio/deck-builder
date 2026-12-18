import SwiftUI

/// Il segno di Death's Door: la sagoma del corvo sul suo trespolo, di un colore solo, come un simbolo di sistema.
/// È un disegno nostro, semplificato, ispirato al token del gioco.
struct RavenIcon: View {
    var color = Color.red

    /// La parte del disegno che contiene il corvo e il tronco.
    private static let frame = CGRect(x: 10, y: 215, width: 305, height: 385)

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.frame.width, y: size.height / Self.frame.height)
            context.translateBy(x: -Self.frame.minX, y: -Self.frame.minY)
            // In un livello a parte, così l'occhio si può ritagliare.
            context.drawLayer { layer in
                draw(in: &layer)
                layer.blendMode = .destinationOut
                layer.fill(Path(ellipseIn: CGRect(x: 86, y: 239, width: 18, height: 18)), with: .color(.black))
            }
        }
        .aspectRatio(Self.frame.width / Self.frame.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext) {
        let ink = GraphicsContext.Shading.color(color)

        // Il corvo, rivolto a destra: becco, testa, petto, coda e dorso.
        var raven = Path()
        raven.move(to: CGPoint(x: 28, y: 268))
        raven.addQuadCurve(to: CGPoint(x: 78, y: 226), control: CGPoint(x: 42, y: 232))
        raven.addQuadCurve(to: CGPoint(x: 118, y: 236), control: CGPoint(x: 100, y: 222))
        raven.addQuadCurve(to: CGPoint(x: 160, y: 271), control: CGPoint(x: 158, y: 240))
        raven.addQuadCurve(to: CGPoint(x: 112, y: 270), control: CGPoint(x: 135, y: 260))
        raven.addQuadCurve(to: CGPoint(x: 190, y: 372), control: CGPoint(x: 165, y: 320))
        raven.addLine(to: CGPoint(x: 252, y: 388))
        raven.addLine(to: CGPoint(x: 232, y: 398))
        raven.addLine(to: CGPoint(x: 305, y: 456))
        raven.addLine(to: CGPoint(x: 262, y: 450))
        raven.addLine(to: CGPoint(x: 272, y: 466))
        raven.addLine(to: CGPoint(x: 180, y: 440))
        raven.addQuadCurve(to: CGPoint(x: 62, y: 380), control: CGPoint(x: 100, y: 445))
        raven.addQuadCurve(to: CGPoint(x: 22, y: 300), control: CGPoint(x: 18, y: 345))
        raven.addLine(to: CGPoint(x: 48, y: 282))
        raven.closeSubpath()
        context.fill(raven, with: ink)

        // Il trespolo: il tronco spezzato con i rami secchi.
        var trunk = Path()
        let points: [(Double, Double)] = [
            (62, 600), (68, 540), (58, 430), (84, 462), (100, 448), (116, 472), (150, 452), (128, 505), (116, 560),
            (122, 600),
        ]
        trunk.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        trunk.closeSubpath()
        context.fill(trunk, with: ink)

        for (width, branch) in [
            (18.0, [(112.0, 468.0), (150.0, 455.0), (195.0, 462.0), (232.0, 505.0)]),
            (18.0, [(70.0, 545.0), (28.0, 515.0), (24.0, 478.0)]),
            (16.0, [(108.0, 415.0), (108.0, 462.0)]),
            (16.0, [(165.0, 425.0), (165.0, 455.0)]),
        ] {
            var path = Path()
            path.addLines(branch.map { CGPoint(x: $0.0, y: $0.1) })
            context.stroke(path, with: ink, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
    }
}

#Preview {
    RavenIcon().frame(height: 120).padding()
}
