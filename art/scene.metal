// Path tracer for the app's artwork. Everything is modelled here with distance functions.
// Compiled twice: CAB=1 (cabinet in a studio) and CAB=0 (microphones). Units are inches.
#include <metal_stdlib>
using namespace metal;

struct U {
    float4 camO, camR, camU, camF;   // camO.w: 1 = orthographic; camF.w: half height (tan or inches)
    uint4 dim;                       // width, height, first sample, samples
    float4 cab, spk, look, more, extra;
    float4 mic;                      // model, 1 = portrait
    float4 ax, ay, az, org;          // mic axes in the world, and its tip
};
struct Mat { float3 a; float rough, metal, open; float3 e; };
struct Hit { float t; float id; float3 p; };

// MARK: helpers
static uint pcg(thread uint& s) { s = s * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28) + 4)) ^ s) * 277803737u; return (w >> 22) ^ w; }
static float rnd(thread uint& s) { return pcg(s) * 2.3283064e-10f; }
static float h31(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.x + p.y) * p.z); }
static float h21(float2 p) { return h31(float3(p, 7.7)); }
static float noise(float3 p) {
    float3 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f);
    float4 a = float4(h31(i), h31(i + float3(1,0,0)), h31(i + float3(0,1,0)), h31(i + float3(1,1,0)));
    float4 b = float4(h31(i + float3(0,0,1)), h31(i + float3(1,0,1)), h31(i + float3(0,1,1)), h31(i + float3(1,1,1)));
    float4 c = mix(a, b, f.z); float2 d = mix(c.xz, c.yw, f.x); return mix(d.x, d.y, f.y);
}
static float fbm(float3 p) { return noise(p) * .55 + noise(p * 2.03 + 3.1) * .28 + noise(p * 4.1 + 9.2) * .17; }
static float cells(float3 p) { // distance to the nearest random point: leather-like grain
    float3 i = floor(p), f = fract(p); float d = 9;
    for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) {
        float3 g = float3(x, y, z), o = float3(h31(i + g), h31(i + g + 19.1), h31(i + g + 47.7)); float3 r = g + o - f; d = min(d, dot(r, r)); }
    return sqrt(d);
}
static float box(float3 p, float3 b, float r) { float3 q = abs(p) - b + r; return length(max(q, 0.f)) + min(max3(q.x, q.y, q.z), 0.f) - r; }
static float cylz(float3 p, float r, float h) { float2 d = float2(length(p.xy) - r, abs(p.z) - h); return length(max(d, 0.f)) + min(max(d.x, d.y), 0.f); }
static float cyly(float3 p, float r, float h) { return cylz(p.xzy, r, h); }
static float caps(float3 p, float3 a, float3 b, float r) { float3 pa = p - a, ba = b - a; return length(pa - ba * saturate(dot(pa, ba) / dot(ba, ba))) - r; }
/// Turned part from y0 (radius r0) down to y1 (radius r1), edges rounded by k.
static float tap(float3 p, float y0, float y1, float r0, float r1, float k) {
    float h = (y0 - y1) * .5 - k; r0 -= k; r1 -= k;
    float2 q = float2(length(p.xz), p.y - (y0 + y1) * .5), k1 = float2(r0, h), k2 = float2(r0 - r1, 2 * h);
    float2 ca = float2(q.x - min(q.x, q.y < 0 ? r1 : r0), abs(q.y) - h), cb = q - k1 + k2 * saturate(dot(k1 - q, k2) / dot(k2, k2));
    return (cb.x < 0 && ca.y < 0 ? -1.f : 1.f) * sqrt(min(dot(ca, ca), dot(cb, cb))) - k;
}
static float bezier(float3 p, float3 a, float3 b, float3 c) {
    float d = 1e5; float3 q = a;
    for (int i = 1; i <= 10; i++) { float t = i / 10.f; float3 n = mix(mix(a, b, t), mix(b, c, t), t); d = min(d, caps(p, q, n, 0)); q = n; }
    return d;
}
static void add(thread float2& r, float d, float m) { if (d < r.x) r = float2(d, m); }

#if CAB
// MARK: cabinet
// For cabinets u.mic holds: foot height, head on top (0 none, 1 British, 2 modern American), port, tilt-back legs.
#define FOOT (u.mic.x)
constant float3 HEAD = float3(14.5, 5.3, 4.4); // half size of an amplifier head

/// What sits at position x of a control panel: 1 jacks, 2 knob, 3 lamp, 4 switch. Returns the kind; cx is its centre.
static int slot(float x, float ow, float n1, float n2, int style, thread float& cx, thread float& st) {
    int lead = style == 1 ? 2 : 1, a = lead + int(n1), mid = n2 > 0 ? 1 : 0, b = a + mid + int(n2), tail = style == 0 ? 1 : 3, N = b + tail;
    st = (2 * ow - 1.4) / N; int i = clamp(int(floor((x + ow - .7) / st)), 0, N - 1); cx = -ow + .7 + (i + .5) * st;
    if (i < lead) return 1; if (i < a) return 2; if (i < a + mid) return 1; if (i < b) return 2;
    return style == 0 ? 3 : i == N - 1 ? 3 : 4;
}
/// A panel with its knobs, jacks, switches and lamp. c: from the panel's centre, z outwards.
static void controls(thread float2& r, float3 c, float ow, float hh, float n1, float n2, int style, float id) {
    float plate = box(c, float3(ow, hh, .07), .02); add(r, plate, id);
    if (plate > 1.6) return;
    float cx, st; int k = slot(c.x, ow, n1, n2, style, cx, st); float3 q = c - float3(cx, -.1, 0);
    float d = 1e5, m = 6;
    if (k == 2) {
        float skirt = cylz(q - float3(0, 0, .14), style == 0 ? .5 : .46, .1) - .02, top = cylz(q - float3(0, 0, .4), style == 0 ? .33 : .40, .26) - .03, cap = cylz(q - float3(0, 0, .7), style == 0 ? .22 : .32, .02);
        d = min(skirt, top); if (cap < d) { d = cap; m = style == 1 ? 27 : 16; }
    } else if (k == 1) { float3 j = q; if (style == 1) j.y = abs(j.y) - .5; else j.x = abs(j.x) - .42; d = max(cylz(j, .3, .14), .15 - length(j.xy)); m = 16; }
    else if (k == 3) { float ring = cylz(q, .36, .1); d = length(q - float3(0, 0, .08)) - .27; m = 15; if (ring < d) { d = ring; m = 16; } }
    else if (style == 1) { d = box(q - float3(0, 0, .12), float3(.34, .55, .12), .05); m = 28; }
    else { d = min(cylz(q, .24, .1), caps(q, float3(0), float3(0, .3, .5), .08)); m = 16; }
    // Never step past the edge of this slot into the next one.
    float border = st * .5 - abs(c.x - cx) + .12; add(r, min(d, max(border, .12f)), d <= border ? m : id);
}
static float3 boundLo(constant U& u) { return float3(-u.cab.x * .5 - .6, 0, -u.cab.z - .3); }
static float3 boundHi(constant U& u) { return float3(u.cab.x * .5 + .6, u.cab.y + FOOT + (u.mic.y > 0 ? 2 * HEAD.y + 2 : 2), .6); }

