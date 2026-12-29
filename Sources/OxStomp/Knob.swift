import SwiftUI

final class KnobDrag: ObservableObject { var value = 0.0 }

/// Native mouse tracking: works on the first click and never moves the window or scrolls the page.
struct DragSurface: NSViewRepresentable {
    let began: () -> Void, moved: (CGFloat, CGFloat, Bool) -> Void, ended: () -> Void // right, up, Option held
    final class Surface: NSView {
        var began: () -> Void = {}, moved: (CGFloat, CGFloat, Bool) -> Void = { _, _, _ in }, ended: () -> Void = {}
        private var last: NSPoint?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { last = e.locationInWindow; began() }
        override func mouseDragged(with e: NSEvent) {
            guard let from = last else { return }
            let to = e.locationInWindow
            last = to
            moved(to.x - from.x, to.y - from.y, e.modifierFlags.contains(.option))
        }
        override func mouseUp(with e: NSEvent) { finish() }
        /// Also when the knob disappears mid-drag, so the control is not left marked as being edited.
        override func viewWillMove(toWindow w: NSWindow?) { if w == nil { finish() } }
        private func finish() { if last != nil { last = nil; ended() } }
    }
    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ v: Surface, context: Context) { v.began = began; v.moved = moved; v.ended = ended }
}

/// How a knob looks on a printed panel: the colour of the lettering and marks, and a metal or black cap. Without one it has the app's lit ring.
struct KnobStyle { var ink: Color, metal = false, scale: CGFloat = 1 }

/// A rotary control bound to one or more linked pedal controls.
/// Drag up or down to turn it; hold Option for fine steps. Click what it reads to type a value.
struct Knob: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var size: CGFloat = 58
    var centered = false
    var pan = false // reads L, C or R, and catches at the centre
    var catches = false // at the centre, where it means zero
    var ends: (String, String)? = nil // what its two ends mean
    var idle: String? = nil // why it does nothing, shown dimmed while the pedal gives it no value ("--")
    var name: String? = nil // in full, where the label is short or missing
    var style: KnobStyle? = nil
    @StateObject private var drag = KnobDrag()
    @StateObject private var typing = Typing()

    var body: some View {
        if let c = model.controls[keys[0]] {
            let off = idle != nil && c.shown == "--", reading = off ? idle! : pan ? c.side : c.shown
            VStack(spacing: style != nil ? 0 : size < 40 ? 2 : 5) {
                if !label.isEmpty { Text(label).font(style.map { .system(size: 10.5 * $0.scale, weight: .bold, design: .rounded) } ?? Theme.label(size < 30 ? 10 : 11)).foregroundStyle(style?.ink ?? Theme.dim).lineLimit(1).fixedSize() }
                KnobFace(value: c.normalized, centered: centered, style: style).opacity(off ? 0.45 : 1).frame(width: size + 16, height: size + 16)
                    .overlay(DragSurface(
                        began: { drag.value = model.controls[keys[0]]?.normalized ?? 0; model.setEditing(keys, true) },
                        moved: { dx, dy, fine in
                            drag.value = min(max(drag.value + Double(dx + dy) / 190 * (fine ? 0.15 : 1), 0), 1)
                            model.set(keys, (pan || catches) && !fine && abs(drag.value - 0.5) < 0.015 ? 0.5 : drag.value)
                        },
                        ended: { model.setEditing(keys, false) }))
                    .help((name.map { $0 + ". " } ?? "") + "Drag up or down. Hold Option for fine control.")
                Reading(model: model, name: name ?? label, keys: keys, text: reading, font: .system(size: (style == nil && size < 30 ? 9.5 : 11) * (style?.scale ?? 1), weight: style == nil ? .medium : .semibold, design: .monospaced),
                        ink: (style?.ink ?? Theme.cream).opacity(off ? 0.6 : 1), k: style?.scale ?? 1, idle: off, typing: typing)
                    .frame(minWidth: ends == nil ? nil : size + 16)
                    .overlay(alignment: .topLeading) { end(ends?.0, .leading) }.overlay(alignment: .topTrailing) { end(ends?.1, .trailing) }
            }
            .frame(minWidth: size + (size < 30 ? 14 : 18))
            .zIndex(typing.open ? 1 : 0)
            .accessibilityElement(children: typing.open ? .contain : .ignore).accessibilityLabel(name ?? label).accessibilityValue(reading)
            .accessibilityAdjustableAction { model.set(keys, c.normalized + ($0 == .increment ? 0.02 : -0.02)) }
        }
    }

    /// Under the end of the scale, beside the value.
    private func end(_ text: String?, _ side: HorizontalAlignment) -> some View {
        let k = style?.scale ?? 1
        return Text(text ?? "").font(.system(size: 7.5 * k, weight: .bold, design: .rounded)).foregroundStyle((style?.ink ?? Theme.dim).opacity(0.75)).fixedSize().offset(y: -5 * k)
            .alignmentGuide(side) { $0.width / 2 - (side == .leading ? 1 : -1) * size * 0.14 }
    }
}

