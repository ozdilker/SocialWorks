import SwiftUI

/// Dalgalar: suluboya bulutlar, kızıl yapraklı ağaç, deniz, kayık ve torii kapısı.
extension PaperLandscape {
    func drawWaves(_ context: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let top = min(h * 0.40, 380), bottom = min(h * 0.30, 300)
        var random = Seeded(state: 7)
        let paper = Color(hex: 0xF5ECE0)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(stops: [.init(color: Color(hex: 0x86B8BF), location: 0), .init(color: Color(hex: 0xCFE1DF), location: top * 0.4 / h),
                             .init(color: paper, location: top * 0.8 / h), .init(color: paper, location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        // Suluboya lekeleri: bulanık, saydam.
        var wash = context
        wash.addFilter(.blur(radius: 26))
        for (x, y, r, hex) in [(0.15, 0.10, 0.30, 0x5FA0AA), (0.55, 0.02, 0.30, 0x2F8290), (0.35, 0.42, 0.26, 0xFBF3E8), (0.95, 0.75, 0.35, 0x5FA0AA)]
            as [(Double, Double, Double, UInt32)] {
            let radius = r * min(w, 900)
            wash.fill(Path(ellipseIn: CGRect(x: w * x - radius, y: top * y - radius * 0.5, width: radius * 2, height: radius)),
                      with: .color(Color(hex: hex).opacity(0.55)))
        }

        // Sağ üstten inen bulut kümeleri, açıktan koyuya.
        let unit = min(w / 400, 2)
        for (i, colors) in ([(0xE6EFEB, 0xBBD6D8), (0x9DC6CB, 0x6BA7B0), (0x5C9FA9, 0x2C7F8B), (0x2A7F88, 0x115A69)] as [(UInt32, UInt32)]).enumerated() {
            var bank = Path()
            for step in 0..<13 {
                let t = Double(step) / 12
                let x = w * (0.40 + Double(i) * 0.10 + t * 0.75), y = top * (0.86 - Double(i) * 0.06 - t * (0.62 + Double(i) * 0.04))
                let r = (20 + random.next() * 22) * unit
                bank = bank.union(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)))
            }
            var soft = context
            soft.opacity = 0.82
            soft.addFilter(.shadow(color: Color(hex: 0x0B4453).opacity(0.35), radius: 6, y: 3))
            let box = bank.boundingRect
            soft.fill(bank, with: .linearGradient(Gradient(colors: [Color(hex: colors.0), Color(hex: colors.1)]),
                                                 startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
            context.stroke(bank, with: .color(Color(hex: 0xF5ECE0).opacity(0.55)), lineWidth: 1)
        }

        context.fill(Path(CGRect(x: 0, y: top * 0.55, width: w, height: h - top * 0.55)), with: .linearGradient(
            Gradient(colors: [paper.opacity(0), paper.opacity(0.75), paper]),
            startPoint: CGPoint(x: 0, y: top * 0.55), endPoint: CGPoint(x: 0, y: top * 1.12)))
        if calm { return }

        tree(context, root: CGPoint(x: w * 1.01, y: top * 1.02), size: min(w * 0.62, top * 1.05), &random)

        let ground = CGRect(x: 0, y: h - bottom, width: w, height: bottom)
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: ground.minY + bottom * y) }
        func hills(_ level: Double, _ height: Double, _ waves: Double, _ phase: Double, _ a: UInt32, _ b: UInt32) {
            let path = Hills(level: level, height: height, waves: waves, phase: phase).path(in: ground)
            layer(context, path, Color(hex: a), Color(hex: b))
        }
        hills(0.22, 0.09, 1.4, 0.9, 0xA9CDD0, 0xDCE9E4)
        hills(0.31, 0.09, 1.1, 3.0, 0x6FA9B1, 0xB4D3D3)
        // Deniz
        context.fill(Path(CGRect(x: 0, y: at(0, 0.42).y, width: w, height: bottom)), with: .linearGradient(
            Gradient(colors: [Color(hex: 0xD5E6E2), Color(hex: 0x5C9FA9)]), startPoint: at(0, 0.42), endPoint: at(0, 0.9)))
        for _ in 0..<26 {
            let p = at(random.next(), 0.46 + random.next() * 0.34), length = 20 + random.next() * 60
            var ripple = Path()
            ripple.move(to: p)
            ripple.addQuadCurve(to: CGPoint(x: p.x + length, y: p.y), control: CGPoint(x: p.x + length / 2, y: p.y - 3))
            context.stroke(ripple, with: .color(.white.opacity(0.5)), lineWidth: 1)
        }
        boat(context, at(0.52, 0.52), 34 * unit)
        torii(context, at(0.86, 0.66), 30 * unit)
        torii(context, at(0.73, 0.60), 17 * unit)

        // Öndeki dalgalar, tepe çizgileri iç içe.
        for (level, phase, a, b) in [(0.72, 5.3, 0x2F8290, 0x1B6675), (0.86, 1.0, 0x14586A, 0x0A3444)] as [(Double, Double, UInt32, UInt32)] {
            hills(level, 0.09, 1.2, phase, a, b)
            for line in 1...5 {
                let crest = Hills(level: level + Double(line) * 0.03, height: 0.09, waves: 1.2, phase: phase).path(in: ground)
                context.stroke(crest, with: .color(Color(hex: 0xBFDDDF).opacity(0.5 - Double(line) * 0.07)), lineWidth: 1)
            }
        }
    }

    private func tree(_ context: GraphicsContext, root: CGPoint, size s: Double, _ random: inout Seeded) {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: root.x - x * s, y: root.y - y * s) }
        let bark = GraphicsContext.Shading.color(Color(hex: 0x3A2226))
        func branch(_ from: CGPoint, _ bend: CGPoint, _ to: CGPoint, _ width: Double) {
            var path = Path()
            path.move(to: from)
            path.addQuadCurve(to: to, control: bend)
            context.stroke(path, with: bark, style: StrokeStyle(lineWidth: width * s, lineCap: .round))
        }
        branch(p(0, 0), p(-0.02, 0.28), p(0.16, 0.46), 0.075)
        branch(p(0.14, 0.44), p(0.32, 0.60), p(0.62, 0.52), 0.035)
        branch(p(0.10, 0.40), p(0.12, 0.66), p(0.30, 0.80), 0.032)
        branch(p(0.04, 0.34), p(0.22, 0.38), p(0.40, 0.34), 0.024)