static float2 map(float3 w, constant U& u) {
    float W = u.cab.x * .5, H = u.cab.y * .5, D = u.cab.z * .5, ph = u.cab.w;
    float3 p = w - float3(0, H + FOOT, -D);
    float2 r = float2(1e5, 0);
    float whole = box(p, float3(W, H, D), .5);
    float ow = W - u.more.w, top = H - u.more.z, bot = -H + u.extra.x, oh = (top - bot) * .5;
    float3 a = p - float3(0, (top + bot) * .5, D);
    float shell = max(whole, -box(a, float3(ow, oh, 6.5), .3));
    if (u.mic.z > 0) { float3 o = p - float3(0, -H + u.extra.x * .5 + .1, D); o.x = abs(o.x) - (u.spk.x > 1 ? W * .42 : 0); shell = max(shell, -box(o, float3(W * .3, .85, 5), .8)); }
    add(r, shell, 1);
    if (u.look.w > 0) { // metal corners with a screw each
        float3 q = abs(p) - float3(W, H, D);
        float c = max(whole - .06, length(q + .25) - 1.75);
        add(r, c, 4);
        add(r, length(q + float3(.02, .95, .95)) - .13, 16); add(r, length(q + float3(.95, .95, .02)) - .13, 16);
    }
    float3 f = p; f.xz = abs(f.xz) - float2(W - 2.4, D - 2.4);
    if (FOOT > 2) { // casters
        float3 q = f; q.y += H + FOOT - 1.25; add(r, cylz(q.zyx, 1.22, .5) - .03, 10); add(r, cylz(q.zyx, .5, .62), 16);
        add(r, box(f + float3(0, H + .12, 0), float3(1.3, .12, 1.5), .05), 16); add(r, max(box(q - float3(0, .55, 0), float3(.78, .95, .7), .1), -box(q - float3(0, .3, 0), float3(.62, 1.0, 2), .05)), 16);
    } else { f.y += H + .3; add(r, cyly(f, .75, .4), 10); }
    if (u.mic.w > 0) { // tilt-back legs folded along the sides
        float3 q = p; q.x = abs(q.x) - W - .12; add(r, max(caps(q, float3(0, -H + 1.6, D - 2.2), float3(0, H * .35, -D + 2.4), .55), abs(q.x) - .07), 16);
        add(r, cylz((q - float3(.08, -H + 1.6, D - 2.2)).zyx, .32, .12), 16);
    }

    float bh = oh - ph * .5;
    float3 b = a; b.y += ph * .5;
    add(r, box(b + float3(0, 0, u.extra.w), float3(ow, bh, .04), .02), 2);
    if (u.look.z > 0) {
        float2 g = abs(b.xy) - float2(ow - .15, bh - .15);
        float fr = length(max(g, 0.f)) + min(max(g.x, g.y), 0.f);
        add(r, length(float2(fr, b.z + u.extra.w - .18)) - .14, 3);
    }
    if (u.look.y == 3) add(r, box(b - float3(0, bh * .70, -u.extra.w + .1), float3(ow, .17, .12), .08), 29); // gilt strip across the diamond cloth
    // Baffle and speakers behind the cloth
    float R = min(u.spk.z, min(ow / u.spk.x, bh / u.spk.y) * .95);
    float2 s = b.xy;
    if (u.spk.x > 1) s.x = abs(s.x) - ow * .5;
    if (u.spk.y > 1) s.y = abs(s.y) - bh * .5;
    float rr = length(s), z = b.z + 1.5;
    add(r, max(box(b + float3(0, 0, 1.65), float3(ow, bh, .4), .04), R - rr), 14);
    float cap = R * .29, edge = R * .8;
    float pr = rr > edge ? .12 * abs(sin((rr - edge) / (R - edge) * 9.4)) - .35 : -.35 - (edge - rr) * .5;
    if (rr < cap) pr = -.35 - (edge - cap) * .5 + sqrt(max(cap * cap - rr * rr, 0.f)) * .55;
    add(r, max((z - pr) * .75, rr - R - .2), rr < cap ? 9 : rr > edge ? 8 : 7);

    if (ph > 0) { // control panel, leaning back
        float3 c = a - float3(0, oh - ph * .5, -.75);
        float cs = cos(.28f), sn = sin(.28f); c.yz = float2(cs * c.y - sn * c.z, sn * c.y + cs * c.z);
        controls(r, c, ow, ph * .52, floor(u.extra.y / 10), fmod(u.extra.y, 10.f), 0, 5);
    }
    if (u.more.x > 0) { // strap handle on top
        float L = u.more.x > 1 ? 2.9 : 4.3; float3 h = p - float3(0, H, 0); if (u.more.x > 1) h.x -= 8.6 * clamp(round(h.x / 8.6), -1.f, 1.f);
        float arch = .28 + .75 * (1 - h.x * h.x / (L * L * 1.08));
        add(r, box(h - float3(0, max(arch, .1f), 0), float3(L, .12, .5), .1) * .8, 13);
        h.x = abs(h.x) - L; add(r, box(h - float3(0, .16, 0), float3(.6, .2, .62), .12), 4);
    }
    if (u.mic.y > 0) { // amplifier head on top
        float3 h = w - float3(0, FOOT + u.cab.y + .4 + HEAD.y, -HEAD.z - .7), e = h - float3(0, 0, HEAD.z); int k = int(u.mic.y);
        float iw = HEAD.x - .9, ih = HEAD.y - .9;
        float v = max(box(h, HEAD, .5), -box(e, float3(iw, ih, 1.1), .25)); add(r, v, 1);
        float ch = 1.35; // half height of the control strip
        controls(r, e - float3(0, -ih + ch + .15, -.62), iw - .1, ch, k == 1 ? 6 : 8, 0, k, 25);
        add(r, box(e - float3(0, ch + .1, -.75), float3(iw, ih - ch - .1, .1), .04), k == 1 ? 1 : 26);
        if (k == 1) { float2 g = abs(e.xy) - float2(iw - .1, ih - .1); float fr = length(max(g, 0.f)) + min(max(g.x, g.y), 0.f); add(r, length(float2(fr, e.z + .42)) - .13, 3);
            add(r, box(e - float3(0, -ih + 2 * ch + .32, -.55), float3(iw - .1, .1, .12), .05), 3); }
        else { float3 g = e - float3(0, ch + .1, -.64); add(r, box(g, float3(7.5, 1.35, .1), .6), 14); g.x -= .5 * clamp(round(g.x / .5), -13.f, 13.f); add(r, box(g, float3(.12, 1.1, .16), .05), 16); }
        float3 q = abs(h) - HEAD; float c = max(box(h, HEAD, .5) - .06, length(q + .25) - 1.5); add(r, c, 4);
        float3 t = h - float3(0, HEAD.y, 0); float arch = .28 + .75 * (1 - t.x * t.x / 20.f); add(r, box(t - float3(0, max(arch, .1f), 0), float3(4.3, .12, .5), .1) * .8, 13); t.x = abs(t.x) - 4.3; add(r, box(t - float3(0, .16, 0), float3(.6, .2, .62), .12), 16);
        h.xz = abs(h.xz) - float2(HEAD.x - 1.6, HEAD.z - 1.4); add(r, cyly(h + float3(0, HEAD.y + .2, 0), .6, .22), 10);
    }
    if (u.more.y > 0) { // recessed side handles
        float3 h = p; h.x = abs(h.x) - W; h.y -= H * .15;
        add(r, max(box(h, float3(.12, 1.9, 3.3), .1), -box(h, float3(1, 1.25, 2.6), .3)), 10);
        add(r, box(h, float3(.03, 1.3, 2.7), .02), 17); add(r, caps(h, float3(.08, .55, -2.4), float3(.08, .55, 2.4), .27), 10);
    }
    return r;
}

