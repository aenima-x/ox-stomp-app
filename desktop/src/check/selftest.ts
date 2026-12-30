import { readFileSync } from 'node:fs'
import { indexOf, isMuted, isOn, muteKeys, soloChannels, storedName, userBank, type Control, type Preset } from '../app/controls.ts'
import { scaleKey, typed as positionOf } from '../app/typed.ts'
import { outputMute, panA, panB, panLink, sleep, timeA, timeB, timeLink, type Model } from '../app/model.ts'
import { agrees } from '../app/file.ts'
import { newSound } from '../app/new.ts'

const panel = '/panel/emperor_state', mix = 'MASTER/effect_3/mix', rate = 'MASTER/effect_2/rate', depth = 'MASTER/effect_2/depth'
export const parts = ['controls', 'delay', 'depth', 'typed', 'presets', 'files', 'rigs'] as const
export type Part = typeof parts[number]

/** Drives the pedal through the same calls the interface uses, then puts everything back. The Mac app's test, in parts. */
export async function selfTest(model: Model, chosen: readonly Part[], say: (line: string) => void): Promise<boolean> {
  let ok = true
  const check = (what: string, good: boolean) => { say((good ? 'OK   ' : 'FAIL ') + what); ok &&= good }
  const s = () => model.state, control = (key: string): Control | undefined => s().controls[key], at = (key: string) => control(key)?.normalized ?? -1
  const near = (a: number, b: number, by = 1e-4) => Math.abs(a - b) < by
  const all = () => s().banks.flatMap(b => b.presets), muted = () => isOn(control(outputMute))
  const until = async (good: () => boolean, tries = 40) => { for (let i = 0; i < tries; i++) { if (good()) { await sleep(250); return good() } await sleep(50) } return false }
  /** Judging by the pedal itself, not by the app's copy. */
  const pedal = async (key: string) => {
    const path = control(key)?.path, p = path ? await model.client?.node('engine', path).then(n => n.properties, () => undefined) : undefined
    return { value: typeof p?.normalized_value === 'number' ? p.normalized_value : -1, text: typeof p?.string_value === 'string' ? p.string_value.trim() : '?' }
  }
  const panelValue = (key: string) => model.client?.get('panel', `${panel}/${key}/value`).catch(() => undefined)
  const drag = async (key: string, to: number, steps = 40) => {
    const from = at(key)
    model.setEditing([key], true)
    for (let i = 1; i <= steps; i++) { model.set([key], from + (to - from) * i / steps); await sleep(8) }
    model.setEditing([key], false)
    await sleep(600)
  }
  /** The pedal's mutes of both microphones and the room, such as "1011". */
  const mutes = async () => { let t = ''; for (const k of muteKeys) t += (await pedal(k)).value; return t }
  const agree = async (...keys: string[]) => { for (const k of keys) { const p = await pedal(k); if (!near(p.value, at(k)) || p.text !== control(k)?.text) return false } return true }
  const putBack = async (keys: string[], values: number[]) => { for (const [i, k] of keys.entries()) { model.set([k], values[i]!); await sleep(300) } }

  const before = s().controls, preset0 = s().currentPreset, bypass0 = s().bypassed, cab0 = s().cab, mics0 = s().mics, notices0 = model.notices.length

  async function controls() {
    const v = at(mix), target = v < 0.5 ? v + 0.05 : v - 0.05, text0 = control(mix)?.text
    model.setEditing([mix], true)
    for (let i = 1; i <= 20; i++) model.set([mix], v + (target - v) * i / 20)
    model.setEditing([mix], false)
    check('slider follows', await until(() => near(at(mix), target, 0.002) && control(mix)?.text !== text0))
    const room = ['AUX 3/effect_0/room_mic', 'AUX 4/effect_0/room_mic'], r = (indexOf(control(room[0]!)) + 1) % 6
    model.choose(room, r)
    check('room mic on both channels', await until(() => room.every(k => indexOf(control(k)) === r)))
    const m = (s().mics[1] + 1) % 6
    model.setMic(1, m)
    check('mic 2: panel and effect agree', await until(() => s().mics[1] === m && indexOf(control('AUX 2/effect_0/mic')) === m) && await panelValue('current_mic2_selection') === m)
    const k = (s().cab + 1) % 22
    model.setCab(k)
    check('cab reaches all four channels', await until(() => s().cab === k && ['AUX 1/effect_0/cab', 'AUX 2/effect_0/cab', 'AUX 3/effect_0/cabinet', 'AUX 4/effect_0/cabinet'].every(c => indexOf(control(c)) === k)))
    const power = model.compressorOn
    model.setCompressor(!power); await sleep(500)
    check(`compressor ${power ? 'off' : 'on'}`, model.compressorOn !== power && await agree('MASTER/effect_1/meter'))
    check('changes are noticed', s().edited)
    const mutes0 = await mutes(), own = () => soloChannels.map(c => isMuted(s(), c) ? 1 : 0).join('')
    model.setSolo(['AUX 2'], true); await sleep(500)
    check('solo: the pedal mutes the others', await mutes() === '1011' && own() === mutes0)
    model.setSolo(['AUX 3', 'AUX 4'], true); await sleep(500)
    check('two in solo', await mutes() === '1000')
    model.setSolo(soloChannels, false); await sleep(500)
    check('solo off: the mutes are as before', await mutes() === mutes0 && own() === mutes0)
    const active = s().currentPreset, feet = s().footswitchMode, other = feet === 3 ? 1 : 3
    model.setFootswitchMode(other); await sleep(700)
    const changed = await panelValue('right_footswitch_mode')
    model.setFootswitchMode(feet); await sleep(700)
    check(`footswitch mode ${feet} -> ${other} -> ${feet}`, changed === other && await panelValue('right_footswitch_mode') === feet && s().footswitchMode === feet)
    // Entering an A / B mode, the pedal loads the rig it is on. If that preset was already active the app can't tell, and keeps the mark.
    const rig = s().rigKnob[s().rigPosition]
    if (other === 3) check(`the pedal loaded its rig, ${rig?.title}`, s().currentPreset === rig?.id && (active === rig?.id || !s().edited))
    const next = all().find(p => p.id !== s().currentPreset && p.id !== preset0)
    if (next) { void model.load(next.id); check(`load preset ${next.title}`, await until(() => s().currentPreset === next.id && s().currentPresetName === next.title)) }
    await sleep(1700)
    check('loading is not editing', !s().edited)
    model.setBypass(false); check('bypass off opens the output', await until(() => !s().bypassed && !muted()))
    model.setBypass(true); check('bypass on mutes the output', await until(() => s().bypassed && muted()))
  }

  async function delay() {
    const pans = [panA, panB, panLink], pans0 = pans.map(at)
    const both = async (a: number, b: number) => near(at(panA), a, 0.002) && near(at(panB), b, 0.002) && await agree(panA, panB)
    model.set([panLink], 1); await sleep(400)
    for (const [key, target] of [[panB, 0.25], [panA, 0.1], [panB, 0.6]] as const) {
      await drag(key, target)
      const a = key === panA ? target : 1 - target
      check(`linked: ${key.slice(-5)} moves both, mirrored`, await both(a, 1 - a))
    }
    model.set([panLink], 0); await sleep(400)
    await drag(panB, 0.9); check('apart: pan B moves alone', await both(0.4, 0.9))
    await drag(panA, 0.2); check('apart: pan A moves alone', await both(0.2, 0.9))
    model.set([panLink], 1); await sleep(600)
    check(`linking again: the window shows what the pedal did (A ${at(panA).toFixed(3)}, B ${at(panB).toFixed(3)})`, await agree(panA, panB))
    model.set([panLink], 0); await sleep(300)
    await putBack(pans, pans0)
    check('pans restored', await agree(...pans) && pans.every((k, i) => near(at(k), pans0[i]!)))

    const times = [timeA, timeB, timeLink], times0 = times.map(at), read = () => `A ${control(timeA)?.text}, B ${control(timeB)?.text}`
    const matches = async (a?: number, b?: number) => await agree(timeA, timeB) && (a === undefined || near(at(timeA), a, 0.01)) && (b === undefined || near(at(timeB), b, 0.01))
    model.set([timeLink], 1); await sleep(400)
    await drag(timeB, 0.3); check(`times linked: B to 0.30 (${read()})`, await matches(undefined, 0.3))
    await drag(timeA, 0.5); check(`times linked: A to 0.50 (${read()})`, await matches(0.5))
    model.set([timeLink], 0); await sleep(400)
    await drag(timeB, 0.2); check(`times apart: only B moves (${read()})`, await matches(0.5))
    model.set([timeLink], 1); await sleep(600); check(`linking times again (${read()})`, await matches())
    await drag(timeA, 0.4); check(`times linked, not equal: A to 0.40 (${read()})`, await matches(undefined, 0.16))
    await drag(timeB, 0.25); check(`times linked, not equal: B to 0.25 (${read()})`, await matches(undefined, 0.25))
    model.set([timeLink], 0); await sleep(300)
    await putBack(times, times0)
    check(`times restored (${read()})`, await agree(...times) && times.every((k, i) => near(at(k), times0[i]!)))
  }

  async function modulation() {
    const was = [rate, depth].map(at)
    for (const r of [0, 0.5]) {
      model.set([rate], r); await sleep(500)
      for (const target of [0.25, 1]) { await drag(depth, target, 20); check(`rate ${control(rate)?.text}, depth to ${target}: "${control(depth)?.text}"`, near(at(depth), target, 0.01) && await agree(depth)) }
    }
    model.set([rate], 0); await sleep(500); check(`rate off again: depth reads "${control(depth)?.text}"`, await agree(depth))
    await putBack([rate, depth], was); await sleep(300)
    check('rate and depth restored', await agree(rate, depth) && near(at(rate), was[0]!) && near(at(depth), was[1]!))
  }

  /** Types a value for one control of each kind, in bypass, and compares with what the pedal then reads. */
  async function typed() {
    const list = (JSON.parse(readFileSync(new URL('measured.json', import.meta.url), 'utf8')) as { pedal: [string[], string, string][] }).pedal
    const mode = 'MASTER/effect_2/mode', keys = [mode, ...list.flatMap(l => l[0]).filter(k => k !== mode), timeA, timeB], was = keys.map(at), link0 = at(timeLink), wrong: string[] = []
    model.setBypass(true); await sleep(500)
    for (const [k, text, wanted] of list) {
      const c = control(k[0]!)!, x = k[0] === mode ? c.options.indexOf(text) / (c.options.length - 1) : positionOf(scaleKey(k[0]!, control), c, text)
      if (x === undefined) { wrong.push(`${k[0]}: ${text} refused`); continue }
      model.set(k, x); await sleep(250)
      for (const one of k) { const t = (await pedal(one)).text; if (t !== wanted && !(/^[-\d.]+$/.test(t) && near(Number(t), Number(wanted)))) wrong.push(`${one}: ${text} typed, reads ${t}, not ${wanted}`) }
    }
    check(`${list.length} values typed ${wrong.join('; ')}`, !wrong.length)
    model.set([timeLink], 0); await sleep(300)
    for (const [i, k] of keys.entries()) { model.set([k], was[i]!); await sleep(k === mode ? 300 : 60) } // the mode first: it changes the times
    await sleep(300); model.set([timeLink], link0); await sleep(300); model.setBypass(bypass0); await sleep(400)
    const left = []; for (const [i, k] of keys.entries()) if (!near((await pedal(k)).value, was[i]!)) left.push(k)
    check(`typed values restored ${left}`, !left.length)
  }

  /** Saves, replaces, renames and deletes a preset of its own; every other preset must stay as it was. */
  async function presets() {
    const mine = (title: string) => s().banks.find(b => b.id === userBank)?.presets.find(p => p.title === title)
    const others = all(), first = 'Self Test Ñ 1', second = 'Self Test 2', factory = others.find(p => !p.isUser && !s().rigKnob.some(k => k.id === p.id))
    if (mine(first) || mine(second) || !factory) return check('no preset left from an earlier test', false)
    model.setBypass(true); await sleep(400)
    const mutes0 = await mutes()
    model.setSolo(['AUX 2'], true); await sleep(500)
    await model.saveAs(`  ${first} `)
    const p = mine(first)
    if (!p) return check(`save as new (${s().notice || '-'})`, false)
    check('save as new', s().currentPreset === p.id && s().currentPresetName === first && model.userPreset?.id === p.id)
    check('its name carries the cabinet and mics', p.rawName === storedName(first, s().cab, s().mics))
    await sleep(1800)
    check('the solo goes on after saving, and is not an edit', await mutes() === '1011' && s().solo.join() === 'AUX 2' && !s().edited)
    check('saved means not edited; bypass kept', !s().edited && s().bypassed && await panelValue('bypassed') === true)
    await model.saveAs(first.toLowerCase()); check('a taken name is refused', !mine(first.toLowerCase()) && s().notice !== ''); model.dismissNotice()
    const level = at(mix) < 0.5 ? 0.75 : 0.25
    model.set([mix], level); model.setCab((s().cab + 1) % 22); await sleep(700)
    const cab = s().cab
    check('changes are noticed', s().edited)
    await model.replace(p.id)
    check('replace, and the name follows the cabinet', !s().edited && !s().notice && !!mine(first)?.rawName.includes(`_cab${cab}_`))
    await model.rename(p.id, second); check('rename', mine(second)?.id === p.id && !mine(first) && s().currentPresetName === second)
    await model.load(factory.id); await sleep(2500); check('loading ends the solo', !s().solo.length)
    check('another preset is active, not edited', s().currentPreset === factory.id && !s().edited)
    model.setBypass(false); await sleep(500)
    await model.load(p.id); await sleep(900)
    check('the solo was not saved', await mutes() === mutes0)
    check('saved sound comes back, not silent', s().currentPreset === p.id && near(at(mix), level, 0.002) && s().cab === cab && !muted() && (await pedal(outputMute)).value === 0)
    model.setBypass(true); await sleep(400)
    await model.delete(factory.id); check("a factory preset can't be deleted", s().notice !== ''); model.dismissNotice()
    await model.delete(p.id); check('delete', !mine(second) && !s().notice)
    const key = (q: Preset) => `${q.id} ${q.rawName}`, now = new Set(all().map(key))
    check('all other presets untouched', others.every(q => now.has(key(q))))
  }

  /** Exports a sound with a bit of everything, loads another preset and imports the file over it: the pedal must have the same as before. */
  async function files() {
    const everything = async () => { const v: Record<string, number> = {}; for (const k of Object.keys(s().controls)) if (k !== outputMute) v[k] = (await pedal(k)).value; return v }
    const d = 'MASTER/effect_2/', active = s().currentPreset, other = all().find(p => !p.isUser && p.id !== active)!
    model.setBypass(true); model.set([timeLink], 0); await sleep(300)
    model.choose([d + 'mode'], 3); await sleep(300)
    model.set([timeA], 0.16); model.set([timeB], 0.4); model.set([d + 'recirc'], 0.7); model.setCab((s().cab + 5) % 22); model.setMic(0, (s().mics[0] + 1) % 7); model.set(['MASTER/effect_0/lf_gain'], 0.7); model.setMute(['AUX 3', 'AUX 4'], true); await sleep(300)
    model.set([timeLink], 1); await sleep(600)
    const was = await everything(), count = Object.keys(was).length, names = `${s().cab},${s().mics}`, file = await model.exportPreset()
    if (!file) return check(`exporting (${s().notice || '-'})`, false)
    const device = control(outputMute)!.path.split('/')[2]!
    check('the file has no identifiers', !file.text.includes(device) && !file.text.includes(active))
    await model.load(other.id); await sleep(2500)
    const between = await everything(); check('another sound', Object.keys(was).some(k => !near(between[k]!, was[k]!)))
    const start = performance.now(); await model.importPreset(file.text); const took = (performance.now() - start) / 1000
    await sleep(600)
    const now = await everything(), wrong = Object.keys(was).filter(k => !near(now[k]!, was[k]!))
    check(`imported in ${took.toFixed(1)} s: the same ${count} values ${wrong.slice(0, 5)}`, !wrong.length && `${s().cab},${s().mics}` === names)
    check("as changes that aren't saved, still in bypass", s().edited && s().imported !== '' && s().currentPreset === other.id && s().bypassed && muted() && (await pedal(outputMute)).value === 1)
    check('the window shows it', Object.keys(now).every(k => near(at(k), now[k]!)))
    // A new preset: the neutral sound, with the rest as it was.
    await model.newPreset(); await sleep(600)
    const fresh = await everything(), neutral = newSound(s().controls), off = Object.keys(neutral).filter(k => !agrees({ ...control(k)!, normalized: fresh[k]! }, neutral[k]!)), moved = Object.keys(now).filter(k => !(k in neutral) && !near(fresh[k]!, now[k]!))
    check(`new preset: ${Object.keys(neutral).length} neutral values ${off.slice(0, 5)}, the rest untouched ${moved.slice(0, 5)}`, !off.length && !moved.length && `${s().cab},${s().mics}` === names)
    const reads: string[] = []; for (const k of ['AUX 1/out/gain', 'MASTER/out/gain', 'MASTER/effect_0/mf_gain', 'MASTER/effect_3/bass', 'MASTER/effect_1/meter', 'MASTER/effect_2/power', 'MASTER/effect_3/power'].filter(k => k in neutral)) reads.push((await pedal(k)).text)
    check(`it reads ${reads}`, reads.every(t => /dB/.test(t) ? parseFloat(t) === 0 : !/^(on|gr|[+])/i.test(t)))
    check('not saved, still in bypass', s().edited && s().isNew && !model.userPreset && s().currentPreset === other.id && s().bypassed && (await pedal(outputMute)).value === 1)
  }

  /** Assigns other presets to every position and every footswitch rig, then puts them back. */
  async function rigs() {
    const stored = async () => { const a: unknown[] = []; for (const k of [1, 2, 3, 4, 5, 6].map(n => `rig_uid_${n}`).concat([...'ABCD'].map(l => `rig_${l}_index`))) a.push(await panelValue(k)); return a }
    const knob = s().rigKnob, slots = s().rigSlots, was = await stored(), here = s().rigPosition, bypass = s().bypassed, turned = knob.map((_, i) => knob[(i + 1) % 6]!.id)
    const same = (a: unknown[], b: unknown[]) => a.length === b.length && a.every((v, i) => v === b[i]), ids = () => s().rigKnob.map(p => p.id)
    if (knob.length !== 6 || knob.some(p => !p.id) || slots.length !== 4) return check('six rigs to test with', false)
    for (const [i, id] of turned.entries()) await model.assign(id, i)
    check('six positions assigned', same((await stored()).slice(0, 6), turned) && same(ids(), turned))
    check('the position in use is loaded at once', s().currentPreset === turned[here])
    check(`bypass kept (${bypass})`, s().bypassed === bypass && (!bypass || muted()))
    await model.assign(knob[0]!.id, 1); check('one preset on two positions', ids()[1] === ids()[5] && s().banks[0]!.presets.length === 6)
    slots.forEach((n, i) => model.setRigSlot(i, (n + 1) % 6)); await sleep(500)
    check('rigs A to D assigned', same((await stored()).slice(6), slots.map(n => (n + 1) % 6)))
    await model.assign('0'.repeat(32), 0); check("a preset that doesn't exist is refused", s().notice !== '' && ids()[0] === turned[0]); model.dismissNotice()
    // The pedal announces changes to every client but the one that wrote, so the announcement is played here.
    await model.client?.set('panel', panel + '/rig_uid_1', knob[0]!.id)
    model.announced(4715, panel + '/rig_uid_1')
    // The refusal above made the app read every control again, which goes first.
    const asked = performance.now(); let took = 0
    const seen = await until(() => { const yes = ids()[0] === knob[0]!.id; if (yes) took ||= performance.now() - asked; return yes }, 80)
    check(`changes made elsewhere show up (${(took / 1000).toFixed(2)} s)`, seen)
    // Rigs A to D first: the pedal only looks at them again when a position changes.
    slots.forEach((n, i) => model.setRigSlot(i, n)); await sleep(500)
    for (const [i, p] of knob.entries()) await model.assign(p.id, i)
    check('assignments restored', same(await stored(), was) && same(ids(), knob.map(p => p.id)) && same(s().rigSlots, slots))
  }

  const work: Record<Part, () => Promise<void>> = { controls, delay, depth: modulation, typed, presets, files, rigs }
  for (const part of parts) if (chosen.includes(part)) { say(`-- ${part}`); try { await work[part]() } catch (e) { check(`${part}: ${e}`, false) } }

  say('-- putting everything back')
  if (s().currentPreset !== preset0 || chosen.some(p => p !== 'delay' && p !== 'depth')) {
    model.setBypass(true); await sleep(400)
    await model.load(preset0); await sleep(600)
    check('loading in bypass stays muted', await until(() => s().currentPreset === preset0 && s().bypassed && muted()))
    // Loading brought back the preset as saved; these had been changed since.
    if (s().cab !== cab0) model.setCab(cab0)
    for (const i of [0, 1] as const) if (s().mics[i] !== mics0[i]) model.setMic(i, mics0[i])
    model.setBypass(bypass0); await sleep(700)
  }
  let left: string[] = []
  for (let pass = 0; pass < 4; pass++) { // some values settle a moment after others are written
    left = []
    for (const [key, was] of Object.entries(before)) if (!near((await pedal(key)).value, was.normalized)) left.push(key)
    if (!left.length || pass === 3) break
    say(`     restoring ${left.length}: ${left.slice(0, 3)}`)
    // Linked values can't be given back one by one, so the links are off meanwhile.
    const links = [timeLink, panLink]
    if (left.some(k => [timeA, timeB, panA, panB, ...links].includes(k))) { model.set(links, 0); await sleep(300) }
    for (const key of left) if (!links.includes(key)) model.set([key], before[key]!.normalized)
    await sleep(500)
    for (const key of links) if (before[key]) model.set([key], before[key].normalized)
    await sleep(500)
  }
  check(`everything restored on the pedal ${left.slice(0, 4)}`, !left.length && s().currentPreset === preset0 && s().bypassed === bypass0 && await panelValue('bypassed') === bypass0)
  const panelNow = await Promise.all(['current_cab_selection', 'current_mic1_selection', 'current_mic2_selection'].map(panelValue))
  check(`cabinet and mics restored (${panelNow})`, `${panelNow}` === `${[cab0, ...mics0]}`)
  check('window matches the pedal', Object.entries(before).every(([key, was]) => near(at(key), was.normalized)))
  // The refusals this test asks for are expected; any other warning is a failure, even if it went away.
  const wanted = ["That name can't be used", 'Command blocked for safety: factory preset', 'is no longer on the pedal'], shown = model.notices.slice(notices0), surprises = shown.filter(n => !wanted.some(w => n.includes(w)))
  check(`no unexpected warning (${shown.length} shown, ${model.client?.damagedFrames} damaged frames)`, !surprises.length)
  for (const n of surprises) say(`     warning: ${n}`)
  return ok
}
