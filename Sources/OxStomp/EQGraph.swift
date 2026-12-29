import SwiftUI

/// The five bands and how the pedal maps each control's 0…1 to a value. Every recorded value fits these.
enum EQBand: String, CaseIterable {
    case lf, lmf, mf, hmf, hf
    var title: String { ["Bass", "Low Mid", "Mid", "High Mid", "Treble"][Self.allCases.firstIndex(of: self)!] }
    var range: (low: Double, high: Double) {
        switch self { case .lf: (20, 400); case .lmf: (30, 600); case .mf: (100, 6000); case .hmf: (900, 18000); case .hf: (2000, 20000) }
    }
    /// The official app's colours, which has no High Mid. Greyer while the equalizer is off.
    func color(_ enabled: Bool) -> Color {
        let c: (Double, Double, Double) = switch self { case .lf: (232, 86, 43); case .lmf: (255, 162, 28); case .mf: (95, 185, 58); case .hmf: (47, 196, 176); case .hf: (91, 152, 214) }
        let a = enabled ? 1 : 0.4
        return Color(red: (c.0 * a + 158 * (1 - a)) / 255, green: (c.1 * a + 148 * (1 - a)) / 255, blue: (c.2 * a + 133 * (1 - a)) / 255)
    }
    func freq(_ x: Double) -> Double { range.low * pow(range.high / range.low, x) }
    func position(freq f: Double) -> Double { min(max(log(f / range.low) / log(range.high / range.low), 0), 1) }
    static func gain(_ x: Double) -> Double { 40 * x - 20 }
    static func position(gain g: Double) -> Double { min(max((g + 20) / 40, 0), 1) }
    static func q(_ x: Double) -> Double { 0.25 * pow(64, x) }
}

final class EQHand: ObservableObject {
    @Published var band: EQBand? // under the pointer, or being dragged
    @Published var dragging = false
    var at = CGPoint.zero // where the dragged point really is, before it catches at 0 dB
}

/// The combined shape of the bands, with a point for each that can be dragged: sideways for frequency, up and down for gain.
/// Scrolling or pinching over a point changes its Q, and a double click turns the band on or off.
/// The curve is computed from the settings, not measured.
struct EQGraph: View {
    @ObservedObject var model: OxModel
    let prefixes: [String]
    @StateObject private var hand = EQHand()
    private static let span = 21.0 // dB above and below the middle

    struct Shape { var freq: Double, gain: Double, q: Double, shelf: Int } // shelf: -1 low, 0 bell, 1 high

    private func control(_ s: String) -> Control? { model.controls[prefixes[0] + s] }
    private func keys(_ s: String) -> [String] { prefixes.map { $0 + s } }
    private func isOn(_ b: EQBand) -> Bool { control(b.rawValue + "_enable")?.isOn == true }
    private func shape(_ b: EQBand) -> Shape? {
        guard let f = control(b.rawValue + "_freq"), let g = control(b.rawValue + "_gain"), let q = control(b.rawValue + "_q") else { return nil }
        let shelf = (b == .lf || b == .hf) && control(b.rawValue + "_shelf_enable")?.isOn == true
        return .init(freq: b.freq(f.normalized), gain: EQBand.gain(g.normalized), q: EQBand.q(q.normalized), shelf: shelf ? (b == .lf ? -1 : 1) : 0)
    }
    private func cut(_ id: String) -> Double? { control(id + "_enable")?.isOn == true ? amount(control(id + "_freq")?.text) : nil }

    static func db(_ b: Shape, _ f: Double) -> Double {
        let a = pow(10, b.gain / 40), w = f / b.freq
        func mag(_ re: Double, _ im: Double) -> Double { (re * re + im * im).squareRoot() }
        if b.shelf == 0 { return 20 * log10(mag(1 - w * w, w * a / b.q) / mag(1 - w * w, w / (a * b.q))) }
        let x = b.shelf < 0 ? 1 / w : w, k = a.squareRoot() / 0.707 // both shelves are mirror images
        return 20 * log10(a * mag(1 - a * x * x, k * x) / mag(a - x * x, k * x))
    }

    static func x(_ f: Double, _ s: CGSize) -> CGFloat { CGFloat(log10(f / 20) / 3) * s.width }
    static func y(_ d: Double, _ s: CGSize) -> CGFloat { s.height / 2 - CGFloat(d / span) * (s.height / 2 - 6) }
    static func freq(_ x: CGFloat, _ s: CGSize) -> Double { 20 * pow(10, 3 * Double(x / s.width)) }
    static func gain(_ y: CGFloat, _ s: CGSize) -> Double { Double((s.height / 2 - y) / (s.height / 2 - 6)) * span }