static float2 faceUV(float3 p, float3 n) { float3 a = abs(n); return a.z > a.x && a.z > a.y ? p.xy : a.x > a.y ? p.zy : p.xz; }

static float relief(float id, float3 p, float3 n, constant U& u) {
    if (id == 1) {
        if (u.look.x == 1) { float2 t = faceUV(p, n); return .010 * sin((t.x + t.y) * 21) + .006 * sin((t.x - t.y) * 34); }
        return .05 * min(cells(p * 5.5), .75f) + .012 * noise(p * 26);
    }
    if (id == 2) { float2 t = p.xy * 24; return .008 * (sin(t.x) * sign(sin(t.y * .5)) + sin(t.y)); }
    if (id == 13) return .02 * cells(p * 9);
    if (id == 26) { float2 q = p.xy * 1.15, c = floor(q), l = fract(q) - .5; float a = fmod(abs(c.x + c.y), 2) > .5 ? .785 : -.785; l = float2(cos(a) * l.x - sin(a) * l.y, sin(a) * l.x + cos(a) * l.y); return .09 * smoothstep(.12f, .03f, length(l - float2(clamp(l.x, -.34f, .34f), 0))); }
    if (id == 7) return .015 * sin(length(p.xy) * 6) + .01 * noise(p * 12);
    return 0;
}

