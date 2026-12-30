// What the app knows about a control and a preset. Plain data and functions, so that the page can use them too.
import type { Properties } from '../kit/message.ts'

export interface Control { path: string, name: string, normalized: number, text: string, options: string[] }

export function readControl(path: string, p: Properties): Control | undefined {
  if (typeof p.normalized_value !== 'number') return undefined
  const text = (v: unknown) => typeof v === 'string' ? v.trim() : ''
  return { path, name: typeof p.name === 'string' ? p.name : '', normalized: p.normalized_value, text: text(p.string_value), options: Array.isArray(p.string_values) ? p.string_values.map(text) : [] }
}

export const isOn = (c: Control | undefined) => (c?.normalized ?? 0) > 0.5
/** The microphones and the two sides of the room: the channels that can be muted or in solo. */
export const soloChannels = ['AUX 1', 'AUX 2', 'AUX 3', 'AUX 4'], muteOf = (channel: string) => channel + '/out/mute', muteKeys = soloChannels.map(muteOf)
/** What the user muted. While there is a solo the pedal's mutes do its work, so theirs are kept apart. */
export const isMuted = (s: { controls: Record<string, Control>, solo: string[], ownMutes: string[] }, channel: string) =>
  s.solo.length ? s.ownMutes.includes(channel) : isOn(s.controls[muteOf(channel)])
export const indexOf = (c: Control | undefined) => !c || c.options.length < 2 ? 0 : Math.round(c.normalized * (c.options.length - 1))

/** The pedal's own text, tidied: some values arrive as raw numbers, such as "0.00800005" or "-5.96e-08". */
export function shown(c: Control): string {
  const t = c.text
  if (!t) return '–'
  if (t.startsWith('-0.0 ')) return t.slice(1)
  if (!/^[-+]?(\d+\.?\d*|\.\d+)(e[-+]?\d+)?$/i.test(t) || !(/e/i.test(t) || (t.split('.')[1]?.length ?? 0) > 2)) return t
  const v = Number(t)
  return (Math.abs(v) < 0.005 ? 0 : v).toFixed(2)
}

/** For pan and balance, which the pedal gives from -1 to 1. Written like its delay and reverb: "30 L". */
export function side(c: Control): string {
  const v = c.normalized * 200 - 100, n = Math.round(Math.abs(v))
  return n === 0 ? 'C' : `${n} ${v < 0 ? 'L' : 'R'}`
}

/** First number in the pedal's own text, with its "k": "4.00 k" -> 4000. */
export function amount(text: string | undefined): number | undefined {
  const m = text?.match(/(-?\d+(?:\.\d+)?)\s*(k?)/i)
  return m ? Number(m[1]) * (m[2] ? 1000 : 1) : undefined
}
/** A time as the pedal writes it: "420 ms" -> 420, "1.16 s" -> 1160. Anything else, such as a note value, gives 0. */
export function milliseconds(text: string): number {
  const unit = text.trim().split(/\s+/).at(-1)
  return unit === 'ms' ? amount(text) ?? 0 : unit === 's' ? (amount(text) ?? 0) * 1000 : 0
}

/** `rawName` is the name as stored, with the cabinet and microphones in it. Factory presets (not `isUser`) are read-only. */
export interface Preset { id: string, title: string, rawName: string, isUser: boolean }
export interface Bank { id: string, presets: Preset[] }
export const knobBank = 'RIG Knob', userBank = 'Your Presets'

export const makePreset = (id: string, rawName: string, isUser = false): Preset => ({ id, title: cleanName(rawName), rawName, isUser })

/** The active preset, if it is one the user can replace, rename or delete. A new one that isn't saved yet has nothing to do with it. */
export const activeUserPreset = (s: { banks: Bank[], currentPreset: string, isNew: boolean }) => s.isNew ? undefined : s.banks.find(b => b.id === userBank)?.presets.find(p => p.id === s.currentPreset)
/** The active preset, the user's or not. */
export const activePreset = (s: { banks: Bank[], currentPreset: string, isNew: boolean }) => s.isNew ? undefined : s.banks.flatMap(b => b.presets).find(p => p.id && p.id === s.currentPreset)
/** Whether assigning could load a preset over unsaved changes. In the A / B modes the pedal may reload whichever rig is on, so any position counts. */
export const assignLosesEdits = (s: { edited: boolean, rigPosition: number, footswitchMode: number }, position: number) => s.edited && (position === s.rigPosition || s.footswitchMode > 1)

const codes = /_cab\d+_mic\d+_mic\d+(_\d+)?$/
/** "000000_4x12 Green Punch 1_cab20_mic5_mic4" -> "4x12 Green Punch 1" */
export const cleanName = (raw: string) => raw.replace(/^\d{6}_/, '').replace(codes, '')
export const codesOf = (raw: string) => raw.match(codes)?.[0] ?? ''
/** The number at the front of a stored name. */
export const numberOf = (raw: string) => raw.match(/^\d{6}(?=_)/)?.[0] ?? '000000'
/** The way the pedal's own presets are named. */
export const storedName = (title: string, cab: number, mics: readonly number[], number = '000000') => `${number}_${title}_cab${cab}_mic${mics[0]}_mic${mics[1]}`

const letters = (s: string) => Array.from(new Intl.Segmenter().segment(s), x => x.segment)
/** What the user typed, without anything that can't be in a file name. */
export function tidyName(typed: string): string {
  const plain = typed.replace(/[/\\:]/g, '-').replace(/[\p{Cc}\p{Cf}]/gu, ' ').trim().replace(/^\.+/, '')
  return letters(plain).slice(0, 40).join('').trim()
}

const sameName = (a: string, b: string) => a.localeCompare(b, undefined, { sensitivity: 'accent' }) === 0
export const isTaken = (banks: Bank[], title: string, except?: string) => banks.some(b => b.presets.some(p => p.id !== except && sameName(p.title, title)))

/** A name to suggest for a new preset: the current one, with a number if it's taken. */
export function freeName(banks: Bank[], title: string): string {
  const base = title || 'New Preset', names = [base, ...Array.from({ length: 98 }, (_, i) => `${letters(base).slice(0, 36).join('')} ${i + 2}`)]
  return names.find(n => !isTaken(banks, n)) ?? base
}

/** Why the typed name can't be used, or undefined if it can. `renaming` is the id of the preset being renamed. */
export function nameProblem(banks: Bank[], typed: string, renaming?: string): string | undefined {
  const name = tidyName(typed)
  if (!name) return 'Type a name.'
  return isTaken(banks, name, renaming) ? 'Another preset already has that name.' : undefined
}
