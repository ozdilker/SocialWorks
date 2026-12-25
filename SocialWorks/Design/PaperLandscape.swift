import SwiftUI

/// Yumuşak kağıt tepeler. `level`: tepe çizgisinin yüksekliği (0 üst, 1 alt).
struct Hills: Shape {
    var level: Double
    var height: Double
    var waves: Double
    var phase: Double

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for step in 0...48 {
            let t = Double(step) / 48
            let wave = sin(t * waves * 2 * .pi + phase) * 0.65 + sin(t * waves * 4.3 * .pi + phase * 2.1) * 0.35
            p.addLine(to: CGPoint(x: rect.minX + rect.width * t, y: rect.minY + rect.height * (level - height * wave)))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// Temanın manzarası. Tamamı kodla çizilir.
/// `calm`: form ekranlarının arkası için yalnızca gökyüzü ve uzak tepeler.
struct PaperLandscape: View {
    /// Boşsa seçili tema; Ayarlar'daki önizlemeler kendi temasını verir.
    var theme: AppTheme?
    var calm = false

    var body: some View {
        let theme = theme ?? ThemeStore.shared.theme
        Canvas { context, size in
            switch theme {
            case .sunset: drawSunset(context, size)
            case .night: drawNight(context, size)
            case .waves: drawWaves(context, size)
            }
        }
        .accessibilityHidden(true)
    }

    /// Gün batımı: dağlar, çamlar, göl.
    private func drawSunset(_ context: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let top = min(h * 0.40, 380), bottom = min(h * 0.26, 260)

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(stops: [.init(color: Color(hex: 0xF3A083), location: 0),
                             .init(color: Color(hex: 0xF9CFA0), location: top * 0.55 / h),
                             .init(color: Color(hex: 0xF7E9DA), location: top / h),
                             .init(color: Color(hex: 0xF3E6DD), location: 1)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        let r = min(w * 0.17, 120)
        layer(context, Path(ellipseIn: CGRect(x: w * 0.52 - r, y: top * 0.12, width: r * 2, height: r * 2)),
              Color(hex: 0xFCE3A0), Color(hex: 0xF9CE7E))
        cloud(context, x: w * 0.12, y: top * 0.17, scale: min(w / 700, 1.2))
        cloud(context, x: w * 0.80, y: top * 0.13, scale: min(w / 620, 1.35))

        // Uzaktan yakına dağlar: (genişlikte konum, yükseklikte konum) tepe noktaları.
        mountain(context, size, top, [(0, 0.52), (0.10, 0.30), (0.17, 0.42), (0.27, 0.34), (0.38, 0.62), (0.50, 0.80)],
                 Color(hex: 0xA9A3CB), Color(hex: 0xD5C9E0))
        mountain(context, size, top, [(0.36, 0.74), (0.48, 0.52), (0.58, 0.38), (0.66, 0.52), (0.72, 0.40), (0.84, 0.60), (1, 0.70)],
                 Color(hex: 0xF0B49A), Color(hex: 0xF6D9C2))
        mountain(context, size, top, [(0.56, 0.84), (0.70, 0.56), (0.80, 0.62), (0.93, 0.26), (1, 0.34)],
                 Color(hex: 0xD98792), Color(hex: 0xEDB9AE))
        layer(context, slope(w, top, from: 0.86, to: 0.62, bend: 0.98), Color(hex: 0x9DBFA9), Color(hex: 0xEADFCF))
        layer(context, slope(w, top, from: 1.02, to: 0.78, bend: 1.10), Color(hex: 0x7FB0A3).opacity(0.75), Color(hex: 0xF3E6DD))

        // Sis: dağların etekleri içeriğin arkasında yumuşakça kaybolur.
        let mist = Color(hex: 0xF6E9DD)
        context.fill(Path(CGRect(x: 0, y: top * 0.5, width: w, height: h - top * 0.5)), with: .linearGradient(
            Gradient(stops: [.init(color: mist.opacity(0), location: 0), .init(color: mist.opacity(0.75), location: 0.55),
                             .init(color: mist, location: 1)]),
            startPoint: CGPoint(x: 0, y: top * 0.5), endPoint: CGPoint(x: 0, y: top * 1.12)))

        if calm { return }

        for (x, y, s) in [(0.90, 0.72, 0.9), (0.95, 0.74, 1.2), (0.985, 0.76, 0.9), (0.84, 0.76, 0.6)] {
            pine(context, CGPoint(x: w * x, y: top * y), size: 58 * s, Color(hex: 0x28606A))
        }

        // Alt sahne: tepeler, göl, ön plandaki çam ve yapraklar.
        let base = h - bottom
        func hills(_ level: Double, _ height: Double, _ waves: Double, _ phase: Double, _ a: UInt32, _ b: UInt32) {
            let path = Hills(level: level, height: height, waves: waves, phase: phase)
                .path(in: CGRect(x: 0, y: base, width: w, height: bottom))
            layer(context, path, Color(hex: a), Color(hex: b))
        }
        hills(0.30, 0.13, 1.1, 0.4, 0xF0B7A2, 0xF6D9C2)
        hills(0.42, 0.12, 1.3, 2.6, 0x9CC5BC, 0xBAD8CB)
        hills(0.55, 0.11, 0.9, 4.4, 0x5E9FA0, 0x86B9B1)
        hills(0.70, 0.08, 1.2, 1.2, 0x8FBCC4, 0xC4DCDC)
        for i in 0..<6 {
            pine(context, CGPoint(x: w * (0.02 + Double(i) * 0.034), y: base + bottom * (0.62 + Double(i) * 0.05)),
                 size: 74 - Double(i) * 6, Color(hex: 0x1F5560))
        }
        // Geniş ekranda sol taraf yan menünün altında kalır; sağda da ağaç olsun.
        for i in 0..<(w > 600 ? 5 : 0) {
            pine(context, CGPoint(x: w * (0.80 + Double(i) * 0.032), y: base + bottom * (0.90 - Double(i) * 0.05)),
                 size: 60 + Double(i) * 8, Color(hex: 0x1F5560))
        }
        hills(0.88, 0.09, 0.8, 5.2, 0x1F5A63, 0x2C7577)
        leaves(context, CGPoint(x: 0, y: h), direction: 1)
        leaves(context, CGPoint(x: w, y: h), direction: -1)
    }

    /// Bir kağıt katmanı: gölge, dolgu ve ince açık kesim kenarı.
    func layer(_ context: GraphicsContext, _ path: Path, _ from: Color, _ to: Color) {
        let box = path.boundingRect
        var shaded = context
        shaded.addFilter(.shadow(color: Color(hex: 0x3B2A3A).opacity(0.28), radius: 7, x: 0, y: -1))
        shaded.fill(path, with: .linearGradient(Gradient(colors: [from, to]),
                                                startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
        context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 1)
    }

    private func mountain(_ context: GraphicsContext, _ size: CGSize, _ top: Double, _ ridge: [(Double, Double)],
                          _ from: Color, _ to: Color) {
        let points = ridge.map { CGPoint(x: $0.0 * size.width, y: $0.1 * top) }
        guard let first = points.first, let last = points.last else { return }
        var path = Path()
        path.move(to: CGPoint(x: first.x, y: top * 1.15))
        path.addLine(to: first)
        for (a, b) in zip(points, points.dropFirst()) {
            // Sırtlar düz olmasın: araya küçük kırıklar girer.
            for (i, t) in [0.25, 0.5, 0.75].enumerated() {
                let jag = (i.isMultiple(of: 2) ? 1.0 : -1.0) * top * 0.012
                path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + jag))
            }
            path.addLine(to: b)
        }
        path.addLine(to: CGPoint(x: last.x, y: top * 1.15))
        path.closeSubpath()
        layer(context, path, from, to)

        // Zirvelerin gölgede kalan yüzleri.
        var faces = context
        faces.clip(to: path)
        for i in points.indices.dropFirst().dropLast() where points[i].y < points[i - 1].y && points[i].y < points[i + 1].y {
            let peak = points[i], drop = top * 0.42
            var face = Path()
            face.move(to: peak)
            face.addLine(to: CGPoint(x: peak.x + drop * 0.10, y: peak.y + drop * 0.30))
            face.addLine(to: CGPoint(x: peak.x - drop * 0.04, y: peak.y + drop * 0.55))
            face.addLine(to: CGPoint(x: peak.x + drop * 0.16, y: peak.y + drop))
            face.addLine(to: CGPoint(x: peak.x + drop * 1.1, y: peak.y + drop))
            face.closeSubpath()
            faces.fill(face, with: .linearGradient(Gradient(colors: [from.opacity(0.9), from.opacity(0)]),
                                                   startPoint: peak, endPoint: CGPoint(x: peak.x, y: peak.y + drop)))
        }
    }

    private func slope(_ w: Double, _ top: Double, from: Double, to: Double, bend: Double) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: w * 0.30, y: top * 1.3))
        p.addCurve(to: CGPoint(x: w, y: top * to), control1: CGPoint(x: w * 0.52, y: top * from),
                   control2: CGPoint(x: w * 0.74, y: top * bend))
        p.addLine(to: CGPoint(x: w, y: top * 1.3))
        p.closeSubpath()
        return p
    }

