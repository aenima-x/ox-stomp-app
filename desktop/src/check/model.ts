// `npm run check:model`: the model's self-test against a simulated pedal, each part with its own, all at once.
import { cleanName, freeName, isMuted, knobBank, makePreset, nameProblem, numberOf, shown, side, storedName, tidyName } from '../app/controls.ts'
import { Model, sleep, timeA, timeB, timeLink } from '../app/model.ts'
import { parts, selfTest } from './selftest.ts'
import { SimulatedPedal } from './simulated.ts'
import { agrees } from '../app/file.ts'
import { newSound } from '../app/new.ts'

const bad: string[] = []
let count = 0
const same = (a: unknown, b: unknown, what: string) => { count++; if (JSON.stringify(a) !== JSON.stringify(b)) bad.push(`${what}: ${JSON.stringify(a)}, not ${JSON.stringify(b)}`) }
async function connected(pedal: SimulatedPedal) {
  let here = true
  const model = new Model({ clientID: 'check:model', open: async () => here ? pedal : undefined })
  const running = model.run()
  for (let i = 0; i < 100 && model.state.status !== 'connected'; i++) await sleep(50)
  same(model.state.status, 'connected', 'connects')
  return { model, unplug: async () => { here = false; await pedal.close() }, plug: () => { here = true }, stop: async () => { await model.stop(); await running } }
}

function text() {
  const control = (text: string, normalized = 0) => ({ path: '', name: '', normalized, text, options: [] })
  same(['', '-0.0 dB', '0.00800005', '-5.96e-08', '12.5', '3.14159', '40 ms', '--', '1e-3x'].map(t => shown(control(t))), ['–', '0.0 dB', '0.01', '0.00', '12.5', '3.14', '40 ms', '--', '1e-3x'], 'values as text')
  same([0, 0.5, 1, 0.35, 0.501].map(v => side(control('', v))), ['100 L', 'C', '100 R', '30 L', 'C'], 'sides')
  same(cleanName('000000_4x12 Green Punch 1_cab20_mic5_mic4'), '4x12 Green Punch 1', 'clean name')
  same(cleanName('My_cab_mic_cab2_mic1_mic0_1'), 'My_cab_mic', 'clean name with a suffix')
  same([storedName('A', 3, [1, 2]), numberOf('000012_A'), numberOf('A')], ['000000_A_cab3_mic1_mic2', '000012', '000000'], 'stored name')
  same([tidyName('  ../a/b:c\n '), tidyName('Ñ'.repeat(60)).length, tidyName('🎸'.repeat(41)), tidyName('\u200b')], ['-a-b-c', 40, '🎸'.repeat(40), ''], 'typed names')
  const banks = [{ id: knobBank, presets: [makePreset('1', 'Clean'), makePreset('2', 'Clean 2')] }]
  same([freeName(banks, 'clean'), freeName(banks, ''), freeName(banks, 'Other')], ['clean 3', 'New Preset', 'Other'], 'free names')
  same([nameProblem(banks, ' ') !== undefined, nameProblem(banks, 'CLEAN') !== undefined, nameProblem(banks, 'CLEAN', '1'), nameProblem(banks, 'Cléan')], [true, true, null, null], 'name problems')
}