static Mat material(float id, float3 p, float3 n, constant U& u) {
    Mat m; m.a = .5; m.rough = .5; m.metal = 0; m.open = 0; m.e = 0;
    float age = fbm(p * .35);
    if (id == 1) {
        int k = int(u.look.x);
        if (k == 1) { // tweed: diagonal twill with darker threads, lacquered
            float2 t = faceUV(p, n); float d = t.x + t.y, th = floor(d * 3.35);
            float s = smoothstep(-.35, .35, sin(d * 21)), fl = h21(float2(th, floor((t.x - t.y) * 5.5)));
            m.a = mix(float3(.44, .255, .085), float3(.21, .095, .026), s * (.55 + .45 * fl)) * (.72 + .5 * age); m.rough = .42;
        } else {
            float3 c = k == 2 ? float3(.62, .57, .46) : k == 3 ? float3(.27, .018, .016) : k == 4 ? float3(.19, .115, .06) : float3(.014, .0135, .013);
            m.a = c * (.8 + .4 * age); m.rough = k == 0 ? .38 : .45;
        }
    } else if (id == 2) {
        int k = int(u.look.y); float2 t = p.xy; float g = h21(floor(t * float2(11, 7))), fine = h21(floor(t * 24));
        float weave = .72 + .28 * sin(t.x * 24) * sin(t.y * 24);
        if (k == 0) { m.a = float3(.02, .019, .018) * (.6 + .8 * g); m.open = .38; }
        else if (k == 1) { m.a = mix(float3(.22, .25, .265), float3(.42, .45, .455), smoothstep(-.5, .7, sin(t.x * 13))) * (.72 + .36 * h21(floor(t * float2(4.2, 13)))); if (fine > .90) m.a *= .35; m.open = .1; }
        else if (k == 2) { float s = smoothstep(.55, .9, sin(t.x * 5.2)); m.a = mix(float3(.115, .026, .016), float3(.42, .25, .09), s * (.35 + .5 * step(.35, fract(t.y * 3.2 + .5 * floor(t.x * .83))))) * (.6 + .7 * g); m.open = .13; }
        else if (k == 3) { float2 q = float2(t.x + t.y * .62, t.x - t.y * .62) * .95; float2 e = abs(fract(q) - .5); float l = smoothstep(.40, .46, max(e.x, e.y)); float dt = smoothstep(.17, .11, length(fract(q) - .5));
            m.a = mix(float3(.17, .06, .024), float3(.55, .36, .15), max(l * .8, dt * .7)) * (.65 + .5 * g); m.open = .1; }
        else if (k == 4) { float2 c = floor(t * 4.2); float ck = fmod(abs(c.x + c.y), 2); m.a = mix(float3(.33, .28, .19), float3(.045, .038, .032), ck * .8 + .15 * h21(c)) * (.7 + .5 * g); m.open = .1; }
        else if (k == 5) { m.a = mix(float3(.028), float3(.42, .41, .39), smoothstep(.1, .5, sin(t.x * 15 + 3.14 * floor(t.y * 5.5)) * (.55 + .45 * h21(floor(t * float2(4.8, 5.5)))))) * (.75 + .4 * g); m.open = .16; }
        else { m.a = float3(.36, .27, .145) * (.6 + .55 * g) * (.85 + .2 * sin(t.x * 10)); m.open = .1; }
        m.a *= weave; m.rough = .8;
    } else if (id == 3) {
        int k = max(int(u.look.z), 1);
        m.a = k == 1 ? float3(.72, .69, .62) : k == 2 ? float3(.80, .56, .24) : float3(.72, .73, .74); m.metal = k == 1 ? 0 : 1; m.rough = k == 1 ? .4 : .28;
    } else if (id == 4) { bool dark = u.look.w > 1; m.a = dark ? float3(.02) : float3(.74, .73, .71); m.metal = dark ? 0 : 1; m.rough = dark ? .3 : .16 + .16 * fbm(p * 3); }
    else if (id == 5 || id == 25) { // printed panels
        bool hd = id == 25; int style = hd ? int(u.mic.y) : 0; float ow = hd ? HEAD.x - 1 : u.cab.x * .5 - u.more.w, half_h = hd ? 1.35 : u.cab.w * .5;
        float cy = hd ? FOOT + u.cab.y + .4 + .9 + 1.35 + .15 : u.cab.y + FOOT - u.more.z - half_h, cx, st;
        int k = slot(p.x, ow, hd ? (style == 1 ? 6 : 8) : floor(u.extra.y / 10), hd ? 0 : fmod(u.extra.y, 10.f), style, cx, st);
        float2 q = float2(p.x - cx, p.y - cy + .1); float an = atan2(q.y, q.x), rad = length(q);
        float tick = (k == 2 && rad > .62 && rad < .76 && abs(fract(an * 1.6) - .5) < .09 && !(an < -1.1 && an > -2.0)) ? 1 : 0;
        float text = k >= 1 && abs(q.x) < .42 && abs(q.y - half_h * .74) < .07 && h21(floor(q * float2(11, 1))) > .3 ? 1 : 0; // stands in for the lettering
        float ink = max(tick, text); bool silver = u.extra.z > 0;
        float3 base = style == 1 ? float3(.78, .56, .25) : style == 2 ? float3(.014) : silver ? float3(.62, .63, .64) : float3(.012), print = style == 1 ? float3(.02) : silver && !hd ? float3(.03, .16, .34) : float3(.7);
        bool metal = style == 1 || (silver && !hd); m.a = mix(base, print, ink); m.metal = metal ? 1 - ink : 0; m.rough = metal ? .3 : .27;
    } else if (id == 6) { m.a = float3(.012); m.rough = .2; }
    else if (id == 7) { m.a = float3(.055, .05, .046) * (.8 + .4 * noise(p * 20)); m.rough = .85; }
    else if (id == 8) { m.a = float3(.03, .029, .028); m.rough = .6; }
    else if (id == 9) { bool alu = u.spk.w > 0; m.a = alu ? float3(.75) : float3(.09, .083, .075); m.metal = alu ? 1 : 0; m.rough = alu ? .3 : .7; }
    else if (id == 10) { m.a = float3(.018); m.rough = .45; }
    else if (id == 11) { // floorboards, seen running away from the camera
        float bw = 3.6; float c = floor(p.x / bw), fx = fract(p.x / bw), zz = p.z + 37 * h21(float2(c, 3)); float seg = floor(zz / 46);
        float tone = h21(float2(c, seg)); float gr = fbm(float3(p.x * 2.6 + tone * 40, zz * .16, tone * 9)), ln = fbm(float3(p.x * 14, zz * .35, tone * 5));
        m.a = mix(float3(.105, .052, .025), float3(.235, .125, .06), gr) * (.62 + .55 * tone) * (.75 + .5 * ln);
        float gap = min(min(fx, 1 - fx) * bw, min(fract(zz / 46), 1 - fract(zz / 46)) * 46); m.a *= smoothstep(.0, .07, gap) * .92 + .08; m.rough = .26 + .22 * ln;
    } else if (id == 12) { m.a = float3(.030, .024, .021) * (.85 + .3 * fbm(p * .2)); m.rough = .9; }
    else if (id == 13) { m.a = u.look.x == 1 ? float3(.16, .075, .03) : float3(.02); m.rough = .45; }
    else if (id == 14) { m.a = float3(.012); m.rough = .9; }
    else if (id == 15) { m.a = float3(.5, .02, .01); m.rough = .1; m.e = float3(3.4, .22, .05); }
    else if (id == 16) { m.a = float3(.8); m.metal = 1; m.rough = .15; }
    else if (id == 17) { m.a = float3(.01); m.rough = .6; }
    else if (id == 26) { m.a = float3(.70, .70, .69); m.metal = 1; m.rough = .26; }
    else if (id == 27 || id == 29) { m.a = float3(.83, .60, .27); m.metal = 1; m.rough = .24; }
    else if (id == 28) { m.a = float3(.02); m.rough = .25; }
    return m;
}
#else
// MARK: microphones. Local space: tip at the origin, body towards -y, pickup side -z.
static float3 toLocal(float3 w, constant U& u) { float3 q = w - u.org.xyz; return float3(dot(q, u.ax.xyz), dot(q, u.ay.xyz), dot(q, u.az.xyz)); }
static float3 boundLo(constant U& u) { return float3(-12, -45, .02); }
static float3 boundHi(constant U& u) { return float3(12, 4, 14); }