    func cloud(_ context: GraphicsContext, x: Double, y: Double, scale: Double, _ color: Color = Color(hex: 0xFDF4EC), edge: Color = .clear) {
        var p = Path()
        for (dx, dy, r) in [(-46.0, 4.0, 15.0), (-24, -6, 21), (4, -15, 27), (32, -3, 20), (52, 5, 13)] {
            p = p.union(Path(ellipseIn: CGRect(x: x + (dx - r) * scale, y: y + (dy - r) * scale, width: 2 * r * scale, height: 2 * r * scale)))
        }
        p = p.union(Path(roundedRect: CGRect(x: x - 66 * scale, y: y + 2 * scale, width: 134 * scale, height: 16 * scale),
                         cornerRadius: 8 * scale))
        var shaded = context
        shaded.addFilter(.shadow(color: Color(hex: 0x8A4B45).opacity(0.3), radius: 5, y: 4))
        shaded.fill(p, with: .color(color))
        context.stroke(p, with: .color(edge), lineWidth: 1.5)
    }

    private func pine(_ context: GraphicsContext, _ foot: CGPoint, size: Double, _ color: Color) {
        var p = Path()
        for i in 0..<4 {
            let t = Double(i)
            let half = size * (0.10 + 0.07 * t), y = foot.y - size + size * 0.20 * t
            p.move(to: CGPoint(x: foot.x, y: y))
            p.addLine(to: CGPoint(x: foot.x + half, y: y + size * 0.34))
            p.addLine(to: CGPoint(x: foot.x - half, y: y + size * 0.34))
            p.closeSubpath()
        }
        p.addRect(CGRect(x: foot.x - size * 0.025, y: foot.y - size * 0.08, width: size * 0.05, height: size * 0.12))
        var shaded = context
        shaded.addFilter(.shadow(color: .black.opacity(0.25), radius: 3, x: 1, y: 1))
        shaded.fill(p, with: .color(color))
    }

    private func leaves(_ context: GraphicsContext, _ corner: CGPoint, direction: Double) {
        let colors: [UInt32] = [0xE77D5F, 0xF0A24A, 0xC96F7E, 0x7C9A6C, 0xF2B95B]
        for (i, hex) in colors.enumerated() {
            let angle = Angle.degrees(direction * (8 + Double(i) * 17))
            var leaf = context
            leaf.translateBy(x: corner.x + direction * Double(i) * 9, y: corner.y + 6)
            leaf.rotate(by: angle)
            leaf.addFilter(.shadow(color: .black.opacity(0.25), radius: 3, y: 1))
            let length = 78 - Double(i) * 5
            var p = Path()
            p.move(to: .zero)
            p.addQuadCurve(to: CGPoint(x: 0, y: -length), control: CGPoint(x: -18, y: -length * 0.55))
            p.addQuadCurve(to: .zero, control: CGPoint(x: 18, y: -length * 0.55))
            leaf.fill(p, with: .color(Color(hex: hex)))
            var vein = Path()
            vein.move(to: .zero)
            vein.addLine(to: CGPoint(x: 0, y: -length * 0.9))
            leaf.stroke(vein, with: .color(.white.opacity(0.4)), lineWidth: 1)
        }
    }
}
