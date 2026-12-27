// `npm run check:model`: the model's self-test against a simulated pedal, each part with its own, all at once.
import { cleanName, freeName, knobBank, makePreset, nameProblem, numberOf, shown, side, storedName, tidyName } from '../app/controls.ts'
import { Model, sleep, timeA, timeB, timeLink } from '../app/model.ts'
import { parts, selfTest } from './selftest.ts'
import { SimulatedPedal } from './simulated.ts'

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

async function outputThatStaysMuted() {
  const pedal = new SimulatedPedal(), { model, stop } = await connected(pedal), presets = pedal.stored.size
  pedal.sound.controls.set('MASTER/out/mute', 1)
  await model.saveAs('Silent')
  same([pedal.stored.size, model.state.notice.includes('stayed muted')], [presets, true], 'nothing is saved while muted')
  await stop()
}

text()
await Promise.all([changes(), outputThatStaysMuted(), ...parts.map(async part => {
  const pedal = new SimulatedPedal(), lines: string[] = []
  for (const [path, value] of [['current_cab_selection', 15], ['current_mic1_selection', 5]] as const) pedal.edit(path, value) // changes that weren't saved
  const { model, stop } = await connected(pedal)
  const ok = await selfTest(model, [part], line => { lines.push(line); if (/^(OK|FAIL)/.test(line)) count++ })
  if (!ok) bad.push(`${part}\n${lines.map(l => '    ' + l).join('\n')}`)
  await stop()
})])
console.log(bad.length ? `model FAILED:\n  ${bad.join('\n  ')}` : `model: OK (${count} checks)`)
process.exit(bad.length ? 1 : 0)