static float2 map(float3 w, constant U& u) {
    float3 p = toLocal(w, u); float2 r = float2(1e5, 0); int k = int(u.mic.x); float T = -6, clip = -3.6, cr = .5;
    if (k == 1) { // slotted head, tapered grey body
        float cage = tap(p, 0, -1.08, .5, .58, .07);
        float an = atan2(p.z, p.x), n = 15, sg = 6.28318 / n, aa = (fract(an / sg) - .5) * sg, rad = length(p.xz);
        float slot = max(abs(aa * rad) - .065, max(-.95 - p.y, p.y + .2)), hole = max(abs(rad - .24) - .045, abs(aa * rad) - .035);
        add(r, max(max(cage, -slot), -max(hole, -p.y - .1)) * .85, 21);
        add(r, tap(p, -.09, -1.05, .42, .5, .04), 33);
        add(r, tap(p, -1.05, -1.38, .625, .625, .04), 21); add(r, tap(p, -1.38, -1.47, .56, .56, .01), 26);
        add(r, tap(p, -1.46, -5.55, .60, .41, .04), 24); add(r, tap(p, -5.55, -6.1, .40, .40, .02), 20); T = -6.1; cr = .52;
    } else if (k == 0) { // large dynamic: wide steel basket, spine, long black body
        float3 q = p; q.y += 1.35; float hd = box(q, float3(.86, 1.35, .74), .42);
        add(r, max(abs(hd) - .02, -2.5 - p.y), 31); add(r, max(hd - .05, max(abs(p.x) - .16, -2.5 - p.y)), 39);
        add(r, box(q + float3(0, .1, 0), float3(.55, 1.1, .45), .3), 34);
        float3 e = p; e.z *= 1.12; add(r, tap(e, -2.38, -2.68, .93, .93, .1) * .88, 39); add(r, tap(e, -2.55, -7.0, .86, .52, .12) * .88, 39);
        add(r, tap(p, -7.0, -7.5, .55, .55, .03), 35); add(r, tap(p, -7.5, -7.95, .45, .43, .03), 20); T = -7.95; clip = -5.0; cr = .7;
    } else if (k == 2) { // large condenser: flat, bevelled, mesh top over a dark body
        float yy = saturate(-p.y / 6.2f), hw = mix(.93f, 1.0f, smoothstep(0.f, .35f, yy)) - .22 * smoothstep(.38f, 1.f, yy);
        float3 q = float3(p.x / hw, p.y + 3.1, p.z); float whole = box(q, float3(1, 3.1, .68), .3) * .85;
        whole = max(whole, abs(p.x) * .72 + p.y * .69 - .42);
        float head = max(whole, -2.35 - p.y); add(r, abs(head) - .018, 30);
        add(r, max(whole - .03, abs(p.x) > .0 ? max(abs(p.x) - .055, -2.35 - p.y) : 1.f), 24);
        add(r, max(whole - .035, abs(p.y + 2.42) - .1), 20); add(r, max(whole - .005, p.y + 2.5), 24);
        float3 c = p + float3(0, 1.35, 0); add(r, cylz(c, .52, .13) - .02, 36); add(r, max(cylz(c, .6, .1), .5 - length(c.xy)), 21);
        for (int i = 0; i < 2; i++) { float3 s = p + float3(0, 3.35 + i * .75, 0); s.z = abs(s.z) - .68; add(r, box(s, float3(.36, .11, .03), .03), 21); add(r, box(s - float3(i ? .14 : -.14, 0, .03), float3(.1, .08, .03), .02), 20); }
        add(r, tap(p, -6.15, -6.55, .5, .46, .04), 20); T = -6.55;
    } else if (k == 3) { // small ribbon: ball head on a slim body
        float3 q = p + float3(0, .76, 0); float s = length(q * float3(1, .97, 1)) - .76;
        add(r, abs(s) - .015, 32); add(r, max(s - .035, abs(p.y + .8) - .05), 20); add(r, length(q) - .5, 34);
        add(r, tap(p, -1.38, -1.75, .52, .47, .04), 20); add(r, tap(p, -1.75, -5.5, .47, .42, .04), 20); add(r, tap(p, -2.05, -2.13, .485, .485, .01), 21);
        add(r, tap(p, -5.5, -6.05, .41, .41, .02), 20); T = -6.05; cr = .47;
    } else if (k == 4) { // side-address ribbon: satin cylinder with slits front and back
        float b = tap(p, 0, -6.0, .5, .5, .13); float cut = 1e5;
        float3 q = p; q.x = abs(abs(p.x) - .16) - .08; q.y = abs(p.y + 1.75) - .52; cut = max(abs(q.x) - .035, abs(q.y) - .42); cut = max(cut, .3 - abs(p.z));
        b = max(b, -cut); b = max(b, -(max(abs(p.y + 3.1) - .025, .47 - length(p.xz))));
        add(r, b * .9, 20); add(r, tap(p, -.2, -3.0, .4, .4, .02), 34); add(r, tap(p, -6.0, -6.3, .39, .39, .02), 26); T = -6.3;
    } else if (k == 5) { // classic tube condenser: wedge basket over a tapered nickel body
        float3 q = p; float hd = tap(p, 0, -3.0, 1.06, 1.09, .1); hd = max(hd, (abs(p.z) - .42 + p.y * .42) * .92);
        add(r, abs(hd) - .018, 30); add(r, max(hd - .03, abs(p.y + 1.5) > 0 ? max(abs(p.x) - .045, -abs(p.z)) : 1.f), 20);
        q.y += 1.75; add(r, cylz(q, .6, .13) - .03, 36); add(r, max(cylz(q, .69, .11), .58 - length(q.xy)), 21); add(r, tap(p, -2.3, -3.0, .4, .5, .03), 21);
        add(r, tap(p, -2.95, -3.2, 1.13, 1.13, .04), 26); add(r, tap(p, -3.2, -7.5, 1.10, .92, .06), 20);
        add(r, tap(p, -7.5, -7.62, .8, .8, .01), 21); add(r, tap(p, -7.6, -8.1, .62, .6, .04), 26); T = -8.1;
    } else if (k == 7) { // big ribbon: tall perforated basket on a black motor housing
        float3 q = p + float3(0, 2.3, 0); float hd = box(q, float3(1.2, 2.3, .95), .85);
        add(r, abs(hd) - .018, 30); add(r, max(hd - .03, abs(p.x) - .07), 20); add(r, max(hd - .035, abs(p.y + 3.35) - .07), 26); add(r, max(hd + .012, p.y + 3.4), 21);
        add(r, box(q - float3(0, .1, 0), float3(.1, 1.5, .35), .05), 26); add(r, box(q - float3(0, .1, 0), float3(.5, 1.7, .22), .1), 34);
        add(r, tap(p, -4.4, -6.4, .55, .5, .06), 21); add(r, tap(p, -6.3, -7.0, .42, .42, .03), 20); T = -7;
    } else { // direct box
        float3 q = p + float3(0, 3, 0); add(r, box(q, float3(2.1, 1.5, 1.3), .18), 37);
        add(r, max(box(q, float3(2.2, 1.6, 1.0), .1), 2.02 - abs(q.x)), 21);
        float3 j = q - float3(-1.0, -.2, 1.32); add(r, max(cylz(j, .42, .1), .2 - length(j.xy)), 26); j.x -= 1.05; add(r, max(cylz(j, .42, .1), .2 - length(j.xy)), 26);
        j.x -= .95; add(r, cylz(j, .2, .08), 26); add(r, caps(j, float3(0, 0, 0), float3(0, .28, .42), .085), 26);
        for (int i = 0; i < 4; i++) add(r, length(q - float3(i & 1 ? 1.8 : -1.8, i & 2 ? 1.2 : -1.2, 1.3)) - .11, 26);
        return r;
    }
    if (u.mic.y > 0) return r; // portraits show the bare mic
    float3 dn = float3(-u.ax.y, -u.ay.y, -u.az.y);
    add(r, tap(p, T + .1, T - 1.25, .39, .37, .03), 21); add(r, tap(p, T - .1, T - .2, .405, .405, .01), 26); add(r, tap(p, T - 1.25, T - 1.9, .29, .17, .03), 25);
    bool side = k == 2 || k == 4 || k == 5; float3 a = float3(0, T - 1.8, 0);
    add(r, bezier(p, a, a + float3(0, -3.2, 0), a + float3(side ? .9 : 0, -4.5, 0) + dn * 34) - .125, 25);
    if (side) { // swivel and stand beside the plug
        float3 s = p - float3(-.62, T - .1, 0); add(r, box(p - float3(-.3, T + .05, 0), float3(.62, .16, .42), .08), 38);
        add(r, caps(s, float3(0), dn * 40, .2), 38); add(r, caps(s, dn * .3, dn * 1.1, .33), 38);
    } else {
        add(r, max(tap(p, clip + .55, clip - .55, cr + .13, cr + .1, .05), -(length(p.xz) - .3)), 25);
        float3 c = float3(0, clip, 0) + normalize(float3(0, 0, 1) * dot(float3(0, 0, 1), dn) + float3(1, 0, 0) * dot(float3(1, 0, 0), dn) + 1e-4) * (cr + .25);
        add(r, caps(p, float3(0, clip, 0), c + dn * .5, .22), 38); add(r, caps(p, c + dn * .4, c + dn * 40, .2), 38); add(r, caps(p, c + dn * .5, c + dn * 1.4, .33), 38);
    }
    return r;
}

