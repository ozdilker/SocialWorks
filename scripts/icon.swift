// Uygulama simgesini çizer: swift scripts/icon.swift
// Gün batımı temasının renkleri; Mac simgeleri köşeli ve kenar boşluklu, iOS simgesi tam karedir (köşeyi sistem keser).
import AppKit
import SwiftUI

extension Color {
    init(_ hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

struct Hills: Shape {
    var level: Double, height: Double, waves: Double, phase: Double
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.maxY))
        for step in 0...200 {
            let t = Double(step) / 200
            p.addLine(to: CGPoint(x: rect.width * t, y: rect.height * (level - height * sin(t * waves * 2 * .pi + phase))))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct Plane: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.addLines([at(0, 0.52), at(1, 0), at(0.72, 1), at(0.46, 0.68)]); p.closeSubpath()
        return p
    }
}

struct PlaneFold: Shape {
    func path(in r: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        p.addLines([at(1, 0), at(0.46, 0.68), at(0.40, 0.98), at(0.34, 0.63)]); p.closeSubpath()
        return p
    }
}

struct Icon: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(0xF3A083), Color(0xF9CFA0), Color(0xF7E9DA)], startPoint: .top, endPoint: .bottom)
            Circle().fill(LinearGradient(colors: [Color(0xFCE3A0), Color(0xF9CE7E)], startPoint: .top, endPoint: .bottom))
                .frame(width: 560).shadow(color: .black.opacity(0.12), radius: 20, y: 8).offset(y: -60)
            ForEach(Array([(0.70, 0.050, 1.1, 0.4, UInt32(0xDB8A9C)), (0.78, 0.045, 1.3, 2.4, 0x9A7DB6), (0.87, 0.040, 1.0, 4.2, 0x1F4E5B)].enumerated()), id: \.offset) { _, h in
                Hills(level: h.0, height: h.1, waves: h.2, phase: h.3).fill(Color(h.4)).shadow(color: .black.opacity(0.22), radius: 14, y: -6)
            }
            ZStack {
                Plane().fill(Color(0xFFFBF2))
                PlaneFold().fill(Color(0xE4D3BF))
            }
            .frame(width: 500, height: 440).shadow(color: .black.opacity(0.28), radius: 22, x: 6, y: 18).offset(x: -4, y: -30)
        }
        .frame(width: 1024, height: 1024)
    }
}

struct MacIcon: View {
    var body: some View {
        Icon().clipShape(.rect(cornerRadius: 230, style: .continuous)).scaleEffect(824.0 / 1024)
            .frame(width: 1024, height: 1024).shadow(color: .black.opacity(0.3), radius: 12, y: 10)
    }
}

@MainActor func write(_ view: some View, _ pixels: Int, _ name: String, opaque: Bool) throws {
    let renderer = ImageRenderer(content: view)
    let full = renderer.cgImage!
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    context.interpolationQuality = .high
    context.draw(full, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: URL(filePath: "SocialWorks/Assets.xcassets/AppIcon.appiconset/\(name).png"))
}

try MainActor.assumeIsolated {
    try write(Icon(), 1024, "ios-1024", opaque: true)
    for size in [16, 32, 64, 128, 256, 512, 1024] { try write(MacIcon(), size, "mac-\(size)", opaque: false) }
}
