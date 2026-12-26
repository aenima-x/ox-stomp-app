// Renders the app's artwork. Usage: render <output folder> [samples] [scale] [name filter]
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import simd

typealias V = SIMD3<Float>
struct U {
    var camO = SIMD4<Float>(), camR = SIMD4<Float>(), camU = SIMD4<Float>(), camF = SIMD4<Float>()
    var dim = SIMD4<UInt32>()
    var cab = SIMD4<Float>(), spk = SIMD4<Float>(), look = SIMD4<Float>(), more = SIMD4<Float>(), extra = SIMD4<Float>()
    var mic = SIMD4<Float>(), ax = SIMD4<Float>(), ay = SIMD4<Float>(), az = SIMD4<Float>(), org = SIMD4<Float>()
}
func v4(_ v: V, _ w: Float = 0) -> SIMD4<Float> { .init(v, w) }

let args = CommandLine.arguments, out = args[1], samples = args.count > 2 ? Int(args[2])! : 400, scale = args.count > 3 ? Float(args[3])! : 1, filter = args.count > 4 ? args[4] : ""
let gpu = MTLCreateSystemDefaultDevice()!, queue = gpu.makeCommandQueue()!
let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("scene.metal"), encoding: .utf8)
func pipeline(_ cab: Int) throws -> MTLComputePipelineState {
    let o = MTLCompileOptions(); o.preprocessorMacros = ["CAB": NSNumber(value: cab)]
    return try gpu.makeComputePipelineState(function: gpu.makeLibrary(source: source, options: o).makeFunction(name: "render")!)
}
let cabPipe = try pipeline(1), micPipe = try pipeline(0)

func render(_ uIn: U, _ pipe: MTLComputePipelineState, _ w: Int, _ h: Int, _ name: String, spp: Int, exposure: Float) {
    var u = uIn; let start = Date()
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: w, height: h, mipmapped: false); td.usage = [.shaderRead, .shaderWrite]; td.storageMode = .shared
    let acc = gpu.makeTexture(descriptor: td)!, shd = gpu.makeTexture(descriptor: td)!
    let zero = [Float](repeating: 0, count: w * h * 4); for t in [acc, shd] { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: zero, bytesPerRow: w * 16) }
    var done = 0
    while done < spp { // short passes, so the Mac stays responsive
        let n = min(2, spp - done); u.dim = [UInt32(w), UInt32(h), UInt32(done), UInt32(n)]
        let b = queue.makeCommandBuffer()!, e = b.makeComputeCommandEncoder()!
        e.setComputePipelineState(pipe); e.setTexture(acc, index: 0); e.setTexture(shd, index: 1); e.setBytes(&u, length: MemoryLayout<U>.stride, index: 0)
        e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1)); e.endEncoding(); b.commit(); b.waitUntilCompleted()
        if let err = b.error { print(name, err); return }
        done += n
    }
    var c = zero, s = zero
    acc.getBytes(&c, bytesPerRow: w * 16, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0); shd.getBytes(&s, bytesPerRow: w * 16, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    var px = [UInt8](repeating: 0, count: w * h * 4)
    func tone(_ x: Float) -> Float { let v = x * exposure, y = (v * (2.51 * v + 0.03)) / (v * (2.43 * v + 0.59) + 0.14); let q = min(max(y, 0), 1); return q <= 0.0031308 ? q * 12.92 : 1.055 * pow(q, 1 / 2.4) - 0.055 }
    func edge(_ x: Int, _ w: Int) -> Float { let d = min(Float(x), Float(w - 1 - x)) / Float(w) * 6; let k = min(d, 1); return k * k * (3 - 2 * k) } // shadows fade out at the sides
    for i in 0..<(w * h) {
        let a = c[i * 4 + 3] / Float(spp), shade = s[i * 4 + 1] > 0 ? max(0, 1 - s[i * 4] / s[i * 4 + 1]) * 0.85 * edge(i % w, w) : 0, total = a + (1 - a) * shade
        for k in 0..<3 { px[i * 4 + k] = UInt8(max(0, min(255, (a > 0 ? tone(c[i * 4 + k] / c[i * 4 + 3]) : 0) * a * 255 + Float.random(in: 0..<1)))) }
        px[i * 4 + 3] = UInt8(max(0, min(255, total * 255 + 0.5)))
        for k in 0..<3 { px[i * 4 + k] = min(px[i * 4 + k], px[i * 4 + 3]) }
    }
    let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let url = URL(fileURLWithPath: "\(out)/\(name).heic"), d = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary); CGImageDestinationFinalize(d)
    print(name, String(format: "%.1fs", Date().timeIntervalSince(start)))
}