static float relief(float id, float3 w, float3 n, constant U& u) {
    float3 p = toLocal(w, u);
    if (id == 35) return .02 * sin(atan2(p.z, p.x) * 44);
    if (id == 25) return .004 * noise(p * 30);
    if (id == 24 || id == 21 || id == 37) return (id == 37 ? .010 : .0022) * (id == 37 ? cells(p * 7) : noise(p * 55));
    if (id == 33) return .012 * (sin(p.y * 75) * sin(atan2(p.z, p.x) * 38));
    return 0;
}

static Mat material(float id, float3 w, float3 n, constant U& u) {
    float3 p = toLocal(w, u); Mat m; m.a = .5; m.rough = .4; m.metal = 0; m.open = 0; m.e = 0; float sm = fbm(p * 2.2);
    if (id == 20) { m.a = float3(.70, .665, .60); m.metal = 1; m.rough = .27 + .08 * sm; }
    else if (id == 26) { m.a = float3(.82, .81, .79); m.metal = 1; m.rough = .1; }
    else if (id == 21) { m.a = float3(.017, .0165, .016); m.rough = .33 + .1 * sm; }
    else if (id == 24) { m.a = float3(.105, .108, .112); m.metal = .55; m.rough = .40; }
    else if (id == 25) { m.a = float3(.014); m.rough = .55; }
    else if (id == 39) { m.a = float3(.50, .475, .41) * (.9 + .2 * sm); m.rough = .35; }
    else if (id == 38) { m.a = float3(.022); m.rough = .3; }
    else if (id >= 30 && id <= 32) { // woven wire, with real gaps
        float f = id == 31 ? 15 : 19; float3 ln = float3(dot(n, u.ax.xyz), dot(n, u.ay.xyz), dot(n, u.az.xyz)); float3 an = abs(ln);
        float2 t = u.mic.x == 3 ? float2(atan2(p.z, p.x) * .7, asin(clamp((p.y + .76f) / .78f, -1.f, 1.f)) * .76) : u.mic.x == 5 && an.z < .8 && an.y < .6 ? float2(atan2(p.z, p.x) * 1.07, p.y) : an.z > max(an.x, an.y) ? p.xy : an.x > an.y ? p.zy : p.xz;
        t = float2(t.x + t.y, t.x - t.y) * .7071 * f; float2 e = abs(fract(t) - .5); float wire = max(e.x, e.y);
        m.a = id == 30 ? float3(.72, .70, .66) : id == 31 ? float3(.34, .34, .345) : float3(.52, .50, .47); m.a *= .55 + .9 * (wire - .3) / .2 * .5;
        m.metal = 1; m.rough = .3; m.open = wire > .30 ? 0 : 1;
    } else if (id == 33) { m.a = float3(.62, .61, .59); m.metal = 1; m.rough = .35; }
    else if (id == 34) { m.a = float3(.012); m.rough = .9; }
    else if (id == 35) { m.a = float3(.03); m.rough = .35; }
    else if (id == 36) { m.a = float3(.95, .68, .30); m.metal = 1; m.rough = .25; }
    else if (id == 37) { m.a = float3(.045, .06, .085); m.metal = .3; m.rough = .35; }
    return m;
}
#endif

