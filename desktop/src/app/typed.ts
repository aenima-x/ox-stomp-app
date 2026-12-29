// Values typed by the user: what each control reads along its travel, and the position that reads what was typed.
// Measured on the pedal, 77 positions of each control. The same as in the Mac app (Typed.swift): change both.
import { bandNames, freqAt, gainAt, qAt } from './eq.ts'
import { indexOf, type Control } from './controls.ts'

/** `at` always grows. A number without a unit is in the first one. `words` are positions that read as text. */
interface Scale { at: (x: number) => number, units: Record<string, number>, words?: Record<string, number>, kind?: 'freq' | 'time' | 'pan' | 'below', most?: number }

const line = (a: number, b: number) => (x: number) => a + (b - a) * x
const power = (a: number, b: number) => (x: number) => a * (b / a) ** x
/** A taper through three readings: at the start, at the middle and at the end. */
const taper = (a: number, middle: number, b: number) => { const m = middle - a, n = b - a, c = (n - m) / (n - 2 * m); return (x: number) => a + n * (c - 1) * x / (c - x) }
const mirrored = (f: (u: number) => number) => (x: number) => x === 0.5 ? 0 : Math.sign(x - 0.5) * f(Math.abs(2 * x - 1))
const segments = (...points: [number, number][]) => (x: number) => {
  const i = Math.max(1, points.findIndex(p => x <= p[0])), [x0, y0] = points[i - 1]!, [x1, y1] = points[i]!
  return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
}
const wet = taper(0, 15, 100)

const dB = { db: 1 }, percent = { '%': 1 }, hertz = { hz: 1 }, silent = { '-inf': 0, off: 0 }
const freq = (at: Scale['at'], words?: Scale['words']): Scale => ({ at, units: { hz: 1, k: 1000, khz: 1000 }, words, kind: 'freq' })
const pan: Scale = { at: line(-100, 100), units: {}, words: { c: 0.5, center: 0.5, centre: 0.5, '<0>': 0.5 }, kind: 'pan' }
const time = { ms: 1, s: 1000, sec: 1000 }
const level: Scale = { at: x => x < 0.25 ? -60 + 97.16 * x : -48 + 48 * x, units: dB, words: silent, kind: 'below' }, dial: Scale = { at: line(1, 7), units: {} }
const delay: Scale = { at: x => Math.max(0.14, 3000 * x), units: time, kind: 'time', most: 3 }, tone: Scale = { at: line(-12, 12), units: dB }, swing: Scale = { at: line(-100, 100), units: percent }

const scales: Record<string, Scale> = {
  gain: { at: segments([0, -144], [0.05, -86.1], [0.1518, -56], [0.3067, -32], [0.4713, -18], [0.5636, -12], [1, 12]), units: dB, words: silent },
  pan, room_balance: pan, balance: pan, pan_a: pan, pan_b: pan,
  thermal: { at: line(0, 1), units: {} }, cone_cry_master_sensitivity: { at: line(-40, 16.56), units: dB, words: silent },
  lc_freq: freq(power(20, 5000)), hc_freq: freq(power(20, 20000)),
  input: level, output: level, attack: dial, release: dial,
  delay_a: delay, delay_b: delay, level: { at: taper(-25, 0, 15), units: dB }, 'effect_2/mix': { at: mirrored(wet), units: percent },
  // The short modes have their own times, and their feedback is a percentage. The other controls read the same in every mode.
  ...Object.fromEntries(['delay_a', 'delay_b'].flatMap(id => [[id + '@CHORUS', { ...delay, at: (x: number) => Math.max(0.14, 125 * x) }], [id + '@FLANGER', { ...delay, at: power(0.1423, 45) }]])),
  'recirc@CHORUS': swing, 'recirc@FLANGER': swing,
  recirc: { at: mirrored(u => 99000 * u ** 4 + 1), units: time, words: { inf: 1, '-inf': 0 }, kind: 'time', most: 99 },
  hi_pass: freq(power(18.87, 22000), { off: 0 }), lo_pass: freq(power(20, 23332), { off: 1 }),
  rate: { at: segments([0, 0], [0.25, 0.2]), units: hertz, words: { off: 0 } }, depth: { at: line(0, 100), units: percent },
  pre_delay: { at: taper(0, 50, 250), units: time }, 'effect_3/mix': { at: wet, units: percent }, bass: tone, treble: tone, width: { at: line(0, 100), units: percent },
  mod_rate: { at: taper(0.01, 0.1, 1), units: hertz }, mod_depth: { at: line(0, 10), units: { c: 1, cents: 1 } },
}
const slow = scales.rate!.at
scales.rate!.at = x => x <= 0.25 ? slow(x) : x <= 0.75 ? 0.2 * 15 ** (2 * x - 0.5) : 3 * 10 ** (4 * x - 3)
for (const b of bandNames) {
  scales[b + '_freq'] = freq(x => freqAt(b, x)); scales[b + '_gain'] = { at: gainAt, units: dB }
  scales[b + '_q'] = b === 'lf' || b === 'hf' ? { at: line(0, 100), units: percent } : { at: qAt, units: {} }
}
const scaleOf = (key: string) => { const [, unit, id] = key.split('/'); return scales[`${unit}/${id}`] ?? scales[id!] }

