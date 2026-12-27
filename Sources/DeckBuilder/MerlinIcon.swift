import SwiftUI

/// Il segno dell'indice di Merlino: un mago con il cappuccio floscio, la barba a ciocche, il mantello e un drago che
/// sale dalla mano, di un colore solo. È un disegno nostro, semplificato, con la sagoma presa da un'illustrazione; le
/// coordinate sono quelle dell'originale. Le forme sono piene e separate da vuoti larghi, per leggersi anche in
/// piccolo.
struct MerlinIcon: View {
    var color = Color.indigo

    private static let frame = CGRect(x: 0, y: 8, width: 568, height: 692)

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / Self.frame.width, y: size.height / Self.frame.height)
            context.translateBy(x: -Self.frame.minX, y: -Self.frame.minY)
            // In un livello a parte, così i particolari si possono ritagliare.
            context.drawLayer { layer in
                draw(in: &layer)
            }
        }
        .aspectRatio(Self.frame.width / Self.frame.height, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private typealias Curve = (to: (Double, Double), control: (Double, Double))

    private func path(from start: (Double, Double), _ curves: [Curve]) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: start.0, y: start.1))
        for curve in curves {
            path.addQuadCurve(
                to: CGPoint(x: curve.to.0, y: curve.to.1), control: CGPoint(x: curve.control.0, y: curve.control.1))
        }
        return path
    }

    /// Una ciocca: un nastro morbido che passa per i punti dati, largo quanto indicato in ognuno.
    private func lock(_ knots: [(x: Double, y: Double, width: Double)]) -> Path {
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        func spline(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t: Double) -> Double {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
        }
        let steps = 12
        var centers: [(Double, Double, Double)] = []
        for index in 0..<(knots.count - 1) {
            let a = knots[max(index - 1, 0)], b = knots[index]
            let c = knots[index + 1], d = knots[min(index + 2, knots.count - 1)]
            for step in 0...steps where step < steps || index == knots.count - 2 {
                let t = Double(step) / Double(steps)
                centers.append((
                    spline(a.x, b.x, c.x, d.x, t), spline(a.y, b.y, c.y, d.y, t),
                    max(0, spline(a.width, b.width, c.width, d.width, t))
                ))
            }
        }
        for index in centers.indices {
            let before = centers[max(index - 1, 0)], after = centers[min(index + 1, centers.count - 1)]
            let (dx, dy) = (after.0 - before.0, after.1 - before.1)
            let length = max(hypot(dx, dy), 0.001)
            let (x, y, half) = (centers[index].0, centers[index].1, centers[index].2 / 2)
            left.append(CGPoint(x: x + dy / length * half, y: y - dx / length * half))
            right.append(CGPoint(x: x - dy / length * half, y: y + dx / length * half))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        return path
    }

    private func draw(in context: inout GraphicsContext) {
        let ink = GraphicsContext.Shading.color(color)
        let hole = GraphicsContext.Shading.color(.black)
        func fill(_ shape: Path) {
            context.blendMode = .normal
            context.fill(shape, with: ink)
        }
        func cut(_ shape: Path, width: Double? = nil) {
            context.blendMode = .destinationOut
            if let width {
                context.stroke(shape, with: hole, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            } else {
                context.fill(shape, with: hole)
            }
        }

        // La chioma e la barba, in una massa sola con le punte in basso e a sinistra.
        fill(path(from: (176, 176), [
            ((104, 262), (122, 206)), ((158, 250), (132, 262)), ((140, 304), (156, 280)), ((192, 296), (170, 306)),
            ((196, 392), (180, 344)), ((244, 500), (204, 450)), ((250, 478), (250, 490)), ((286, 548), (260, 520)),
            ((296, 506), (296, 528)), ((322, 520), (306, 516)), ((352, 460), (344, 490)), ((378, 430), (370, 450)),
            ((374, 320), (372, 380)), ((380, 200), (380, 260)), ((176, 176), (270, 208)),
        ]))
        // Il viso, chiaro: un vuoto nella massa, con il naso che scende sulla barba.
        cut(path(from: (240, 184), [
            ((256, 274), (230, 238)), ((296, 288), (276, 272)), ((334, 292), (314, 312)), ((362, 270), (346, 276)),
            ((388, 190), (372, 236)),
        ]))
        // Le sopracciglia folte, gli occhi e il naso.
        fill(lock([(242, 236, 0), (262, 219, 13), (296, 225, 12), (310, 234, 0)]))
        fill(lock([(368, 238, 0), (356, 224, 12), (334, 229, 11), (324, 237, 0)]))
        fill(path(from: (262, 240), [((300, 250), (284, 230)), ((262, 240), (276, 262))]))
        fill(path(from: (330, 252), [((362, 242), (346, 234)), ((330, 252), (350, 264))]))
        fill(lock([(318, 250, 0), (324, 276, 8), (312, 288, 8), (298, 280, 0)]))
        // La bocca.
        cut(path(from: (290, 320), [((336, 320), (314, 310)), ((290, 320), (312, 340))]))
        // Le ciocche, scavate nella barba.
        cut(lock([(214, 214, 0), (196, 246, 11), (166, 278, 0)]))
        cut(lock([(232, 270, 0), (222, 330, 13), (236, 420, 0)]))
        cut(lock([(262, 316, 0), (256, 380, 14), (274, 480, 0)]))
        cut(lock([(296, 356, 0), (302, 420, 14), (292, 500, 0)]))
        cut(lock([(334, 346, 0), (344, 400, 14), (326, 476, 0)]))
        cut(lock([(352, 306, 0), (360, 356, 11), (356, 424, 0)]))

        // Il cappuccio, con la punta che ricade sulla spalla; un filo di vuoto lo stacca dal viso.
        let hood = path(from: (274, 12), [
            ((194, 76), (222, 14)), ((130, 152), (172, 126)), ((62, 292), (56, 196)), ((176, 170), (92, 200)),
            ((388, 202), (280, 208)), ((366, 76), (398, 132)), ((274, 12), (332, 10)),
        ])
        cut(hood, width: 16)
        fill(hood)
        cut(lock([(226, 66, 0), (190, 116, 11), (174, 163, 10)]))
        // Il sole sulla fronte.
        var sun = Path()
        for step in 0..<16 {
            let angle = Double(step) * .pi / 8
            let radius = step.isMultiple(of: 2) ? 32.0 : 13.0
            let point = CGPoint(x: 326 + radius * cos(angle), y: 150 + radius * sin(angle))
            if step == 0 { sun.move(to: point) } else { sun.addLine(to: point) }
        }
        sun.closeSubpath()
        cut(sun)

        // Il mantello: la falda sinistra, con il bordo che segue la barba, e quella destra.
        fill(path(from: (92, 300), [
            ((16, 390), (40, 312)), ((0, 700), (-2, 500)), ((258, 700), (130, 700)), ((226, 520), (260, 600)),
            ((180, 390), (198, 452)), ((92, 300), (160, 316)),
        ]))
        cut(lock([(104, 400, 0), (158, 520, 13), (180, 720, 13)]))
        fill(path(from: (258, 566), [
            ((342, 536), (306, 566)), ((432, 566), (380, 572)), ((482, 530), (462, 556)), ((564, 700), (540, 590)),
            ((282, 700), (420, 700)), ((258, 566), (282, 630)),
        ]))
        cut(lock([(396, 584, 0), (428, 640, 13), (434, 720, 13)]))

        // La mano aperta.
        fill(path(from: (346, 516), [
            ((398, 470), (362, 484)), ((436, 460), (424, 454)), ((420, 488), (444, 474)), ((456, 488), (438, 502)),
            ((478, 446), (462, 446)), ((482, 506), (498, 474)), ((432, 548), (466, 542)), ((346, 516), (384, 552)),
        ]))

        // Il drago: l'ala vicina, quella aperta, il corpo a S e la testa con le corna.
        let wing = path(from: (452, 330), [
            ((408, 200), (410, 262)), ((406, 424), (372, 316)), ((424, 378), (408, 398)), ((456, 392), (440, 374)),
            ((452, 330), (446, 360)),
        ])
        cut(wing, width: 24)
        fill(wing)
        fill(path(from: (462, 300), [
            ((424, 172), (424, 236)), ((520, 78), (446, 98)), ((508, 122), (506, 102)), ((564, 126), (538, 114)),
            ((530, 166), (536, 144)), ((566, 190), (550, 172)), ((500, 214), (524, 196)), ((462, 300), (478, 250)),
        ]))
        cut(lock([(442, 206, 0), (472, 144, 10), (512, 92, 0)]))
        cut(lock([(476, 194, 0), (508, 160, 10), (548, 134, 0)]))
        let body = lock([
            (446, 446, 0), (476, 412, 18), (474, 368, 34), (452, 318, 38), (466, 262, 30), (506, 236, 26),
        ])
        cut(body, width: 16)
        fill(body)
        let head = path(from: (486, 252), [
            ((452, 208), (476, 214)), ((496, 212), (478, 204)), ((478, 184), (492, 196)), ((526, 216), (512, 192)),
            ((564, 256), (554, 228)), ((556, 268), (566, 266)), ((522, 254), (538, 264)), ((542, 284), (528, 272)),
            ((486, 252), (508, 280)),
        ])
        cut(head, width: 20)
        fill(body)
        fill(head)
        cut(Path(ellipseIn: CGRect(x: 512, y: 224, width: 14, height: 11)))
    }
}

#Preview {
    MerlinIcon().frame(height: 160).padding()
}