    private func point(_ b: EQBand, _ s: CGSize) -> CGPoint? { shape(b).map { CGPoint(x: Self.x($0.freq, s), y: Self.y($0.gain, s)) } }
    /// Where the points are drawn: those on top of each other are moved apart, so that all can be seen and picked up.
    private func points(_ s: CGSize) -> [(band: EQBand, at: CGPoint)] {
        var all = EQBand.allCases.compactMap { b in point(b, s).map { (band: b, at: $0) } }.sorted { ($0.at.x, $0.band.range.low) < ($1.at.x, $1.band.range.low) }
        for i in all.indices.dropFirst() {
            let dx = all[i].at.x - all[i - 1].at.x, need = 20 - dx
            guard need > 0, abs(all[i].at.y - all[i - 1].at.y) < 18 else { continue }
            let held = hand.dragging ? hand.band : nil // the one being dragged stays under the pointer
            all[i - 1].at.x -= held == all[i - 1].band ? 0 : held == all[i].band ? need : need / 2
            all[i].at.x += held == all[i].band ? 0 : held == all[i - 1].band ? need : need / 2
        }
        return all
    }
    private func nearest(_ p: CGPoint, _ s: CGSize) -> EQBand? {
        points(s).map { ($0.band, hypot($0.at.x - p.x, $0.at.y - p.y)) }.filter { $0.1 < 26 }.min { $0.1 < $1.1 }?.0
    }

    // MARK: Hands on

    private func press(_ p: CGPoint, _ clicks: Int, _ s: CGSize) {
        guard let b = nearest(p, s), let at = point(b, s) else { return }
        if clicks == 2 { model.set(keys(b.rawValue + "_enable"), isOn(b) ? 0 : 1); return }
        hand.band = b; hand.at = at; hand.dragging = true
        model.setEditing(keys(b.rawValue + "_freq") + keys(b.rawValue + "_gain"), true)
    }
    private func move(_ dx: CGFloat, _ down: CGFloat, _ fine: Bool, _ s: CGSize) {
        guard hand.dragging, let b = hand.band else { return }
        let k: CGFloat = fine ? 0.15 : 1
        hand.at.x += dx * k; hand.at.y += down * k
        if !isOn(b) { model.set(keys(b.rawValue + "_enable"), 1) }
        let g = Self.gain(hand.at.y, s)
        model.set(keys(b.rawValue + "_freq"), b.position(freq: Self.freq(hand.at.x, s)))
        model.set(keys(b.rawValue + "_gain"), EQBand.position(gain: abs(g) < 0.4 && !fine ? 0 : g))
    }
    private func release() {
        guard hand.dragging, let b = hand.band else { return }
        hand.dragging = false
        model.setEditing(keys(b.rawValue + "_freq") + keys(b.rawValue + "_gain"), false)
    }
    private func widen(_ p: CGPoint, _ by: Double, _ s: CGSize) -> Bool {
        guard let b = hand.dragging ? hand.band : nearest(p, s), let q = control(b.rawValue + "_q") else { return false }
        model.set(keys(b.rawValue + "_q"), q.normalized + by)
        return true
    }

    private var caption: String? {
        guard let b = hand.band, let v = shape(b) else { return nil }
        let f = v.freq < 1000 ? String(format: "%.0f Hz", v.freq) : String(format: "%.2f kHz", v.freq / 1000), g = abs(v.gain) < 0.05 ? 0 : v.gain
        let q = v.shelf == 0 ? String(format: "Q %.2f", v.q) : String(format: "Q %.0f %%", (control(b.rawValue + "_q")?.normalized ?? 0) * 100)
        return "\(b.title)   \(f)   \(String(format: "%+.1f dB", g))   \(q)" + (isOn(b) ? "" : "   off")
    }