/** What the pedal does on its own, and losing it. */
async function changes() {
  const pedal = new SimulatedPedal(), { model, unplug, plug, stop } = await connected(pedal), mix = 'MASTER/effect_3/mix'
  same([model.state.firmware, Object.keys(model.state.controls).length > 40, model.state.banks.map(b => b.id), model.state.rigKnob.length], ['9.9.9', true, ['RIG Knob', 'Your Presets', 'Other Presets', 'Rock'], 6], 'everything loaded')
  const path = model.state.controls[mix]!.path
  await sleep(1600)
  pedal.sound.controls.set(mix, 0.75)
  pedal.send('check:model', { pathID: pedal.number(4718, path + '/normalized_value'), json: '0.75' })
  await sleep(200)
  same([model.state.controls[mix]!.normalized, model.state.controls[mix]!.text, model.state.edited], [0.75, '75.00 %', true], "the pedal's own knob")
  model.setEditing([mix], true); model.set([mix], 0.5); await sleep(100)
  pedal.sound.controls.set(mix, 0.1)
  model.announced(4718, path)
  await sleep(200)
  same(model.state.controls[mix]!.normalized, 0.5, "a knob being dragged isn't moved by the pedal")
  model.setEditing([mix], false); await sleep(200)
  same(model.state.controls[mix]!.normalized, 0.1, 'and follows it when released')
  const writes = pedal.log.length
  for (let i = 0; i <= 1000; i++) model.set([mix], i / 1000)
  await sleep(200)
  same([pedal.value(mix), pedal.log.slice(writes).filter(l => l.startsWith('set')).length], [1, 2], 'only the latest value is sent')
  model.set([mix], NaN); await sleep(50)
  same(pedal.value(mix), 1, 'no number, no write')
  model.set([timeLink], 1); model.set([timeA], 0.4); model.set([timeB], 0.2); await sleep(200)
  same(pedal.log.some(l => l.includes('/delay_b/normalized_value')), false, 'linked: only the first time is sent')
  pedal.faults.push('uasrv.invalid_value')
  model.setCab(9); await sleep(300)
  same([model.state.notice.includes('uasrv.invalid_value'), model.state.cab], [true, pedal.sound.cab], 'a refusal is shown, and what the pedal has')
  model.setCab(7); model.announced(4715, '/panel/emperor_state/x'); await sleep(200)
  same([model.state.cab, pedal.sound.cab], [7, 7], 'reading the panel while writing it')
  await unplug(); await sleep(50)
  same([model.state.status, Object.keys(model.state.controls).length], ['searching', 0], 'unplugged')
  plug()
  for (let i = 0; i < 80 && (model.state.status as string) !== 'connected'; i++) await sleep(50)
  same([model.state.status, model.state.cab], ['connected', 7], 'plugged back')
  await stop()
  same(pedal.disconnected, true, 'says goodbye')
}

async function solo() {
  const pedal = new SimulatedPedal(), first = await connected(pedal), { model } = first, wait = () => sleep(250), all = ['AUX 1', 'AUX 2', 'AUX 3', 'AUX 4'], room = ['AUX 3', 'AUX 4']
  const muted = () => all.filter(c => isMuted(model.state, c)), mute = (c: string) => pedal.sound.controls.get(c + '/out/mute')
  same(pedal.heard, all, 'everything is heard')
  model.setSolo(['AUX 2'], true); await wait(); same([pedal.heard, muted(), model.state.edited], [['AUX 2'], [], false], 'only mic 2 in solo, and not an edit')
  model.setSolo(room, true); await wait(); same(pedal.heard, ['AUX 2', ...room], 'and the room too')
  await model.saveAs('With a solo'); await wait()
  const saved = [...pedal.stored.values()].at(-1)!
  same([pedal.heard, model.state.solo, all.map(c => saved.sound.controls.get(c + '/out/mute')), model.state.notice], [['AUX 2', ...room], ['AUX 2', ...room], [0, 0, 0, 0], ''], 'saving keeps the solo and leaves it out of the preset')
  model.setSolo(all, false); await wait(); same([pedal.heard, model.state.solo], [all, []], 'solo off')
  model.setMute(['AUX 1'], true); await wait(); model.setSolo(['AUX 2'], true); await wait(); model.setMute(room, true); await wait()
  same([pedal.heard, muted()], [['AUX 2'], ['AUX 1', ...room]], 'the user\'s own mutes are kept apart')
  model.setSolo(['AUX 1'], true); await wait(); same(pedal.heard, ['AUX 1', 'AUX 2'], 'a muted channel in solo is heard')
  model.setMute(['AUX 1'], true); await wait(); same([pedal.heard, model.state.solo], [['AUX 2'], ['AUX 2']], 'muting it takes it out')
  model.setSolo(['AUX 2'], false); await wait(); same([pedal.heard, muted()], [['AUX 2'], ['AUX 1', ...room]], 'and they come back')
  for (let i = 0; i < 31; i++) model.setSolo(['AUX 4'], i % 2 === 0)
  await wait(); same([pedal.heard, model.state.solo], [['AUX 4'], ['AUX 4']], 'pressed many times')
  const other = [...pedal.stored].find(([id]) => id !== pedal.active)![0]
  await model.load(other); await wait(); same([pedal.heard, model.state.solo, muted(), model.state.edited], [all, [], [], false], 'loading ends it, with the mutes of the preset')
  model.setSolo(['AUX 2'], true); await wait()
  pedal.sound.controls.set('AUX 1/out/mute', 0); model.announced(4718, model.state.controls['AUX 1/out/mute']!.path); await wait()
  same([model.state.solo, muted()], [[], room], 'changed on the iPad: what the pedal has stands')
  model.setMute(room, false); await wait(); model.setMute(['AUX 1'], true); await wait(); model.setSolo(['AUX 2'], true); await wait()
  await first.unplug(); await sleep(50); first.plug()
  for (let i = 0; i < 80 && model.state.status !== 'connected'; i++) await sleep(50)
  same([model.state.status, pedal.heard, model.state.solo, muted()], ['connected', ['AUX 2'], ['AUX 2'], ['AUX 1']], 'it survives unplugging')
  await first.stop()
  same([mute('AUX 1'), pedal.heard], [1, ['AUX 2', ...room]], 'closing puts the user\'s mutes back')
}

