// The equalizer's arithmetic: what each control's 0…1 means, and the curve that results. The same as in the Mac app.

/** The five bands. Their ranges were deduced from recorded values, and every one of those fits. The colours are the official app's, which has no High Mid. */
export const bands = {
  lf: { title: 'Bass', low: 20, high: 400, color: '#e8562b' }, lmf: { title: 'Low Mid', low: 30, high: 600, color: '#ffa21c' }, mf: { title: 'Mid', low: 100, high: 6000, color: '#5fb93a' },
  hmf: { title: 'High Mid', low: 900, high: 18000, color: '#2fc4b0' }, hf: { title: 'Treble', low: 2000, high: 20000, color: '#5b98d6' },
}
export type Band = keyof typeof bands
export const bandNames = Object.keys(bands) as Band[]

const unit = (v: number) => Math.min(Math.max(v, 0), 1)
export const freqAt = (b: Band, x: number) => bands[b].low * (bands[b].high / bands[b].low) ** x
export const freqPosition = (b: Band, f: number) => unit(Math.log(f / bands[b].low) / Math.log(bands[b].high / bands[b].low))
export const gainAt = (x: number) => 40 * x - 20
export const gainPosition = (g: number) => unit((g + 20) / 40)
export const qAt = (x: number) => 0.25 * 64 ** x

/** `shelf`: -1 low, 0 bell, 1 high. */
export interface Shape { freq: number, gain: number, q: number, shelf: number }

/** What a band adds at a frequency, in dB. */
export function response(b: Shape, f: number): number {
  const a = 10 ** (b.gain / 40), w = f / b.freq
  if (b.shelf === 0) return 20 * Math.log10(Math.hypot(1 - w * w, w * a / b.q) / Math.hypot(1 - w * w, w / (a * b.q)))
  const x = b.shelf < 0 ? 1 / w : w, k = Math.sqrt(a) / 0.707 // both shelves are mirror images
  return 20 * Math.log10(a * Math.hypot(1 - a * x * x, k * x) / Math.hypot(a - x * x, k * x))
}
/** The low cut (or the high one, with the arguments the other way round). */
export const cutResponse = (cut: number, f: number) => -10 * Math.log10(1 + (cut / f) ** 4)

/** The graph covers 20 Hz to 20 kHz, and 21 dB above and below the middle. */
const span = 21
export const graph = {
  x: (f: number, width: number) => Math.log10(f / 20) / 3 * width, freq: (x: number, width: number) => 20 * 10 ** (3 * x / width),
  y: (db: number, height: number) => height / 2 - db / span * (height / 2 - 6), gain: (y: number, height: number) => (height / 2 - y) / (height / 2 - 6) * span,
}