// MARK: light transport
struct Light { float3 c, x, y, n, e; };
static Light light(int i) {
    Light l;
#if CAB
    if (i == 0) { l.c = float3(-46, 62, 58); l.x = float3(17, 0, 13); l.y = float3(4, 14, -6); l.e = float3(1, .87, .72) * 21; }
    else if (i == 1) { l.c = float3(66, 40, 44); l.x = float3(9, 0, -13); l.y = float3(0, 16, 0); l.e = float3(.66, .80, 1) * 6; }
    else { l.c = float3(30, 66, -30); l.x = float3(16, 0, 0); l.y = float3(0, 5, 7); l.e = float3(1, .68, .40) * 30; }
#else
    if (i == 0) { l.c = float3(-15, 20, 24); l.x = float3(6, 0, 4); l.y = float3(1.5, 5, -3); l.e = float3(1, .89, .74) * 13; }
    else if (i == 1) { l.c = float3(24, 6, 20); l.x = float3(4, 0, -4.6); l.y = float3(0, 9, 0); l.e = float3(.68, .82, 1) * 4.6; }
    else { l.c = float3(15, 17, 2); l.x = float3(3, 0, 3); l.y = float3(0, 5, 1); l.e = float3(1, .72, .45) * 10; }
#endif
    l.n = normalize(cross(l.x, l.y)); if (dot(l.n, -l.c) < 0) l.n = -l.n; return l;
}
static float3 sky(float3 d) { return mix(float3(.020, .017, .015), float3(.075, .066, .06), saturate(d.y * .5 + .5)); }

static bool slab(float3 o, float3 d, constant U& u, thread float& t0, thread float& t1) {
    float3 i = 1 / d, a = (boundLo(u) - o) * i, b = (boundHi(u) - o) * i, lo = min(a, b), hi = max(a, b);
    t0 = max(max3(lo.x, lo.y, lo.z), 0.f); t1 = min3(hi.x, hi.y, hi.z); return t0 < t1;
}
static Hit trace(float3 o, float3 d, constant U& u, bool primary) {
    Hit h; h.t = 1e6; h.id = 0; float t, e;
    if (slab(o, d, u, t, e)) for (int i = 0; i < 170 && t < e; i++) {
        float2 s = map(o + d * t, u);
        if (s.x < .0012 + t * .000012) { h.t = t; h.id = s.y; break; }
        t += max(s.x * .92, .0015f);
    }
#if CAB
    if (d.y < 0) { float f = -o.y / d.y; if (f > 1e-3 && f < h.t) { h.t = f; h.id = 11; } }
    if (d.z < 0) { float f = (-44 - o.z) / d.z; if (f > 1e-3 && f < h.t) { h.t = f; h.id = 12; } }
#else
    if (d.z < 0) { float f = -o.z / d.z; if (f > 1e-3 && f < h.t) { h.t = f; h.id = 50; } }
#endif
    h.p = o + d * h.t; return h;
}
static float seen(float3 o, float3 d, float far, constant U& u) {
    float t, e, k = 1; if (!slab(o, d, u, t, e)) return 1; e = min(e, far);
    for (int i = 0; i < 130 && t < e; i++) {
        float2 s = map(o + d * t, u);
        if (s.x < .0012) {
            float open = 0;
#if CAB
            if (s.y == 2) open = u.look.y == 0 ? .5 : .3;
#else
            if (s.y >= 30 && s.y <= 32) open = .4;
#endif
            if (open == 0) return 0; k *= open; t += .12; continue;
        }
        t += max(s.x, .002f);
    }
    return k;
}
static float3 normalAt(float3 p, constant U& u) {
    float2 k = float2(1, -1) * .0016;
    return normalize(k.xyy * map(p + k.xyy, u).x + k.yyx * map(p + k.yyx, u).x + k.yxy * map(p + k.yxy, u).x + k.xxx * map(p + k.xxx, u).x);
}
static void basis(float3 n, thread float3& a, thread float3& b) { a = normalize(abs(n.y) < .9 ? cross(n, float3(0, 1, 0)) : cross(n, float3(1, 0, 0))); b = cross(n, a); }

/// Direct light at a point, returned with and without occluders (for shadows on the grille).
static float3 direct(float3 p, float3 n, thread uint& s, constant U& u, thread float3& open) {
    Light l = light(min(int(rnd(s) * 3), 2)); float3 q = l.c + l.x * (rnd(s) * 2 - 1) + l.y * (rnd(s) * 2 - 1), d = q - p; float r2 = dot(d, d), r = sqrt(r2); d /= r;
    float c = dot(n, d), cl = -dot(l.n, d); open = 0; if (c <= 0 || cl <= 0) return 0;
    open = l.e * (c * cl / r2 * 4 * length(cross(l.x, l.y)) * 3 / M_PI_F); return open * seen(p + n * .006, d, r, u);
}