        let reds: [UInt32] = [0x9E1F2B, 0xC22A33, 0xD2383C, 0xE24B49]
        let clusters: [(Double, Double, Double)] = [(0.62, 0.53, 0.13), (0.46, 0.58, 0.15), (0.30, 0.80, 0.16), (0.14, 0.86, 0.18),
                                                    (0.44, 0.72, 0.12), (0.24, 0.62, 0.15), (0.40, 0.36, 0.11), (0.04, 0.66, 0.16)]
        for (shade, hex) in reds.enumerated() {
            for (x, y, r) in clusters {
                for _ in 0..<26 {
                    let angle = random.next() * 2 * .pi, distance = r * random.next().squareRoot() * 1.1
                    let dot = s * (0.016 + random.next() * 0.018) * (1.25 - Double(shade) * 0.15)
                    // Açık tonlar öbeğin üstünde toplanır.
                    let c = p(x + cos(angle) * distance, y + sin(angle) * distance * 0.62 + Double(shade) * 0.012)
                    context.fill(Path(ellipseIn: CGRect(x: c.x - dot, y: c.y - dot * 0.8, width: dot * 2, height: dot * 1.6)), with: .color(Color(hex: hex)))
                }
            }
        }
        for _ in 0..<18 {
            let c = p(0.30 + random.next() * 0.45, 0.05 + random.next() * 0.9)
            context.fill(Path(ellipseIn: CGRect(x: c.x, y: c.y, width: 5, height: 3)), with: .color(Color(hex: 0xD2433B).opacity(0.85)))
        }
    }

    private func boat(_ context: GraphicsContext, _ c: CGPoint, _ s: Double) {
        context.fill(Path(ellipseIn: CGRect(x: c.x - s, y: c.y + s * 0.22, width: s * 2, height: s * 0.2)), with: .color(Color(hex: 0x123F4C).opacity(0.35)))
        var hull = Path()
        hull.move(to: CGPoint(x: c.x - s * 1.05, y: c.y - s * 0.22))
        hull.addQuadCurve(to: CGPoint(x: c.x + s * 1.05, y: c.y - s * 0.16), control: CGPoint(x: c.x, y: c.y + s * 0.12))
        hull.addQuadCurve(to: CGPoint(x: c.x - s * 0.7, y: c.y + s * 0.30), control: CGPoint(x: c.x + s * 0.6, y: c.y + s * 0.36))
        hull.closeSubpath()
        layer(context, hull, Color(hex: 0xB9774A), Color(hex: 0x6B3B24))
    }

    private func torii(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        var gate = Path()
        gate.addRect(CGRect(x: foot.x - s * 0.62, y: foot.y - s * 1.3, width: s * 0.14, height: s * 1.4))
        gate.addRect(CGRect(x: foot.x + s * 0.48, y: foot.y - s * 1.3, width: s * 0.14, height: s * 1.4))
        gate.addRect(CGRect(x: foot.x - s * 0.8, y: foot.y - s * 1.05, width: s * 1.6, height: s * 0.12))
        gate.move(to: CGPoint(x: foot.x - s * 1.1, y: foot.y - s * 1.62))
        gate.addQuadCurve(to: CGPoint(x: foot.x + s * 1.1, y: foot.y - s * 1.62), control: CGPoint(x: foot.x, y: foot.y - s * 1.42))
        gate.addLine(to: CGPoint(x: foot.x + s * 0.95, y: foot.y - s * 1.32))
        gate.addQuadCurve(to: CGPoint(x: foot.x - s * 0.95, y: foot.y - s * 1.32), control: CGPoint(x: foot.x, y: foot.y - s * 1.22))
        gate.closeSubpath()
        context.fill(gate, with: .linearGradient(Gradient(colors: [Color(hex: 0xB02E2C), Color(hex: 0x5E1F2A)]),
                                                 startPoint: CGPoint(x: foot.x, y: foot.y - s * 1.6), endPoint: foot))
    }
}

/// Her çizimde aynı sonucu veren küçük rastgele sayı üreteci (0..<1).
struct Seeded {
    var state: UInt64

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
}