    var body: some View {
        GeometryReader { g in
            Canvas { ctx, s in draw(ctx, s) }
                .overlay(alignment: .top) {
                    if let caption {
                        Text(caption).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(Theme.cream)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.75)).overlay(Capsule().strokeBorder(Theme.amber.opacity(0.35)))).padding(.top, 6)
                    }
                }
                .overlay(GraphSurface(press: { press($0, $1, g.size) }, move: { move($0, $1, $2, g.size) }, release: release,
                                      hover: { p in if !hand.dragging { let b = p.flatMap { nearest($0, g.size) }; if b != hand.band { hand.band = b } }; return hand.band != nil },
                                      widen: { widen($0, $1, g.size) }))
        }
        .help("Drag a point to set its frequency and gain. Scroll over it to change its Q. Double-click to turn the band on or off.")
        .accessibilityHidden(true) // the knobs below do the same
    }

    private func draw(_ ctx0: GraphicsContext, _ s: CGSize) {
        var ctx = ctx0
        let frame = Path(roundedRect: CGRect(origin: .zero, size: s), cornerRadius: 9), enabled = control("master_enable")?.isOn == true, color = enabled ? Theme.amber : Theme.dim
        ctx.fill(frame, with: .color(Theme.well)); ctx.stroke(frame, with: .color(.white.opacity(0.08)), lineWidth: 1)
        ctx.clip(to: frame)
        if hand.dragging, let b = hand.band { // as far as this band reaches
            let from = Self.x(b.range.low, s), to = Self.x(b.range.high, s)
            ctx.fill(Path(CGRect(x: from, y: 0, width: to - from, height: s.height)), with: .color(b.color(enabled).opacity(0.09)))
        }
        for f in [50.0, 100, 200, 500, 1000, 2000, 5000, 10000] {
            let x = Self.x(f, s)
            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: s.height)), with: .color(.white.opacity(0.05)))
            ctx.draw(Text(f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k").font(.system(size: 9)).foregroundColor(Theme.dim), at: CGPoint(x: x + 3, y: s.height - 9), anchor: .leading)
        }
        for d in [-18.0, -12, -6, 0, 6, 12, 18] {
            let y = Self.y(d, s)
            ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 1)), with: .color(.white.opacity(d == 0 ? 0.16 : 0.05)))
            if Int(d) % 12 == 0 { ctx.draw(Text(d > 0 ? "+\(Int(d))" : "\(Int(d))").font(.system(size: 9)).foregroundColor(Theme.dim), at: CGPoint(x: 6, y: y - 7), anchor: .leading) }
        }
        let active = EQBand.allCases.filter(isOn).compactMap(shape), low = cut("lc"), high = cut("hc")
        func total(_ f: Double) -> Double {
            var d = active.reduce(0) { $0 + Self.db($1, f) }
            if let low { d -= 10 * log10(1 + pow(low / f, 4)) }
            if let high { d -= 10 * log10(1 + pow(f / high, 4)) }
            return min(max(d, -60), 60)
        }
        var line = Path()
        for px in stride(from: 0, through: s.width, by: 2) {
            let p = CGPoint(x: px, y: Self.y(total(Self.freq(px, s)), s))
            if px == 0 { line.move(to: p) } else { line.addLine(to: p) }
        }
        var area = line; area.addLine(to: CGPoint(x: s.width, y: Self.y(0, s))); area.addLine(to: CGPoint(x: 0, y: Self.y(0, s))); area.closeSubpath()
        ctx.fill(area, with: .color(color.opacity(enabled ? 0.2 : 0.08)))
        if enabled { var glow = ctx; glow.addFilter(.blur(radius: 4)); glow.stroke(line, with: .color(color.opacity(0.7)), lineWidth: 4) }
        ctx.stroke(line, with: .color(color.opacity(enabled ? 1 : 0.6)), lineWidth: 2)

        for (b, c) in points(s) {
            let tint = b.color(enabled), n = EQBand.allCases.firstIndex(of: b)!, on = isOn(b), held = hand.band == b, r: CGFloat = held ? 10.5 : 8.5, dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            if held { ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r - 3, y: c.y - r - 3, width: 2 * r + 6, height: 2 * r + 6)), with: .color(tint.opacity(0.6)), lineWidth: 1.5) }
            ctx.fill(dot, with: .color(on ? tint : Theme.well))
            ctx.stroke(dot, with: .color(on ? .black.opacity(0.5) : tint), lineWidth: on ? 1 : 1.4)
            ctx.draw(Text("\(n + 1)").font(.system(size: 10, weight: .bold, design: .rounded)).foregroundColor(on ? .black : tint), at: c)
        }
    }
}

/// Mouse tracking over a graph, in its own coordinates from the top left.
private struct GraphSurface: NSViewRepresentable {
    let press: (CGPoint, Int) -> Void, move: (CGFloat, CGFloat, Bool) -> Void, release: () -> Void, hover: (CGPoint?) -> Bool, widen: (CGPoint, Double) -> Bool
    final class Surface: NSView {
        var actions: GraphSurface?
        private var last: NSPoint?
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        override func mouseMoved(with e: NSEvent) { (actions?.hover(at(e)) == true ? NSCursor.openHand : .arrow).set() }
        override func mouseExited(with e: NSEvent) { _ = actions?.hover(nil); NSCursor.arrow.set() }
        override func mouseDown(with e: NSEvent) { last = at(e); actions?.press(at(e), e.clickCount) }
        override func mouseDragged(with e: NSEvent) {
            guard let from = last else { return }
            let to = at(e); last = to
            actions?.move(to.x - from.x, to.y - from.y, e.modifierFlags.contains(.option))
        }
        override func mouseUp(with e: NSEvent) { finish() }
        override func viewWillMove(toWindow w: NSWindow?) { if w == nil { finish() } }
        private func finish() { if last != nil { last = nil; actions?.release() } }
        override func scrollWheel(with e: NSEvent) {
            let by = Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.0025 : 0.02) * (e.modifierFlags.contains(.option) ? 0.15 : 1)
            // The glide after lifting the fingers is ignored: it would overshoot.
            if !e.momentumPhase.isEmpty { return }
            if actions?.widen(at(e), by) != true { super.scrollWheel(with: e) }
        }
        override func magnify(with e: NSEvent) { _ = actions?.widen(at(e), -Double(e.magnification) * 0.5) } // spreading the fingers widens the bell
    }
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ v: Surface, context: Context) { v.actions = self }
}
