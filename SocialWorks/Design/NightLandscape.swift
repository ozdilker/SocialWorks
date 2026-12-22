import SwiftUI

/// Gece: lacivert kağıt girdap, hilal, yıldızlar, gül rengi nehir ve ışıklı köy.
extension PaperLandscape {
    func drawNight(_ context: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let top = min(h * 0.40, 380), bottom = min(h * 0.28, 280)
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(stops: [.init(color: Color(hex: 0x1B2F5C), location: 0), .init(color: Color(hex: 0x13213F), location: top / h),
                             .init(color: Color(hex: 0x0C1630), location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        // Girdap: dıştan içe küçülen, merkezi sarmal çizen kağıt halkalar.
        let shades: [UInt32] = [0x1A2D57, 0x223A6B, 0x17284E, 0x2A4478]
        for i in 0..<15 {
            let t = Double(i) / 14, turn = Double(i) * 0.75
            let radius = max(w * 0.62, top * 0.9) * pow(1 - t, 1.25) + 8
            let center = CGPoint(x: w * 0.72 + cos(turn) * radius * 0.13, y: top * 0.36 + sin(turn) * radius * 0.13)
            var ring = Path()
            for step in 0...72 {
                let a = Double(step) / 72 * 2 * .pi
                let r = radius * (1 + 0.05 * sin(3 * a + turn) + 0.025 * sin(5 * a - turn))
                let point = CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r * 0.72)
                if step == 0 { ring.move(to: point) } else { ring.addLine(to: point) }
            }
            ring.closeSubpath()
            var shaded = context
            shaded.addFilter(.shadow(color: .black.opacity(0.45), radius: 6, y: 2))
            shaded.fill(ring, with: .color(Color(hex: shades[i % shades.count])))
            context.stroke(ring, with: .color(Color(hex: 0x6F8CC4).opacity(0.22)), lineWidth: 1)
        }

        for (x, y, s) in [(0.10, 0.20, 7.0), (0.24, 0.10, 4), (0.36, 0.24, 6), (0.42, 0.07, 4), (0.90, 0.44, 7), (0.80, 0.08, 5),
                          (0.94, 0.12, 4), (0.05, 0.40, 4), (0.70, 0.60, 5)] {
            star(context, CGPoint(x: w * x, y: top * y), s)
        }

        // Hilal
        let r = min(w * 0.16, 105), moon = CGPoint(x: w * 0.66, y: top * 0.23)
        let disc = Path(ellipseIn: CGRect(x: moon.x - r, y: moon.y - r, width: r * 2, height: r * 2))
        let bite = Path(ellipseIn: CGRect(x: moon.x - r * 0.52, y: moon.y - r * 1.22, width: r * 1.9, height: r * 1.9))
        layer(context, disc.subtracting(bite), Color(hex: 0xFFF3E0), Color(hex: 0xF6D3AE))

        let edge = Color(hex: 0xF7D9BE).opacity(0.75)
        cloud(context, x: w * 0.90, y: top * 0.30, scale: min(w / 520, 1.5), Color(hex: 0x3D5486), edge: edge)
        cloud(context, x: w * 0.98, y: top * 0.42, scale: min(w / 460, 1.7), Color(hex: 0x5B739F), edge: edge)
        cloud(context, x: w * 0.06, y: top * 0.24, scale: min(w / 560, 1.4), Color(hex: 0x4A6194), edge: edge)

        // İçeriğin arkası sakin kalsın.
        let calmNavy = Color(hex: 0x0E1A36)
        context.fill(Path(CGRect(x: 0, y: top * 0.45, width: w, height: h - top * 0.45)), with: .linearGradient(
            Gradient(colors: [calmNavy.opacity(0), calmNavy.opacity(0.85), calmNavy]),
            startPoint: CGPoint(x: 0, y: top * 0.45), endPoint: CGPoint(x: 0, y: top * 1.1)))
        if calm { return }

        let ground = CGRect(x: 0, y: h - bottom, width: w, height: bottom)
        func hills(_ level: Double, _ height: Double, _ waves: Double, _ phase: Double, _ a: UInt32, _ b: UInt32) {
            layer(context, Hills(level: level, height: height, waves: waves, phase: phase).path(in: ground), Color(hex: a), Color(hex: b))
        }
        hills(0.26, 0.12, 1.2, 0.8, 0x223A68, 0x182A50)
        hills(0.38, 0.12, 1.0, 3.4, 0x2C4678, 0x1B2F59)
        let house = min(w / 400, 1.7) * 26
        for (x, y, s) in [(0.70, 0.52, 0.9), (0.78, 0.47, 1.25), (0.87, 0.50, 1.0), (0.94, 0.45, 1.4)] {
            home(context, CGPoint(x: w * x, y: ground.minY + bottom * y), house * s)
        }
        hills(0.53, 0.09, 0.9, 1.4, 0x1D3160, 0x14233F)
        // Nehir
        for (i, hex) in ([0xC98B92, 0xE8B4AE, 0xF6D5C6] as [UInt32]).enumerated() {
            let shift = Double(i) * 0.05
            var river = Path()
            river.move(to: CGPoint(x: w * (0.12 + shift), y: ground.minY + bottom * (0.56 + shift * 0.6)))
            river.addCurve(to: CGPoint(x: w * (0.86 - shift), y: h), control1: CGPoint(x: w * 0.62, y: ground.minY + bottom * 0.52),
                           control2: CGPoint(x: w * 0.34, y: ground.minY + bottom * 0.88))
            river.addLine(to: CGPoint(x: w * (0.30 + shift), y: h))
            river.addCurve(to: CGPoint(x: w * (0.12 + shift), y: ground.minY + bottom * (0.56 + shift * 0.6)),
                           control1: CGPoint(x: w * 0.10, y: ground.minY + bottom * 0.88), control2: CGPoint(x: w * 0.44, y: ground.minY + bottom * 0.70))
            layer(context, river, Color(hex: hex), Color(hex: hex))
        }
        hills(0.93, 0.10, 0.7, 2.2, 0x16274B, 0x0A1329)
    }

    private func star(_ context: GraphicsContext, _ c: CGPoint, _ s: Double) {
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - s))
        for (x, y) in [(1.0, 0.0), (0, 1), (-1, 0), (0, -1)] {
            p.addQuadCurve(to: CGPoint(x: c.x + x * s, y: c.y + y * s), control: c)
        }
        context.fill(p, with: .color(Color(hex: 0xFFF1DC)))
    }

