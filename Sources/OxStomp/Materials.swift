import SwiftUI

/// Metal and wood, computed once from noise.
@MainActor
enum Materials {
    /// Fine streaks to lay over any metal colour.
    static let brushed = streaks(vertical: true), brushedAcross = streaks(vertical: false)

    private static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ 1_274_126_177))
        h = (h ^ (h >> 13)) &* 1_274_126_177
        return Double((h ^ (h >> 16)) & 0xFFFF) / 65535
    }
    private static func noise(_ x: Double, _ y: Double) -> Double {
        let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), u = x - Double(i), v = y - Double(j)
        let a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
        return (hash(i, j) * (1 - a) + hash(i + 1, j) * a) * (1 - b) + (hash(i, j + 1) * (1 - a) + hash(i + 1, j + 1) * a) * b
    }
    private static func image(_ w: Int, _ h: Int, _ pixel: (Int, Int) -> (Double, Double, Double, Double)) -> Image {
        var data = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let p = pixel(x, y), o = (y * w + x) * 4
            for (n, c) in [p.0 * p.3, p.1 * p.3, p.2 * p.3, p.3].enumerated() { data[o + n] = UInt8(min(max(c, 0), 1) * 255) }
        } }
        let picture = CGDataProvider(data: Data(data) as CFData).flatMap {
            CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        return picture.map { Image(decorative: $0, scale: 2) } ?? Image(systemName: "square")
    }
    private static func streaks(vertical: Bool) -> Image {
        image(vertical ? 1880 : 640, vertical ? 300 : 640) { x, y in
            let across = Double(vertical ? x : y), along = Double(vertical ? y : x)
            let v = 0.6 * noise(across * 0.9, along * 0.012) + 0.4 * noise(across * 0.35 + 90, along * 0.006) - 0.5
            let soft = vertical ? 0.62 : 1
            return v > 0 ? (1, 1, 1, v * 0.5 * soft) : (0, 0, 0, -v * 0.38 * soft)
        }
    }
    static let wood = image(96, 900) { x, y in
        let u = Double(x), v = Double(y), bend = 5 * noise(u * 0.02, v * 0.006)
        var grain = 0.0, amp = 0.5, f = 1.0
        for _ in 0..<5 { grain += amp * noise((u + bend * 6) * 0.075 * f, v * 0.0042 * f + 40); amp *= 0.5; f *= 2.05 }
        let dark = min(max((grain - 0.40) * 3.4, 0), 1), fine = 0.05 * (noise(u * 0.8, v * 0.03) - 0.5)
        return (0.53 - 0.36 * dark + fine, 0.275 - 0.205 * dark + fine, 0.145 - 0.115 * dark + fine, 1)
    }
}

/// A walnut end panel, for the console and the rack.
struct WoodSide: View {
    var left = true, radius: CGFloat = 6, flip = false
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: left ? radius : 0, topTrailingRadius: left ? 0 : radius)
        shape.fill(.clear)
            .background { Materials.wood.resizable().scaleEffect(x: left ? 1 : -1, y: flip ? -1 : 1) }
            .overlay { LinearGradient(colors: [.white.opacity(0.16), .clear, .black.opacity(0.42)], startPoint: left ? .leading : .trailing, endPoint: left ? .trailing : .leading) }
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.28)).frame(height: 1) }
            .clipShape(shape)
            .accessibilityHidden(true)
    }
}

/// Phillips head in its slot.
struct Screw: View {
    var size: CGFloat = 11, turn: Double = 20
    var body: some View {
        ZStack {
            Capsule().fill(.black.opacity(0.75)).frame(width: size * 1.55, height: size * 1.12)
            Circle().fill(RadialGradient(colors: [Color(white: 0.86), Color(white: 0.52), Color(white: 0.28)], center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: size * 0.75)).frame(width: size, height: size)
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.6))
            ForEach([0.0, 90], id: \.self) { a in Capsule().fill(.black.opacity(0.78)).frame(width: size * 0.62, height: size * 0.17).rotationEffect(.degrees(a + turn)) }
        }.accessibilityHidden(true)
    }
}