// MARK: Cabinets, in the pedal's order, after the equipment their names and UA's manual point to. No brand marks.
struct Cab {
    let name: String; var size: V, cols = 1, rows = 1, r: Float = 5.6, shell = 0, cloth = 0, trim = 1, corners = 1, panel: Float = 0, knobs: Float = 36
    var silver = false, alu = false, handles: Float = 1, side = false, mt: Float = 0.9, mb: Float = 0.9, ms: Float = 0.9, recess: Float = 0.8, foot: Float = 0.7, head: Float = 0, port = false, legs = false
}
// size in inches (W, H, D) · shell 0 black 1 tweed 2 white 3 red 4 brown · cloth 0 black 1 silver 2 oxblood 3 diamond 4 basket 5 salt & pepper 6 wheat
// trim 0 none 1 white 2 gold 3 aluminium · corners 0 none 1 chrome 2 black · knobs: tens for the first channel, units for the second
func tweed(_ n: String, _ s: V, _ c: Int, _ r: Int, _ rad: Float) -> Cab { Cab(name: n, size: s, cols: c, rows: r, r: rad, shell: 1, cloth: 2, trim: 0, corners: 0, mt: 2.8, mb: 2.4, ms: 1.5, recess: 0.6) }
func combo(_ n: String, _ s: V, _ c: Int, _ rad: Float, knobs: Float, silver: Bool = false, legs: Bool = false, alu: Bool = false) -> Cab {
    Cab(name: n, size: s, cols: c, r: rad, cloth: 1, trim: silver ? 3 : 0, panel: 2.8, knobs: knobs, silver: silver, alu: alu, mb: 1.1, recess: silver ? 0.5 : 0.3, legs: legs)
}
func stack(_ n: String, cloth: Int, trim: Int, corners: Int = 2, head: Float = 0, port: Bool = false) -> Cab {
    Cab(name: n, size: [30, 29.5, 14], cols: 2, rows: 2, cloth: cloth, trim: trim, corners: corners, handles: 0, side: true, mt: 1.1, mb: port ? 3.2 : 1.1, ms: 1.1, foot: 2.7, head: head, port: port)
}
let cabs: [Cab] = [
    combo("1x10_black_cha", [18, 16, 8.5], 1, 4.7, knobs: 30),
    combo("1x12_black_gb30", [24.5, 17.5, 9.5], 1, 5.6, knobs: 36),
    combo("1x12_black_lux", [24.5, 17.5, 9.5], 1, 5.6, knobs: 36),
    Cab(name: "1x12_redHK_JBLG125", size: [22, 19, 11.5], shell: 3, cloth: 0, trim: 0, corners: 0, alu: true, recess: 0.5),
    tweed("1x12_tweed_bluc15", [20, 16.75, 9.5], 1, 1, 5.4), tweed("1x12_tweed_gb25", [20, 16.75, 9.5], 1, 1, 5.4), tweed("1x12_tweed_jp12", [20, 16.75, 9.5], 1, 1, 5.4),
    combo("2x10_vibrolux", [25.5, 18, 9.5], 2, 4.7, knobs: 36, silver: true),
    Cab(name: "2x12_ace_top", size: [27.75, 21.5, 10.5], cols: 2, cloth: 3, trim: 2, corners: 2, handles: 3, mt: 1.3, mb: 1.1, ms: 1.1),
    Cab(name: "2x12_alnico_50", size: [28, 20.5, 12], cols: 2, cloth: 5, trim: 1, corners: 2),
    Cab(name: "2x12_black_8", size: [28, 20.5, 11], cols: 2, cloth: 0, trim: 0, corners: 1, alu: true),
    Cab(name: "2x12_boutique_d65", size: [29, 21, 11.5], cols: 2, cloth: 1, trim: 1, corners: 0, mb: 3.0, port: true),
    combo("2x12_silver_double", [26.5, 19.75, 10.5], 2, 5.6, knobs: 47, silver: true, legs: true),
    combo("2x12_twin_JBLD120", [26.5, 19.75, 10.5], 2, 5.6, knobs: 47, legs: true, alu: true),
    tweed("4x10_tweed_bman", [23.5, 22.5, 10.5], 2, 2, 4.7),
    stack("4x12_mar_GB30", cloth: 5, trim: 1, head: 1), stack("4x12_mar_V30", cloth: 0, trim: 1, head: 1), stack("4x12_mesa_V30", cloth: 0, trim: 0, corners: 1, head: 2),
    stack("4x12_super_80", cloth: 0, trim: 1, port: true), stack("4x12_vin_25_air", cloth: 4, trim: 1, head: 1), stack("4x12_vin_25_mids", cloth: 4, trim: 1, head: 1), stack("4x12_white_75", cloth: 0, trim: 1, port: true),
]
/// Every picture is taken from the same direction, so mics match any cabinet.
let yaw: Float = 0.36, pitch: Float = 0.10
let toCam = simd_normalize(V(-sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)))
let right = simd_normalize(simd_cross(V(0, 1, 0), toCam)), up = simd_cross(toCam, right)
let W = Int(1960 * scale), H = Int(700 * scale)
var layout: [String: Any] = [:]
for c in cabs {
    var u = U(); let foot = c.foot, tall = c.size.y + foot + (c.head > 0 ? 12 : 0)
    let framed = max(tall * (c.head > 0 ? 0.95 : 1), 21) // small cabinets look smaller than big ones, but not tiny
    let half: Float = 0.16, dist = framed * 0.60 / half
    let target = V(0, framed * 0.478, -c.size.z * 0.4), cam = target + toCam * dist
    u.camO = v4(cam); u.camR = v4(right); u.camU = v4(up); u.camF = v4(-toCam, half)
    u.cab = [c.size.x, c.size.y, c.size.z, c.panel]; u.spk = [Float(c.cols), Float(c.rows), c.r, c.alu ? 1 : 0]
    u.look = [Float(c.shell), Float(c.cloth), Float(c.trim), Float(c.corners)]; u.mic = [foot, c.head, c.port ? 1 : 0, c.legs ? 1 : 0]; u.more = [c.handles, c.side ? 1 : 0, c.mt, c.ms]; u.extra = [c.mb, c.knobs, c.silver ? 1 : 0, c.recess]
    // Where the mics go: in front of the lowest speakers.
    let ow = c.size.x / 2 - c.ms, topY = foot + c.size.y - c.mt - c.panel, botY = foot + c.mb, bh = (topY - botY) / 2
    let y = c.rows > 1 ? botY + bh / 2 : botY + bh, rad = min(c.r, min(ow / Float(c.cols), bh / Float(c.rows)) * 0.95)
    func project(_ p: V) -> [Double] { let q = p - cam, z = -simd_dot(q, toCam); return [Double(simd_dot(q, right) / z / half * Float(H) / Float(W) * 0.5 + 0.5), Double(0.5 - simd_dot(q, up) / z / half * 0.5), Double(1 / z / half * 0.5)] }
    layout[c.name] = [-1, 1].map { (s: Float) in project(V(c.cols > 1 ? s * ow / 2 : s * rad * 0.5, y, -0.7)) } // x, y, and inches as a share of the height
    if filter.isEmpty || "cab_\(c.name)".contains(filter) { render(u, cabPipe, W, H, "cab_\(c.name)", spp: samples, exposure: pow(framed / 23, 0.8)) } // tall stacks stand further from the lights
}
try JSONSerialization.data(withJSONObject: layout, options: [.sortedKeys, .prettyPrinted]).write(to: URL(fileURLWithPath: "\(out)/layout.json"))

