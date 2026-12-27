import SwiftUI

/// Pictures rendered from our own 3D models by art/render.swift; build.sh copies them into the app.
@MainActor
enum Art {
    private static let folder: URL? = ProcessInfo.processInfo.environment["OX_ART"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL?.appendingPathComponent("Art")
    private static var cache: [String: NSImage] = [:]
    static func image(_ name: String) -> NSImage? {
        if let hit = cache[name] { return hit }
        guard let url = folder?.appendingPathComponent(name + ".heic"), let image = NSImage(contentsOf: url) else { return nil }
        cache[name] = image
        return image
    }
    /// Pictures supplied by the owner (art/import-gear.sh). They are optional: without them the app's own renders are used.
    static func gear(_ name: String) -> NSImage? {
        let key = "gear/" + name
        if let hit = cache[key] { return hit }
        guard let url = folder?.appendingPathComponent(key + ".png"), let image = NSImage(contentsOf: url) else { return nil }
        cache[key] = image
        return image
    }
    /// The console's fader and buttons, designed by the owner.
    static func desk(_ name: String) -> NSImage? {
        let key = "desk/" + name
        if let hit = cache[key] { return hit }
        guard let url = folder?.appendingPathComponent(key + ".png"), let image = NSImage(contentsOf: url) else { return nil }
        cache[key] = image
        return image
    }
    /// Per cabinet, for each mic: x and y of its speaker in the picture, and one inch as a share of the picture's height.
    static let layout: [String: [[Double]]] = {
        guard let url = folder?.appendingPathComponent("layout.json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [[Double]]].self, from: data)) ?? [:]
    }()
    static let mics = ["421", "57", "414", "160", "121", "67", "direct"]
    /// Room positions, in the pedal's order. A stereo pair shows the mic twice.
    static let gearRoom = ["stereo_con", "stereo_rib", "man", "67", "84", "121"]
    static let room: [(id: String, pair: Bool)] = [("414", true), ("121", true), ("67", false), ("67", false), ("84", false), ("121", false)]
}

/// The pedal's logo in one colour. It is the owner's picture, so it may not be there.
struct Logo: View {
    let color: Color, width: CGFloat
    var body: some View {
        if let logo = Art.gear("logo") {
            Image(nsImage: logo).renderingMode(.template).resizable().interpolation(.high).scaledToFit().foregroundStyle(color).frame(width: width).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The selected cabinet in the studio, with both mics in front of it.
struct CabinetScene: View {
    struct Mic { var index: Int, offAxis: Bool, muted: Bool }
    let cab: String, mics: [Mic]
    var rug = false // a rug under the gear, while the room is damped
    private let aspect = 2.8, micScale = 1.5 // mics are drawn larger than life, or they would be hard to tell apart

    var body: some View {
        Group {
            if let studio = Art.gear("studio"), let picture = Art.gear("cab_" + cab) { photographed(studio, picture) } else { rendered }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.09)))
        .allowsHitTesting(false) // the picture is larger than its frame, and clipping alone would leave the hidden part taking clicks
        .accessibilityElement().accessibilityLabel("Cabinet: \(Gear.cab(cab))" + (rug ? ", on a rug" : ""))
    }

    /// Every layer is a full picture of the same shot, so they are simply stacked.
    private func photographed(_ studio: NSImage, _ picture: NSImage) -> some View {
        GeometryReader { g in
            let aspect = studio.size.width / studio.size.height
            // Up to 14% may be cut off the top, where no cabinet reaches. A wider frame continues the room mirrored on both sides, fading to dark.
            let h = min(max(g.size.height, g.size.width / aspect), g.size.height / 0.86), w = h * aspect
            let x = g.size.width / 2, y = g.size.height - h / 2
            let layer = { (i: NSImage) in Image(nsImage: i).resizable().interpolation(.high).frame(width: w, height: h) }
            ZStack(alignment: .topLeading) {
                Theme.well
                if w < g.size.width { ForEach([-1.0, 1.0], id: \.self) { layer(studio).scaleEffect(x: -1).position(x: x + $0 * (w - 0.5), y: y) } }
                layer(studio).position(x: x, y: y)
                if let image = Art.gear("rug") { layer(image).opacity(rug ? 1 : 0).animation(.easeInOut(duration: 0.25), value: rug).position(x: x, y: y) }
                // The cabinet's shadow reaches the picture's edge, so it is faded out before it.
                layer(picture).mask(LinearGradient(stops: [.init(color: .black, location: 0.8), .init(color: .clear, location: 0.98)], startPoint: .leading, endPoint: .trailing)).position(x: x, y: y)
                ForEach(mics.indices, id: \.self) { i in
                    if Art.mics.indices.contains(mics[i].index), let image = Art.gear("set\(i + 1)_\(Art.mics[mics[i].index])\(mics[i].offAxis ? "_off" : "")") {
                        layer(image).saturation(mics[i].muted ? 0 : 1).opacity(mics[i].muted ? 0.35 : 1).position(x: x, y: y)
                    }
                }
                let side = max(0, (g.size.width - w) / 2 / g.size.width), edge = side > 0 ? 0.85 : 0.35
                LinearGradient(stops: [.init(color: .black.opacity(edge), location: 0), .init(color: .clear, location: side + 0.08), .init(color: .clear, location: 0.92 - side), .init(color: .black.opacity(edge), location: 1)], startPoint: .leading, endPoint: .trailing).allowsHitTesting(false)
                ForEach(mics.indices, id: \.self) { i in tag(i).position(x: x - w / 2 + (i == 0 ? 0.155 : 0.385) * w, y: g.size.height - 18) }
            }
        }
    }

    private var rendered: some View {
        GeometryReader { g in
            let h = max(g.size.height, g.size.width / aspect), w = h * aspect
            let left = (g.size.width - w) / 2, top = (g.size.height - h) / 2
            ZStack(alignment: .topLeading) {
                Theme.well
                if let image = Art.image("cab_" + cab) { Image(nsImage: image).resizable().interpolation(.high).frame(width: w, height: h).position(x: g.size.width / 2, y: g.size.height / 2) }
                if let spots = Art.layout[cab] {
                    ForEach(mics.indices.filter { spots.indices.contains($0) }, id: \.self) { i in
                        let s = spots[i], x = left + s[0] * w, y = top + s[1] * h, side = 20 * s[2] * h * micScale
                        // The sprite is 20 inches square, with the speaker's centre 3 inches below its top.
                        if Art.mics.indices.contains(mics[i].index), let image = Art.image("set_\(Art.mics[mics[i].index])_\(i == 0 ? "l" : "r")\(mics[i].offAxis ? "_off" : "")") {
                            Image(nsImage: image).resizable().interpolation(.high).frame(width: side, height: side).position(x: x, y: y + side * 0.35)
                                .saturation(mics[i].muted ? 0 : 1).opacity(mics[i].muted ? 0.35 : 1)
                        }
                    }
                    ForEach(mics.indices.filter { spots.indices.contains($0) }, id: \.self) { i in tag(i).position(x: left + spots[i][0] * w + (i == 0 ? -40 : 48), y: g.size.height - 18) }
                }
                LinearGradient(colors: [.black.opacity(0.35), .clear, .clear, .black.opacity(0.35)], startPoint: .leading, endPoint: .trailing).allowsHitTesting(false)
            }
        }
    }

    private func tag(_ i: Int) -> some View {
        let direct = Art.mics.indices.contains(mics[i].index) && Art.mics[mics[i].index] == "direct"
        return Text(direct ? "\(i + 1) DI" : "\(i + 1)").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(.black)
            .padding(.horizontal, direct ? 7 : 0).frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(mics[i].muted ? Color(white: 0.45) : Theme.amber)).shadow(color: .black.opacity(0.6), radius: 3, y: 1)
    }
}

/// Close-up of a microphone for its panel.
struct MicPortrait: View {
    let id: String
    var gear: String? = nil // name of the owner's picture, when it differs
    var pair = false, muted = false
    var width: CGFloat = 66, height: CGFloat = 142
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(RadialGradient(colors: [Color(red: 0.36, green: 0.31, blue: 0.27), Color(red: 0.10, green: 0.088, blue: 0.08)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 4, endRadius: 100))
            if let image = Art.gear("front_" + (gear ?? id)) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(.horizontal, 3).padding(.vertical, 6).shadow(color: .black.opacity(0.5), radius: 4, x: 2, y: 4)
            } else if let image = Art.image("mic_" + id) {
                if pair { picture(image).scaleEffect(0.82).offset(x: -13, y: -8).brightness(-0.12); picture(image).scaleEffect(0.82).offset(x: 11, y: 8) } else { picture(image) }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.09)))
        .saturation(muted ? 0 : 1).overlay { if muted { RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.55)) } }.accessibilityHidden(true)
    }
    private func picture(_ i: NSImage) -> some View { Image(nsImage: i).resizable().interpolation(.high).scaledToFill().frame(width: width, height: height - 8).shadow(color: .black.opacity(0.5), radius: 4, x: 2, y: 4) }
}
