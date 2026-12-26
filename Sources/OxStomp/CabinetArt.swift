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
    /// Per cabinet, for each mic: x and y of its speaker in the picture, and one inch as a share of the picture's height.
    static let layout: [String: [[Double]]] = {
        guard let url = folder?.appendingPathComponent("layout.json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [[Double]]].self, from: data)) ?? [:]
    }()
    static let mics = ["421", "57", "414", "160", "121", "67", "direct"]
    /// Room positions, in the pedal's order. A stereo pair shows the mic twice.
    static let room: [(id: String, pair: Bool)] = [("414", true), ("121", true), ("67", false), ("67", false), ("84", false), ("121", false)]
}

/// The selected cabinet in the studio, with both mics in front of it.
struct CabinetScene: View {
    struct Mic { var index: Int, offAxis: Bool, muted: Bool }
    let cab: String, mics: [Mic]
    private let aspect = 2.8, micScale = 1.5 // mics are drawn larger than life, or they would be hard to tell apart

    var body: some View {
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
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.09)))
        .accessibilityElement().accessibilityLabel("Cabinet \(cab.replacingOccurrences(of: "_", with: " "))")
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
    var pair = false, muted = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(RadialGradient(colors: [Color(red: 0.36, green: 0.31, blue: 0.27), Color(red: 0.10, green: 0.088, blue: 0.08)], center: UnitPoint(x: 0.5, y: 0.35), startRadius: 4, endRadius: 100))
            if let image = Art.image("mic_" + id) {
                if pair { picture(image).scaleEffect(0.82).offset(x: -13, y: -8).brightness(-0.12); picture(image).scaleEffect(0.82).offset(x: 11, y: 8) } else { picture(image) }
            }
        }
        .frame(width: 66, height: 142)
        .clipShape(RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.09)))
        .saturation(muted ? 0 : 1).opacity(muted ? 0.45 : 1).accessibilityHidden(true)
    }
    private func picture(_ i: NSImage) -> some View { Image(nsImage: i).resizable().interpolation(.high).scaledToFill().frame(width: 66, height: 134).shadow(color: .black.opacity(0.5), radius: 4, x: 2, y: 4) }
}