/** One preset exported, another loaded, and the file imported over it: the same sound must come back. */
async function files() {
  const pedal = new SimulatedPedal(), { model, stop } = await connected(pedal), wait = (ms = 250) => sleep(ms), link = 'MASTER/effect_2/link', panLink = 'MASTER/effect_2/pan_link'
  model.set([timeLink], 0); await wait(); model.set([timeB], 0.7); model.set([timeA], 0.2); model.setMute(['AUX 1'], true); await wait(); model.set([link], 1); model.set([panLink], 1); model.set(['MASTER/effect_2/mode'], 1); await wait()
  model.setSolo(['AUX 2'], true); await wait()
  const sound = () => { const c = new Map(pedal.sound.controls); return { cab: pedal.sound.cab, mics: [...pedal.sound.mics], controls: Object.fromEntries(c) } }, was = sound(), name = model.state.currentPresetName
  was.controls['AUX 1/out/mute'] = 1; for (const c of ['AUX 2', 'AUX 3', 'AUX 4']) was.controls[c + '/out/mute'] = 0 // the user's own mutes, not the solo's
  const writes = pedal.log.length, file = (await model.exportPreset())!
  same([file.name, model.state.solo, pedal.log.slice(writes).some(l => /^(set|post)/.test(l))], [name, ['AUX 2'], false], 'exporting changes nothing')
  same(['sim', 'aaaa', 'uid', 'MASTER/out/mute'].filter(w => file.text.includes(w)), [], 'no identifiers in the file, nor the bypass')
  const other = [...pedal.stored].find(([id]) => id !== pedal.active)![0], stored = JSON.stringify([...pedal.stored].map(([id, p]) => [id, p.name, [...p.sound.controls]]))
  await model.load(other); await wait(); same(JSON.stringify(sound()) === JSON.stringify(was), false, 'another sound')
  let opened = false; const watch = setInterval(() => { if (model.state.saving && pedal.sound.controls.get('AUX 1/out/gain') !== was.controls['AUX 1/out/gain'] && pedal.sound.cab === was.cab) opened ||= pedal.sound.controls.get('MASTER/out/mute') === 0 }, 2)
  await model.importPreset(file.text); clearInterval(watch); await wait()
  same(sound(), was, 'the imported sound is the exported one')
  same([opened, model.state.notice, model.state.edited, model.state.imported, model.state.currentPreset, model.state.solo], [false, '', true, name, other, []], 'imported in silence, as changes that are not saved')
  same(Object.entries(was.controls).filter(([k, v]) => model.state.controls[k]!.normalized !== v).map(([k]) => k), [], 'and the window shows it')
  same(JSON.stringify([...pedal.stored].map(([id, p]) => [id, p.name, [...p.sound.controls]])) === stored, true, 'no preset was touched')
  const kept = sound().controls, stay = [pedal.sound.cab, ...pedal.sound.mics]
  model.setSolo(['AUX 2'], true); await wait(); await model.newPreset(); await wait()
  const neutral = newSound(model.state.controls), at = sound().controls
  same(Object.entries(at).filter(([k, v]) => k in neutral ? !agrees(model.state.controls[k]!, neutral[k]!) || model.state.controls[k]!.normalized !== v : v !== kept[k]).map(([k]) => k), [], 'a new preset is neutral, and the rest stays')
  same([[pedal.sound.cab, ...pedal.sound.mics], model.state.imported, model.state.isNew, model.state.edited, model.state.solo, model.state.notice, model.userPreset, pedal.value('MASTER/out/mute')], [stay, 'New Preset', true, true, [], '', undefined, 0], 'a new preset is not saved')
  same(JSON.stringify([...pedal.stored].map(([id, p]) => [id, p.name, [...p.sound.controls]])) === stored, true, 'and no preset was touched')
  await model.importPreset(file.text); await wait(); same([sound(), model.state.isNew, model.state.imported], [was, false, name], 'a file over a new preset')
  await model.saveAs('From a File'); await wait(); same([model.state.currentPresetName, model.state.imported, model.state.edited, model.state.notice], ['From a File', '', false, ''], 'and saved')
  model.setBypass(true); await wait(); await model.importPreset(file.text); await wait()
  same([model.state.bypassed, pedal.value('MASTER/out/mute'), model.state.edited], [true, 1, true], 'imported in bypass, it stays muted')
  await model.load(other); await wait(); same([model.state.imported, model.state.edited], ['', false], 'loading a preset forgets the file')
  await model.newPreset(); await wait(); same([model.state.isNew, model.state.bypassed, pedal.value('MASTER/out/mute')], [true, true, 1], 'new in bypass, it stays muted')
  await model.load(other); await wait(); same([model.state.isNew, model.state.edited, JSON.stringify(sound().controls['AUX 1/out/gain'])], [false, false, JSON.stringify(pedal.stored.get(other)!.sound.controls.get('AUX 1/out/gain'))], 'loading the same preset leaves the new one')
  await model.newPreset(); await wait(); await model.saveAs('Brand New'); await wait(); same([model.state.isNew, model.state.currentPresetName, model.state.edited, model.userPreset?.title], [false, 'Brand New', false, 'Brand New'], 'a new preset, saved'); await model.load(other); await wait()
  model.setBypass(false); await wait()
  const before = JSON.stringify(sound()), log = pedal.log.length
  await model.importPreset(file.text.replace(/"cabinet": \d+/, '"cabinet": 99')); await wait()
  same([JSON.stringify(sound()) === before, pedal.log.slice(log).some(l => l.startsWith('set')), model.state.notice.includes('damaged'), model.state.edited], [true, false, true, false], 'a damaged file writes nothing'); model.dismissNotice()
  await model.importPreset(file.text.replace(/\n    "MASTER\/effect_3\/mix".*/, '')); await wait(); same([model.state.notice.includes('1 of its settings don'), model.state.imported], [true, name], 'one setting missing is told'); model.dismissNotice()
  pedal.faults.push('uasrv.invalid_value'); await model.load(other); await wait(); model.dismissNotice(); await model.load(other); await wait()
  pedal.faults.push('uasrv.invalid_value'); await model.importPreset(file.text); await wait()
  same([pedal.value('MASTER/out/mute'), model.state.notice.includes('uasrv.invalid_value'), model.state.imported, model.state.saving], [0, true, '', false], 'a refusal is shown, and the output is open again')
  await stop()
}

async function outputThatStaysMuted() {
  const pedal = new SimulatedPedal(), { model, stop } = await connected(pedal), presets = pedal.stored.size
  pedal.sound.controls.set('MASTER/out/mute', 1)
  await model.saveAs('Silent')
  same([pedal.stored.size, model.state.notice.includes('stayed muted')], [presets, true], 'nothing is saved while muted')
  await stop()
}

text()
await Promise.all([changes(), solo(), files(), outputThatStaysMuted(), ...parts.filter(p => p !== 'typed').map(async part => { // the simulated pedal doesn't know what each position reads
  const pedal = new SimulatedPedal(), lines: string[] = []
  for (const [path, value] of [['current_cab_selection', 15], ['current_mic1_selection', 5]] as const) pedal.edit(path, value) // changes that weren't saved
  const { model, stop } = await connected(pedal)
  const ok = await selfTest(model, [part], line => { lines.push(line); if (/^(OK|FAIL)/.test(line)) count++ })
  if (!ok) bad.push(`${part}\n${lines.map(l => '    ' + l).join('\n')}`)
  await stop()
})])
console.log(bad.length ? `model FAILED:\n  ${bad.join('\n  ')}` : `model: OK (${count} checks)`)
process.exit(bad.length ? 1 : 0)