struct KnobFace: View {
    let value: Double
    var centered = false
    var style: KnobStyle? = nil
    var body: some View {
        Canvas { ctx, s in
            let mid = CGPoint(x: s.width / 2, y: s.height / 2), outer = min(s.width, s.height) / 2 - 1, r = outer - (style == nil ? 8 : max(7, outer * 0.17))
            func angle(_ v: Double) -> Angle { .degrees(135 + 270 * v) }
            func point(_ v: Double, _ radius: CGFloat) -> CGPoint { let a = angle(v).radians; return CGPoint(x: mid.x + cos(a) * radius, y: mid.y + sin(a) * radius) }
            func arc(_ from: Double, _ to: Double) -> Path { var p = Path(); p.addArc(center: mid, radius: outer - 2, startAngle: angle(min(from, to)), endAngle: angle(max(from, to)), clockwise: false); return p }
            func disc(_ radius: CGFloat, dy: CGFloat = 0) -> Path { Path(ellipseIn: CGRect(x: mid.x - radius, y: mid.y - radius + dy, width: radius * 2, height: radius * 2)) }

            if let style {
                for i in 0...10 {
                    let major = i % 5 == 0
                    var mark = Path(); mark.move(to: point(Double(i) / 10, r + 2.5)); mark.addLine(to: point(Double(i) / 10, outer - (major ? 0 : 1.5)))
                    ctx.stroke(mark, with: .color(style.ink.opacity(major ? 1 : 0.75)), lineWidth: major ? 1.8 : 1.1)
                }
            } else {
                ctx.stroke(arc(0, 1), with: .color(.black.opacity(0.55)), style: .init(lineWidth: 3.5, lineCap: .round))
                let lit = arc(centered ? 0.5 : 0, value)
                var glow = ctx; glow.addFilter(.blur(radius: 3)); glow.stroke(lit, with: .color(Theme.amber.opacity(0.6)), lineWidth: 4)
                ctx.stroke(lit, with: .color(Theme.amber), style: .init(lineWidth: 3, lineCap: .round))
            }

            var shadow = ctx; shadow.addFilter(.blur(radius: 4)); shadow.fill(disc(r, dy: 4), with: .color(.black.opacity(0.65)))
            // Skirt with grip notches that turn with the value.
            ctx.fill(disc(r), with: .linearGradient(Gradient(colors: [Color(white: 0.36), Color(white: 0.09)]), startPoint: CGPoint(x: mid.x, y: mid.y - r), endPoint: CGPoint(x: mid.x, y: mid.y + r)))
            for i in 0..<30 {
                let v = value + Double(i) / 30 * 360 / 270
                var notch = Path(); notch.move(to: point(v, r - 0.5)); notch.addLine(to: point(v, r * 0.84))
                ctx.stroke(notch, with: .color(.black.opacity(0.5)), lineWidth: 1.4)
            }
            // Brushed metal cap.
            let cap = r * 0.76
            let shine = style.map(\.metal) ?? true ? [0.30, 0.62, 0.34, 0.24, 0.52, 0.30, 0.20, 0.44, 0.30] : [0.10, 0.19, 0.11, 0.08, 0.16, 0.10, 0.07, 0.14, 0.10]
            ctx.fill(disc(cap), with: .conicGradient(Gradient(colors: shine.map { Color(red: $0 * 1.03, green: $0 * 0.99, blue: $0 * 0.94) }), center: mid, angle: .degrees(-60)))
            ctx.stroke(disc(cap), with: .color(.black.opacity(0.6)), lineWidth: 1)
            ctx.stroke(disc(cap - 1), with: .linearGradient(Gradient(colors: [.white.opacity(0.45), .clear]), startPoint: CGPoint(x: mid.x, y: mid.y - cap), endPoint: mid), lineWidth: 0.8)
            var pointer = Path(); pointer.move(to: point(value, cap * 0.38)); pointer.addLine(to: point(value, r * 0.95))
            ctx.stroke(pointer, with: .color(.black.opacity(0.6)), style: .init(lineWidth: 4.5, lineCap: .round))
            ctx.stroke(pointer, with: .color(Theme.cream), style: .init(lineWidth: 2.4, lineCap: .round))
        }
    }
}