// MARK: Microphones, in the pedal's order (6 is the direct signal, 7 is only a room mic).
let names = ["421", "57", "414", "160", "121", "67", "direct", "84"]
func pose(_ u: inout U, down b: V, spin: Float) {
    let y = -simd_normalize(b); var z = simd_normalize(V(0, 0, 1) - y * simd_dot(V(0, 0, 1), y)), x = simd_cross(y, z)
    let zz = z * cos(spin) + x * sin(spin); x = simd_cross(y, zz); z = zz
    u.ax = v4(x); u.ay = v4(y); u.az = v4(z)
}
for (i, n) in names.enumerated() {
    let sideAddress = [2, 4, 5].contains(i)
    // Portrait: the bare mic, 9 inches tall, leaning a little.
    var u = U(); u.mic = [Float(i), 1, 0, 0]
    let v = simd_normalize(V(-0.25, 0.22, 1)), r = simd_normalize(simd_cross(V(0, 1, 0), v)), t = simd_cross(v, r)
    pose(&u, down: i == 6 ? V(0, -1, 0) : V(-0.20, -1, 0.10), spin: i == 6 ? 0.35 : 0.35)
    let long: Float = [8, 6.1, 6.55, 6.05, 6.3, 8.1, 6, 7][i], middle = V(0, 0, 4) + V(u.ay.x, u.ay.y, u.ay.z) * (-long / 2)
    u.org = [0, 0, 4, 0]; u.camO = v4(middle + v * 30, 1); u.camR = v4(r); u.camU = v4(t); u.camF = v4(-v, i == 6 ? 5.8 : 4.45)
    if filter.isEmpty || "mic_\(n)".contains(filter) { render(u, micPipe, Int(420 * scale), Int(720 * scale), "mic_\(n)", spp: samples, exposure: 1.9) }
    if i >= 6 { continue }
    // In front of the speaker, from the cabinet's camera: 20 x 20 inches with the tip 3 inches below the top.
    for side in [Float(-1), 1] { for off in [false, true] {
        var u = U(); u.mic = [Float(i), 0, 0, 0]
        if sideAddress { pose(&u, down: V(side * (off ? 0.42 : 0.05), -1, off ? 0.10 : 0.04), spin: off ? side * 0.7 : 0) }
        else { pose(&u, down: off ? V(side * 1.0, -0.62, 0.62) : V(side * 0.12, -0.80, 0.62), spin: 0) }
        let headUp: Float = sideAddress ? 1.4 : 0 // side-address mics are aimed with the capsule, not the tip
        let tip = V(0, headUp, sideAddress ? 2.4 : 1.4)
        u.org = v4(tip); let centre = V(0, 0, 0) - up * 7
        u.camO = v4(centre + toCam * 60, 1); u.camR = v4(right); u.camU = v4(up); u.camF = v4(-toCam, 10)
        let id = "set_\(n)_\(side < 0 ? "l" : "r")\(off ? "_off" : "")"
        if filter.isEmpty || id.contains(filter) { render(u, micPipe, Int(1000 * scale), Int(1000 * scale), id, spp: samples, exposure: 1.45) }
    } }
}