    private func home(_ context: GraphicsContext, _ foot: CGPoint, _ s: Double) {
        let body = Path(CGRect(x: foot.x - s * 0.5, y: foot.y - s, width: s, height: s * 1.8))
        var roof = Path()
        roof.move(to: CGPoint(x: foot.x, y: foot.y - s * 2.1))
        roof.addQuadCurve(to: CGPoint(x: foot.x + s * 0.75, y: foot.y - s * 0.9), control: CGPoint(x: foot.x + s * 0.15, y: foot.y - s * 1.2))
        roof.addLine(to: CGPoint(x: foot.x - s * 0.75, y: foot.y - s * 0.9))
        roof.addQuadCurve(to: CGPoint(x: foot.x, y: foot.y - s * 2.1), control: CGPoint(x: foot.x - s * 0.15, y: foot.y - s * 1.2))
        layer(context, body, Color(hex: 0x4A3A44), Color(hex: 0x2A2433))
        layer(context, roof, Color(hex: 0x26345C), Color(hex: 0x131D38))
        var glow = context
        glow.addFilter(.shadow(color: Color(hex: 0xFFC66B), radius: s * 0.18))
        for (x, y) in [(-0.28, -0.72), (0.08, -0.72), (-0.28, -0.22), (0.08, -0.22)] {
            glow.fill(Path(roundedRect: CGRect(x: foot.x + x * s, y: foot.y + y * s, width: s * 0.2, height: s * 0.3), cornerRadius: s * 0.05),
                      with: .color(Color(hex: 0xFFD98A)))
        }
    }
}
