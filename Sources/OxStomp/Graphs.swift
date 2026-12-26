import SwiftUI

/// First number in the pedal's own text, honouring a "k" suffix: "4.00 k" -> 4000.
func amount(_ text: String?) -> Double? {
    guard let t = text, let r = t.range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression), let v = Double(t[r]) else { return nil }
    return t[r.upperBound...].trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("k") ? v * 1000 : v
}

private func well(_ ctx: GraphicsContext, _ s: CGSize) {
    let p = Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 9)
    ctx.fill(p, with: .color(Theme.well)); ctx.stroke(p, with: .color(.white.opacity(0.08)), lineWidth: 1)
}

/// The combined shape of the EQ bands. It is computed from the values shown, not measured.
struct EQCurve: View {
    struct Band { var freq: Double, gain: Double, q: Double, shelf: Int } // shelf: -1 low, 0 bell, 1 high
    let bands: [Band], lowCut: Double?, highCut: Double?, enabled: Bool

    private func db(_ b: Band, _ f: Double) -> Double {
        let a = pow(10, b.gain / 40), w = f / b.freq
        func mag(_ re: Double, _ im: Double) -> Double { (re * re + im * im).squareRoot() }
        if b.shelf == 0 { return 20 * log10(mag(1 - w * w, w * a / b.q) / mag(1 - w * w, w / (a * b.q))) }
        let x = b.shelf < 0 ? 1 / w : w, k = a.squareRoot() / 0.707 // both shelves are mirror images
        return 20 * log10(a * mag(1 - a * x * x, k * x) / mag(a - x * x, k * x))
    }
    private func total(_ f: Double) -> Double {
        var d = bands.reduce(0) { $0 + db($1, f) }
        if let c = lowCut { d -= 10 * log10(1 + pow(c / f, 4)) }
        if let c = highCut { d -= 10 * log10(1 + pow(f / c, 4)) }
        return d
    }

    var body: some View {
        Canvas { ctx, s in
            well(ctx, s)
            let range = 15.0
            func x(_ f: Double) -> CGFloat { CGFloat(log10(f / 20) / 3) * s.width }
            func y(_ d: Double) -> CGFloat { s.height / 2 - CGFloat(min(max(d, -40), 40) / range) * (s.height / 2 - 8) }
            for f in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] {
                var p = Path(); p.move(to: CGPoint(x: x(f), y: 0)); p.addLine(to: CGPoint(x: x(f), y: s.height)); ctx.stroke(p, with: .color(.white.opacity(0.05)))
                ctx.draw(Text(f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k").font(.system(size: 9)).foregroundColor(Theme.dim), at: CGPoint(x: x(f) + 3, y: s.height - 9), anchor: .leading)
            }
            for d in [-12.0, -6, 0, 6, 12] {
                var p = Path(); p.move(to: CGPoint(x: 0, y: y(d))); p.addLine(to: CGPoint(x: s.width, y: y(d))); ctx.stroke(p, with: .color(.white.opacity(d == 0 ? 0.16 : 0.05)))
                ctx.draw(Text(d > 0 ? "+\(Int(d))" : "\(Int(d))").font(.system(size: 9)).foregroundColor(Theme.dim), at: CGPoint(x: 6, y: y(d) - 7), anchor: .leading)
            }
            ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 9))
            var line = Path()
            for px in stride(from: 0, through: s.width, by: 2) {
                let p = CGPoint(x: px, y: y(total(20 * pow(10, 3 * Double(px / s.width)))))
                if px == 0 { line.move(to: p) } else { line.addLine(to: p) }
            }
            let color = enabled ? Theme.amber : Theme.dim
            var area = line; area.addLine(to: CGPoint(x: s.width, y: y(0))); area.addLine(to: CGPoint(x: 0, y: y(0))); area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(enabled ? 0.2 : 0.08)))
            if enabled { var glow = ctx; glow.addFilter(.blur(radius: 4)); glow.stroke(line, with: .color(color.opacity(0.7)), lineWidth: 4) }
            ctx.stroke(line, with: .color(color.opacity(enabled ? 1 : 0.6)), lineWidth: 2)
            for b in bands {
                let c = CGPoint(x: x(min(max(b.freq, 20), 20000)), y: y(total(b.freq)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)), with: .color(color)); ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(.black))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Echoes fading over time, from the delay time and decay the pedal reports.
struct EchoArt: View {
    let a: Double, b: Double, decay: Double, on: Bool
    var body: some View {
        Canvas { ctx, s in
            well(ctx, s)
            let span = 3000.0, base = s.height - 14, color = on ? Theme.amber : Theme.dim
            func bar(_ t: Double, _ level: Double, _ dy: CGFloat, _ c: Color) {
                let h = CGFloat(level) * (s.height / 2 - 14), x = 16 + CGFloat(t / span) * (s.width - 28)
                ctx.fill(Path(roundedRect: CGRect(x: x - 2, y: s.height / 2 - (dy < 0 ? h : 0), width: 4, height: h), cornerRadius: 2), with: .color(c))
            }
            bar(0, 1, -1, Theme.cream); bar(0, 1, 1, Theme.cream)
            for (time, side) in [(a, -1.0), (b, 1.0)] where time > 5 {
                for n in 1...max(1, min(120, Int(span / time))) { let t = Double(n) * time; if t < span { bar(t, 0.9 * pow(10, -3 * (t - time) / 1000 / max(decay, 0.05)), side, color.opacity(on ? 0.95 : 0.5)) } }
            }
            ctx.draw(Text("A").font(Theme.label(9)).foregroundColor(Theme.dim), at: CGPoint(x: s.width - 12, y: 12)); ctx.draw(Text("B").font(Theme.label(9)).foregroundColor(Theme.dim), at: CGPoint(x: s.width - 12, y: base))
        }.accessibilityHidden(true)
    }
}

/// The reverb tail, from pre-delay and reverb time.
struct TailArt: View {
    let pre: Double, time: Double, on: Bool
    var body: some View {
        Canvas { ctx, s in
            well(ctx, s)
            let span = 5.5, mid = s.height / 2, color = on ? Theme.amber : Theme.dim
            for px in stride(from: 16.0, to: Double(s.width) - 12, by: 3.5) {
                let t = (px - 16) / Double(s.width - 28) * span - pre / 1000 * 4 // pre-delay drawn larger to be visible
                guard t > 0 else { continue }
                let grain = 0.55 + 0.45 * abs(sin(px * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
                let h = CGFloat(pow(10, -3 * t / max(time, 0.1)) * grain) * (mid - 10)
                ctx.fill(Path(roundedRect: CGRect(x: px, y: mid - h, width: 2, height: max(h * 2, 1)), cornerRadius: 1), with: .color(color.opacity(on ? 0.85 : 0.4)))
            }
            ctx.fill(Path(roundedRect: CGRect(x: 12, y: 10, width: 3, height: s.height - 20), cornerRadius: 1.5), with: .color(Theme.cream))
        }.accessibilityHidden(true)
    }
}
