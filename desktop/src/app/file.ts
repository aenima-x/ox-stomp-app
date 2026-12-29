// The file of a preset, `.oxstomp`: JSON with the name, the cabinet, the microphones and where every control stands.
// The same as in the Mac app (PresetFile.swift): change both. The files come from other people, so nothing in them is trusted.
import { isRecord } from '../kit/message.ts'
import { indexOf, tidyName, type Control } from './controls.ts'

export const extension = 'oxstomp', formatName = 'oxstomp-preset', formatVersion = 1, longestFile = 1_000_000
export interface Sound { name: string, cab: number, mics: [number, number], controls: Record<string, number> }

/** The cabinet and the microphones go by themselves, and the effects follow them. The output's mute is the bypass, which isn't part of the sound. */
const apart = /^(AUX [12]\/effect_0\/(cab|mic)|AUX [34]\/effect_0\/cabinet|MASTER\/out\/mute)$/
export const inFile = (key: string) => !apart.test(key)

/** One control per line: its position, which is what counts, and what the pedal reads there, for people. */
export function writeFile(s: Sound, controls: Record<string, Control>, firmware: string): string {
  const lines = Object.keys(s.controls).sort().map(k => `    ${JSON.stringify(k)}: [${s.controls[k]}, ${JSON.stringify(controls[k]?.text ?? '')}]`)
  return `{
  "format": "${formatName}",
  "version": ${formatVersion},
  "name": ${JSON.stringify(s.name)},
  "firmware": ${JSON.stringify(firmware)},
  "cabinet": ${s.cab},
  "mics": [${s.mics.join(', ')}],
  "controls": {
${lines.join(',\n')}
  }
}
`
}

export class BadFile extends Error {}

/** What a file holds that this pedal has too. `skipped` counts the settings that are only in the file or only in the pedal. */
export function readFile(text: string, here: Record<string, Control>): Sound & { skipped: number } {
  const damaged = () => new BadFile("This preset file is damaged, so nothing was changed.")
  let file: unknown
  try { file = JSON.parse(text.replace(/^\uFEFF/, '')) } catch { file = undefined }
  if (text.length > longestFile || !isRecord(file) || file.format !== formatName) throw new BadFile("This isn't an OX Stomp preset file, so nothing was changed.")
  if (typeof file.version !== 'number' || !Number.isInteger(file.version) || file.version < 1) throw damaged()
  if (file.version > formatVersion) throw new BadFile('This preset file was made by a newer version of the app. Update the app to import it.')
  const upTo = (key: string) => (here[key]?.options.length ?? 0) - 1, whole = (v: unknown, most: number): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) <= most
  const { name, cabinet, mics } = file
  if (typeof name !== 'string' || !whole(cabinet, upTo('AUX 1/effect_0/cab')) || !Array.isArray(mics) || mics.length !== 2 || !mics.every((m, i) => whole(m, upTo(`AUX ${i + 1}/effect_0/mic`))) || !isRecord(file.controls)) throw damaged()
  const controls: Record<string, number> = {}, entries = Object.entries(file.controls), wanted = Object.keys(here).filter(inFile)
  for (const [key, v] of entries) {
    const at: unknown = Array.isArray(v) ? v[0] : undefined
    if (typeof at !== 'number' || !(at >= 0 && at <= 1)) throw damaged()
    if (Object.hasOwn(here, key) && inFile(key)) controls[key] = at
  }
  const known = Object.keys(controls).length
  if (known < wanted.length / 2) throw damaged() // it would leave a mixture of two sounds
  return { name: tidyName(name) || 'Imported', cab: cabinet, mics: [mics[0] as number, mics[1] as number], controls, skipped: entries.length - known + wanted.length - known }
}

/** Whether a control stands where the file says. The ones with options only have to be on the same one. */
export const agrees = (c: Control, at: number) => c.options.length > 1 ? indexOf(c) === indexOf({ ...c, normalized: at }) : Math.abs(c.normalized - at) < 1e-4

const links = /\/(link|pan_link)$/, first = /\/(a_b_select|mode|sync)$/
/** The links are off meanwhile, or the pedal would move what they join, and what changes the meaning of others goes first. */
export function inOrder(keys: string[]) {
  const rest = keys.filter(k => !links.test(k))
  return { links: keys.filter(k => links.test(k)), rest: [...rest.filter(k => first.test(k)), ...rest.filter(k => !first.test(k))] }
}

/** To suggest a name for the file: what Windows doesn't take is left out too. */
export const fileName = (name: string) => `${tidyName(name).replace(/[<>"|?*]/g, '-').replace(/[. ]+$/, '') || 'Preset'}.${extension}`