/// Direct light on a surface, including its highlight unless that is sharp enough to be traced.
static float3 shade(float3 p, float3 n, float3 v, Mat m, float3 F0, float3 diff, thread uint& s, constant U& u) {
    Light l = light(min(int(rnd(s) * 3), 2)); float3 q = l.c + l.x * (rnd(s) * 2 - 1) + l.y * (rnd(s) * 2 - 1), d = q - p; float r2 = dot(d, d), r = sqrt(r2); d /= r;
    float c = dot(n, d), cl = -dot(l.n, d); if (c <= 0 || cl <= 0) return 0;
    float3 f = diff / M_PI_F;
    if (m.rough >= .24) {
        float3 h = normalize(v + d); float nh = saturate(dot(n, h)), nv = max(dot(n, v), .03f), a2 = m.rough * m.rough; a2 *= a2;
        float k = nh * nh * (a2 - 1) + 1, D = a2 / (M_PI_F * k * k), vis = .5 / (c * sqrt(a2 + (1 - a2) * nv * nv) + nv * sqrt(a2 + (1 - a2) * c * c) + 1e-6);
        f += (F0 + (1 - F0) * pow(1 - saturate(dot(v, h)), 5.f)) * D * vis;
    }
    return l.e * f * (c * cl / r2 * 4 * length(cross(l.x, l.y)) * 3) * seen(p + n * .006, d, r, u);
}

kernel void render(texture2d<float, access::read_write> acc [[texture(0)]], texture2d<float, access::read_write> shd [[texture(1)]], constant U& u [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
    if (id.x >= u.dim.x || id.y >= u.dim.y) return;
    float4 sum = acc.read(id), sh = shd.read(id);
    for (uint k = 0; k < u.dim.w; k++) {
        uint s = (id.x * 1973u + id.y * 9277u) ^ ((u.dim.z + k) * 26699u + 1u); pcg(s); pcg(s);
        float2 j = float2(rnd(s) + rnd(s), rnd(s) + rnd(s)) * .5 - .5; j = j * 1.5 + .5;
        float2 v = (float2(id) + j) / float2(u.dim.xy) * 2 - 1; v.x *= float(u.dim.x) / u.dim.y; v.y = -v.y; v *= u.camF.w;
        float3 o = u.camO.xyz, d = u.camF.xyz;
        if (u.camO.w > 0) o += u.camR.xyz * v.x + u.camU.xyz * v.y; else d = normalize(d + u.camR.xyz * v.x + u.camU.xyz * v.y);
        float3 L = 0, T = 1; bool prim = true, spec = false; float alpha = 1;
        for (int b = 0, real = 0; b < 14 && real < 5; b++) {
            Hit h = trace(o, d, u, prim);
            if (spec) { bool lit = false; for (int i = 0; i < 3; i++) { Light l = light(i); float dn = dot(d, l.n); if (dn >= 0) continue; float t = dot(l.c - o, l.n) / dn; if (t < 0 || t > h.t) continue; float3 q = o + d * t - l.c;
                if (abs(dot(q, l.x)) < dot(l.x, l.x) && abs(dot(q, l.y)) < dot(l.y, l.y)) { L += T * min(l.e, 9.f); lit = true; break; } } if (lit) break; }
            if (h.t > 9e5) { if (prim) alpha = 0; L += T * sky(d); break; }
#if !CAB
            if (h.id == 50) { // invisible grille: catches shadows, and bounces a little light
                float3 op, li = direct(h.p, float3(0, 0, 1), s, u, op);
                if (prim) { alpha = 0; if (u.mic.y == 0) { sh.x += dot(li, float3(1)); sh.y += dot(op, float3(1)) + .02; sh.x += .02; } break; }
                L += T * li * .05; break;
            }
#endif
            float3 n = normalAt(h.p, u);
#if CAB
            if (h.id == 11) n = float3(0, 1, 0); else if (h.id == 12) n = float3(0, 0, 1);
#endif
            Mat m = material(h.id, h.p, n, u);
            if (m.open > 0 && rnd(s) < m.open) { o = h.p + d * .1; continue; }
            prim = false; real++;
            if (dot(n, d) > 0) n = -n;
            float3 g0 = n; { float e = .012, c = relief(h.id, h.p, n, u); float3 g = float3(relief(h.id, h.p + float3(e,0,0), n, u), relief(h.id, h.p + float3(0,e,0), n, u), relief(h.id, h.p + float3(0,0,e), n, u)) - c; g /= e; n = normalize(n - (g - dot(g, n) * n)); if (dot(n, d) > -.02) n = g0; }
            L += T * m.e; o = h.p + g0 * .006;
            float nv = saturate(-dot(n, d)); float3 F0 = mix(float3(.045), m.a, m.metal), F = F0 + (max(float3(1 - m.rough), F0) - F0) * pow(1 - nv, 5.f);
            float ps = m.metal > .9 ? 1 : clamp(max3(F.x, F.y, F.z) * 2, .12f, .85f);
            float3 a, c; basis(n, a, c);
            L += T * min(shade(o, n, -d, m, F0, m.a * (1 - m.metal) * (1 - F), s, u), 10.f);
            if (rnd(s) < ps) {
                float al = max(m.rough * m.rough, .002f), x = rnd(s), ct = sqrt((1 - x) / (1 + (al * al - 1) * x)), st = sqrt(1 - ct * ct), ph = 6.28318 * rnd(s);
                float3 hv = a * (st * cos(ph)) + c * (st * sin(ph)) + n * ct; float vh = -dot(d, hv); if (vh <= 0) break; d = reflect(d, hv); float nl = dot(n, d); if (nl <= 0 || dot(g0, d) <= 0) break;
                float a2 = al * al;
                float gg = 2 * nl * nv / (nv * sqrt(a2 + (1 - a2) * nl * nl) + nl * sqrt(a2 + (1 - a2) * nv * nv) + 1e-6);
                float3 Fr = F0 + (1 - F0) * pow(1 - vh, 5.f); T *= Fr * min(gg * vh / (max(nv, .02f) * max(ct, .02f)), 3.f) / ps; spec = m.rough < .24;
            } else {
                T *= m.a * (1 - m.metal) * (1 - F) / (1 - ps);
                float x = rnd(s), ph = 6.28318 * rnd(s), q = sqrt(x); d = normalize(a * (q * cos(ph)) + c * (q * sin(ph)) + n * sqrt(1 - x)); if (dot(d, g0) <= 0) break; spec = false;
            }
            if (real > 2) { float q = clamp(max3(T.x, T.y, T.z), .05f, .95f); if (rnd(s) > q) break; T /= q; }
        }
        if (any(isnan(L)) || any(isinf(L))) L = 0;
        sum += float4(min(L, 14.f) * alpha, alpha);
    }
    acc.write(sum, id); shd.write(sh, id);
}