/** The key to pass below: the delay's times and feedback carry its mode in the short ones, such as "MASTER/effect_2/delay_a@CHORUS". */
export function scaleKey(key: string, control: (key: string) => Control | undefined): string {
  const c = /\/effect_2\/(delay_a|delay_b|recirc)$/.test(key) ? control(key.replace(/[^/]+$/, 'mode')) : undefined, mode = c?.options[indexOf(c)]
  return mode === 'CHORUS' || mode === 'FLANGER' ? `${key}@${mode}` : key
}

/** What the pedal reads at a position, in the first unit. For the checks. */
export const readingAt = (key: string, x: number) => scaleOf(key)?.at(x)

/** The position for what the user typed, at the nearest end if it's out of range; undefined if it isn't a value for this control. */
export function typed(key: string, c: Control, text: string): number | undefined {
  const t = text.toLowerCase().replace(/\s+/g, '').replace(',', '.').replace(/[−–]/g, '-').replace('∞', 'inf').replace(/^\+/, ''), scale = scaleOf(key)
  if (c.options.length > 1) { // steps, such as the reverb's decay in seconds: the nearest, and the middle one if several read the same
    const m = t.match(/^(\d+\.?\d*|\.\d+)(s|sec|ms|)$/)
    if (!m) return undefined
    const v = Number(m[1]) * (m[2] === 'ms' ? 0.001 : 1), off = c.options.map(o => Math.abs(parseFloat(o) - v)), least = Math.min(...off)
    const best = off.flatMap((o, i) => o < least + 1e-6 ? [i] : [])
    return Number.isFinite(least) ? best[best.length >> 1]! / (c.options.length - 1) : undefined
  }
  if (!scale) return undefined
  const word = scale.words && Object.hasOwn(scale.words, t) ? scale.words[t] : undefined
  if (word !== undefined) return word
  if (c.text.includes('/')) return undefined // synced to the tempo, it goes by notes, such as 1/8
  let v: number
  if (scale.kind === 'pan') {
    const m = t.match(/^([lr]?)(-?(?:\d+\.?\d*|\.\d+))([lr]?)$/)
    if (!m || (m[1] && m[3])) return undefined
    const side = m[1] || m[3]
    v = side ? Math.abs(Number(m[2])) * (side === 'l' ? -1 : 1) : Number(m[2])
  } else {
    const m = t.match(/^(-?(?:\d+\.?\d*|\.\d+))([a-z%]*)$/)
    if (!m || (m[2] && !Object.hasOwn(scale.units, m[2]))) return undefined
    v = Number(m[1]) * (scale.units[m[2]!] ?? 1)
    if (!m[2] && scale.kind === 'freq' && v > 0 && v < 20) v *= 1000 // "3.5" can only be 3.5 k
    if (!m[2] && scale.kind === 'time' && !/ms$/.test(c.text) && Math.abs(v) <= scale.most!) v *= 1000 // in seconds, if that's what it shows
    if (scale.kind === 'below' && v > 0) v = -v // it only goes up to 0: "24" isn't the maximum
  }
  if (Object.is(v, -0)) v = 0
  let low = 0, high = 1
  if (scale.at(0) >= v) return 0
  if (scale.words?.inf !== undefined) { low = 0.002; high = 0.998 } // endless repeats have to be asked for by name
  else if (scale.at(1) <= v) return 1
  for (let i = 0; i < 50; i++) {
    const middle = (low + high) / 2, at = scale.at(middle)
    if (at === v) return middle
    if (at < v) low = middle; else high = middle
  }
  return (low + high) / 2
}
