// Checks that need no pedal: `npm run check`. The first half is the Mac app's OxClient.selfCheck() and retryCheck().
import { readFileSync } from 'node:fs'
import { isDeepStrictEqual } from 'node:util'
import { amount, milliseconds } from '../app/controls.ts'
import { freqAt, freqPosition, gainAt, gainPosition, graph, qAt, response, type Band } from '../app/eq.ts'
import { readingAt, typed } from '../app/typed.ts'
import { agrees, fileName, inOrder, longestFile, readFile, writeFile } from '../app/file.ts'
import { isNewer, versionIn } from '../app/updates.ts'
import { OxClient, persist } from '../kit/client.ts'
import { FrameSplitter, decode, encode } from '../kit/cobs.ts'
import { OxError } from '../kit/errors.ts'
import { ProtoReader, ProtoWriter, expandMulti } from '../kit/message.ts'
import { Service, allowsPost, allowsSet, allowsValue, isSafePresetName, presets } from '../kit/policy.ts'
import { FakePedal } from './fakepedal.ts'
import { newSound } from '../app/new.ts'

let count = 0
const bad: string[] = []
const expect = (ok: boolean, what: string) => { count++; if (!ok) bad.push(what) }
const same = (a: unknown, b: unknown, what: string) => expect(isDeepStrictEqual(a, b), `${what}: ${JSON.stringify(a, (_, v) => typeof v === 'bigint' ? String(v) : v)}`)
const fails = async (work: Promise<unknown>, kind: string, what: string) => same(await work.then(() => 'worked', e => e instanceof OxError ? e.kind : String(e)), kind, what)
const hex = (b: Uint8Array) => Buffer.from(b).toString('hex')
const services = Object.keys(Service) as Service[]

function framing() {
  same([...encode(new Uint8Array())], [0, 2, 1, 0], 'empty frame is the handshake')
  for (const n of [1, 5, 252, 253, 254, 255, 506, 600, 5000]) {
    const x = crypto.getRandomValues(new Uint8Array(n)), f = encode(x).slice(1, -1)
    expect(!f.includes(0) && hex(decode(f)) === hex(x), `COBS round trip ${n}`)
    f[f.length - 1]! ^= 0x15
    let damaged = false
    try { decode(f) } catch { damaged = true }
    expect(damaged, `damaged frame detected ${n}`)
  }
  // Made with the Mac app's Cobs.encode, from bytes i * 7 % 256.
  for (const [n, frame] of golden) same(hex(encode(Uint8Array.from({ length: n }, (_, i) => i * 7 % 256))).replace(/^(.{40}).*(.{40})$/, '$1…$2'), frame, `same frame as the Mac app ${n}`)
  const s = new FrameSplitter(), stream = [0, 1, 2, 0, 0, 3, 0, 4]
  same(stream.flatMap(b => s.push(Uint8Array.of(b))).map(f => [...f]), [[1, 2], [3]], 'frames split byte by byte')
  same(s.push(Uint8Array.of(5, 0, 6, 0)).map(f => [...f]), [[4, 5], [6]], 'frames joined across reads')
}
const golden: [number, string][] = [[1, '0001020100'], [40, '000129070e151c232a31383f464d545b62697077…9aa1a8afb6bdc4cbd2d9e0e7eef5fc030a113a00'], [253, '0001fe070e151c232a31383f464d545b62697077…6d747b828990979ea5acb3bac1c8cfd6dde44d00'], [254, '0001fe070e151c232a31383f464d545b62697077…828990979ea5acb3bac1c8cfd6dde44d03eb4500'], [600, '0001fe070e151c232a31383f464d545b62697077…eaf1f8ff060d141b222930373e454c535a615d00']]

function messages() {
  const big = 2n ** 64n - 1n, r = new ProtoReader(new ProtoWriter().number(2, big).number(3, 0).data(12, new Uint8Array(300)).bytes)
  same([r.numbers.get(2), r.numbers.has(3), r.blobs.get(12)?.length], [big, false, 300], 'numbers of 64 bits')
  for (const broken of [[0x08], [0x12, 5, 1], [0x0d, 0, 0, 0, 0]]) {
    let refused = false
    try { new ProtoReader(Uint8Array.from(broken)) } catch { refused = true }
    expect(refused, `malformed message ${broken}`)
  }
  const multi = { data: [7, 'x'], string: ['a', 'b', 'c'], name: [0, 1, 2], parent: [0, 0, 0], path: [1, 2] }
  same(expandMulti(multi), [['/a/b', 7], ['/a/c', 'x']], 'multi expansion')
  same(expandMulti({ ...multi, parent: [1, 0, 0] }), [], 'multi with a loop')
  same(expandMulti({ data: 1 }), null, 'not a multi')
}

function policy() {
  for (const p of ['/software/system/reboot', '/software/system/update/task', '/software/api2/register_pedal']) for (const s of services) expect(!allowsSet(s, p) && !allowsPost(s, p), `blocked ${s} ${p}`)
  for (const c of ['save', 'save_as', 'delete', 'rename', 'load']) expect(allowsPost('engine', `${presets}/${c}`) && !allowsPost('panel', `${presets}/${c}`), `allowed preset ${c}`)
  expect(isSafePresetName('000000_Ñandú 2_cab1_mic0_mic1') && !['', '../x', 'a/b', 'a\\b', '.x', 'a\nb', 'ñ'.repeat(101)].some(isSafePresetName), 'preset names')
  for (const c of ['delete_folder', 'delete_modified', 'import', 'export', 'move', 'new_folder', 'save_modified', 'save_control_map']) expect(!allowsPost('engine', `${presets}/${c}`), `blocked preset ${c}`)
  const panel = '/panel/emperor_state/', control = '/devices/d/buses/b/effects/effect_1/controls/mix/normalized_value'
  expect(!allowsSet('panel', panel + 'registration_updated'), 'blocked registration flag')
  for (const p of ['bypassed', 'current_cab_selection', 'current_mic1_selection', 'current_mic2_selection', 'current_rig_index', 'right_footswitch_mode', 'rig_uid_1', 'rig_uid_6', 'rig_A_index', 'rig_D_index']) expect(allowsSet('panel', panel + p) && !allowsSet('engine', panel + p), `${p} allowed`)
  for (const p of ['rig_uid_0', 'rig_uid_7', 'rig_E_index', 'bypassed/x', '']) expect(!allowsSet('panel', panel + p), `blocked ${p}`)
  expect(!allowsSet('panel', '/panel/other_state__/bypassed'), 'blocked other panel')
  expect(allowsSet('engine', control) && !allowsSet('panel', control) && !allowsSet('engine', control.replace('normalized_value', 'name')), 'controls')
  expect(!allowsSet('mixer', '/mixers/a/buses/b/effects/effect_1/controls/meter/normalized_value') && !allowsSet('mixer', control) && !allowsSet('system', control), 'internal mixer is read-only')
  const rig = panel + 'rig_uid_6', slot = panel + 'rig_D_index'
  expect(allowsValue(rig, 'a1'.repeat(16)) && !allowsValue(rig, 'a1'.repeat(16) + '\n') && !allowsValue(rig, 'nope') && !allowsValue(rig, 3), 'rig ids')
  expect(allowsValue(slot, 5) && ![6, -1, 1.5, 'a', '1', null, undefined].some(v => allowsValue(slot, v)), 'rig positions')
  expect(allowsValue(control, 0.5) && ![NaN, Infinity, '0.5', null, undefined].some(v => allowsValue(control, v)), 'control values')
}

async function retries() {
  const run = async (error: string, failures: number, tries: number) => {
    let calls = 0
    const ok = await persist(tries, 0.001, () => {}, async () => { if (++calls <= failures) throw new OxError('pedal', error) }).then(() => true, () => false)
    return [calls, ok]
  }
  same(await run('device.database_error', 2, 4), [3, true], 'passing error is retried')
  same(await run('device.database_error', 9, 4), [4, false], 'retries end')
  same(await run('device.database_error', 1, 1), [1, false], 'no retry when creating a preset')
  same(await run('uasrv.invalid_value', 1, 4), [1, false], "real refusals aren't retried")
}

const id = 'check:client', device = '/devices/d', mix = `${device}/buses/b/effects/effect_3/controls/mix`, user = 'u'.repeat(32), factory = 'f'.repeat(32)
async function connected() {
  const pedal = new FakePedal(), client = new OxClient(pedal, id), changes: [number, string, unknown][] = []
  client.onChange = (...change) => changes.push(change)
  await client.connect()
  for (const [uid, made] of [[user, false], [factory, true]]) pedal.tree.set(`4718 ${presets}/presets/${uid}`, { properties: { factory: made } })
  pedal.tree.set(`4718 ${presets}`, { properties: { user_root: '/root' } })
  return { pedal, client, changes }
}
const settle = () => new Promise(done => setTimeout(done, 30))

async function conversation() {
  const { pedal, client } = await connected()
  const long = { properties: { name: 'Ñandú '.repeat(400), normalized_value: 0.25 }, children: [{ path: 'a' }, { path: 'b' }, {}] }
  pedal.tree.set(`4718 ${mix}`, long)
  same(await client.node('engine', mix), { properties: long.properties, children: ['a', 'b'] }, 'compressed reply')
  pedal.tree.set('4792 /version/version/value', '1.2.3')
  const [a, b] = await Promise.all([client.get('system', '/version/version/value'), client.node('engine', mix)])
  expect(a === '1.2.3' && b.children.length === 2, 'replies matched to their questions')
  await fails(client.node('system', '/version/version/value'), 'unexpected', 'not a node')
  await client.set('engine', mix + '/normalized_value', 0.3)
  same(pedal.log.at(-1), `set 4718 ${mix}/normalized_value 0.3`, 'a value is written')
  await client.set('panel', '/panel/emperor_state/bypassed', false)
  same(pedal.log.at(-1), 'set 4715 /panel/emperor_state/bypassed false', 'false is written')
  const before = pedal.log.length
  await fails(client.set('system', '/software/system/reboot', true), 'forbidden', 'reboot')
  await fails(client.set('engine', mix + '/normalized_value', NaN), 'forbidden', 'a value that is no number')
  same(pedal.log.length, before, 'forbidden commands are not sent')
  await client.disconnect()
  expect(pedal.disconnected, 'says goodbye')
  await settle()
  await fails(client.get('engine', mix), 'disconnected', 'after disconnecting')
}

async function presetWrites() {
  const { pedal, client } = await connected()
  for (const work of [() => client.savePreset(factory, 'd'), () => client.renamePreset(factory, 'x'), () => client.deletePreset(factory), () => client.deletePreset('missing'), () => client.deletePreset(''), () => client.renamePreset(user, '../x'), () => client.savePresetAs('.x', 'd')]) await work().then(() => expect(false, `refused ${work}`), e => expect(e instanceof OxError && (e.kind === 'forbidden' || e.kind === 'unexpected'), `refused ${work}`))
  expect(!pedal.log.some(l => l.startsWith('post')), 'factory presets are never written')
  pedal.tree.set(`4718 ${presets}/save_as`, { uid: 'new' })
  same(await client.savePresetAs('Mine', 'd'), 'new', 'the new preset')
  same(pedal.log.at(-1), `post 4718 ${presets}/save_as {"session_uid":"d","name":"Mine","path":"/root"}`, 'save as')
  await client.deletePreset(user)
  same(pedal.log.at(-1), `post 4718 ${presets}/delete {"uid":"${user}"}`, 'delete')
  const posts = () => pedal.log.filter(l => l.startsWith('post')).length
  let n = posts()
  pedal.faults.push('device.database_error')
  await client.loadPreset(user, 'd')
  same(posts() - n, 2, 'loading is retried')
  n = posts()
  pedal.faults.push('', 'device.database_error') // the first one is for the reading before it
  await fails(client.renamePreset(user, 'x'), 'pedal', 'renaming fails')
  same(posts() - n, 1, 'renaming is not retried')
}

async function faults() {
  const { pedal, client } = await connected(), said: string[] = []
  client.onLog = t => said.push(t)
  pedal.tree.set(`4718 ${mix}`, { properties: { v: 1 } })
  pedal.faults.push('device.database_error', 'device.database_error')
  same((await client.node('engine', mix)).properties, { v: 1 }, 'passing error')
  same(said.length, 3, 'retries are logged')
  pedal.faults.push('forgotten')
  same((await client.node('engine', mix)).properties, { v: 1 }, 'a path the pedal forgot is registered again')
  pedal.faults.push('uasrv.invalid_value')
  await fails(client.get('engine', mix), 'pedal', 'real error')
  pedal.faults.push('lost')
  same((await client.node('engine', mix)).properties, { v: 1 }, 'a lost answer is asked for again')
  const waiting = client.get('engine', mix)
  pedal.faults.push('lost')
  await pedal.close()
  await fails(waiting, 'disconnected', 'unplugged while waiting')
}

async function silence() {
  const { pedal, client } = await connected(), n = () => pedal.log.length
  pedal.faults.push('lost', 'lost')
  await fails(client.get('engine', mix), 'timeout', 'no answer')
  same(n(), 2, 'asked twice')
}

async function noHandshake() {
  const pedal = new FakePedal()
  pedal.silent = true
  await fails(new OxClient(pedal, id).connect(), 'timeout', 'no handshake')
  expect(pedal.closed, 'the port is closed after a failed connection')
}

async function lostPost() {
  const { pedal, client } = await connected()
  pedal.faults.push('', 'lost')
  await fails(client.deletePreset(user), 'timeout', 'no answer to a delete')
  same(pedal.log.filter(l => l.startsWith('post')).length, 1, 'a delete is not repeated')
}

async function notifications() {
  const { pedal, client, changes } = await connected()
  await client.subscribe('engine', device, true)
  const known = pedal.number(4718, device), other = pedal.number(4715, '/panel/emperor_state/bypassed')
  pedal.send(id, { pathID: known, json: '{"a":1}' })
  pedal.send(id, { pathID: other, json: 'true' })
  pedal.send(id, { pathID: other, json: 'false' })
  await settle()
  same(changes, [[4718, device, { a: 1 }], [4715, '/panel/emperor_state/bypassed', true], [4715, '/panel/emperor_state/bypassed', false]], 'changes, also of paths the pedal numbered')
  changes.length = 0
  pedal.send(id, { pathID: known, json: JSON.stringify({ data: [7, 'x'.repeat(200)], string: ['a', 'b', 'c'], name: [0, 1, 2], parent: [0, 0, 0], path: [1, 2] }) }) // compressed, so slower to read
  pedal.send(id, { pathID: known, json: '1' })
  await settle()
  same(changes.map(c => c[1]), ['/a/b', '/a/c', device], 'changes keep their order')
  changes.length = 0
  pedal.send('someone:else', { pathID: known, json: '2' })
  pedal.raw(Uint8Array.of(0, 9, 9, 9, 0))
  await settle()
  same([changes.length, client.foreignFrames, client.damagedFrames], [0, 1, 1], 'foreign and damaged frames')
}

function readings() {
  same(['1.16 s', '420 ms', ' 11 ms', '74.3 ms', '1/4', 'OFF', ''].map(milliseconds), [1160, 420, 11, 74.3, 0, 0, 0], 'times')
  same(['4.00 k', '20.0 Hz', '-8.0 dB', '20.0 k', 'OFF', undefined].map(amount), [4000, 20, -8, 20000, undefined, undefined], 'numbers')
}

/** Against what a real pedal read. */
function typedValues() {
  const data = JSON.parse(readFileSync(new URL('measured.json', import.meta.url), 'utf8')) as { points: Record<string, [number, string][]>, typed: [string, string, string, number | null][] }
  const control = (text: string, options: string[] = []) => ({ path: '', name: '', normalized: 0, text, options })
  for (const [key, points] of Object.entries(data.points)) for (const [x, text] of points) {
    if (key.endsWith('reverb_time')) continue
    const m = text.match(/^(-?\d+(?:\.(\d+))?) ?(k|s|L)?/)
    if (!m) continue // OFF, INF
    const unit = m[3] === 'k' || m[3] === 's' ? 1000 : /AUX.*(pan|balance)/.test(key) ? 100 : 1, value = Number(m[1]) * unit * (m[3] === 'L' ? -1 : 1), step = Math.max(10 ** -(m[2]?.length ?? 0), 1e-3) * unit
    expect(Math.abs(readingAt(key, x)! - value) <= step * 0.76, `${key} at ${x} reads ${text}, not ${readingAt(key, x)}`)
    const back = typed(key, control(text), unit === 100 ? String(value) : text)
    expect(back !== undefined && Math.abs(readingAt(key, back)! - value) <= step * 0.76, `${key}: ${text} typed gives ${back}`)
  }
  for (const [key, shows, text, wanted] of data.typed) {
    const x = typed(key, control(shows), text)
    expect(wanted === null ? x === undefined : x !== undefined && x >= 0 && x <= 1 && Math.abs(readingAt(key, x)! - wanted) <= Math.abs(wanted) * 1e-6 + 1e-6, `${key}, “${text}” typed: ${x}, ${x === undefined ? '' : readingAt(key, x)}`)
  }
  const recirc = 'MASTER/effect_2/recirc', ends = ['inf', '-INF', '120 s', '0'].map(t => typed(recirc, control('1.8 s'), t))
  expect(ends[0] === 1 && ends[1] === 0 && ends[2]! < 1 && ends[3] === 0.5, `endless repeats only by name: ${ends}`)
  const decay = (t: string) => typed('MASTER/effect_3/reverb_time', control('2.0 s', ['0.5 s', '0.8 s', '0.8 s', '0.8 s', '1.0 s']), t)
  same([decay('0.8'), decay('0.95 s'), decay('9'), decay('850 ms'), decay('-1'), decay('abc')], [0.5, 1, 1, 0.5, undefined, undefined], 'the nearest step')
}

/** Preset files, which come from other people. The Mac app reads the same cases. */
function presetFiles() {
  const data = JSON.parse(readFileSync(new URL('files.json', import.meta.url), 'utf8')) as { here: Record<string, number>, written: string, cases: [string, string, string, number][] }
  const control = (options: number, normalized = 0, text = '') => ({ path: '', name: '', normalized, text, options: Array.from({ length: options }, (_, i) => String(i)) })
  const here = Object.fromEntries(Object.entries(data.here).map(([k, n]) => [k, control(n)])), read = (text: string) => { try { return readFile(text, here) } catch (e) { return (e as Error).message } }
  for (const [what, text, refused, skipped] of data.cases) {
    const got = read(text)
    if (refused) expect(typeof got === 'string' && got.includes(refused), `file, ${what}: ${JSON.stringify(got)}`)
    else expect(typeof got === 'object' && got.skipped === skipped && Object.keys(got.controls).every(k => k in data.here && k !== 'MASTER/out/mute'), `file, ${what}: ${JSON.stringify(got)}`)
  }
  expect(String(read(data.written + ' '.repeat(longestFile))).includes("isn't an OX Stomp preset"), 'a huge file')
  const good = JSON.parse(data.written) as { name: string, controls: Record<string, [number, string]> }, controls = Object.fromEntries(Object.entries(good.controls).map(([k, [at, text]]) => [k, control(data.here[k]!, at, text)]))
  same(writeFile({ name: good.name, cab: 14, mics: [2, 5], controls: Object.fromEntries(Object.entries(good.controls).map(([k, v]) => [k, v[0]])) }, controls, '2.0.2'), data.written, 'the file as written')
  const got = read(data.written); same(typeof got === 'object' && [got.name, got.cab, got.mics, got.controls['MASTER/effect_2/mode']], ['Ñandú - "2"', 14, [2, 5], 0.75], 'and read back')
  same([agrees(control(5, 0.75), 0.7501), agrees(control(5, 0.75), 0.5), agrees(control(0, 0.5), 0.50005), agrees(control(0, 0.5), 0.501)], [true, false, true, false], 'where a control stands')
  same(inOrder(['a/link', 'a/time', 'a/mode', 'a/pan_link', 'a/sync']), { links: ['a/link', 'a/pan_link'], rest: ['a/mode', 'a/sync', 'a/time'] }, 'the order of writing')
  const neutral = (data as unknown as { neutral: Record<string, number> }).neutral, everything = Object.fromEntries(Object.keys(neutral).map(k => [k, 1]))
  same(newSound(everything), neutral, 'a new preset'); same(Object.keys(newSound(here)).sort(), ['AUX 1/out/gain', 'AUX 1/out/pan', 'MASTER/effect_2/mix', 'MASTER/effect_2/mode'], 'a new preset only has what the pedal has')
  const reads = Object.entries({ 'AUX 1/out/gain': 0, 'MASTER/out/gain': 0, 'AUX 3/effect_0/room_balance': 0, 'AUX 2/out/pan': 0, 'MASTER/effect_0/lf_freq': 120, 'MASTER/effect_0/lmf_freq': 400, 'MASTER/effect_0/mf_freq': 1000, 'MASTER/effect_0/hmf_freq': 4000, 'MASTER/effect_0/hf_freq': 7000, 'MASTER/effect_0/mf_gain': 0, 'AUX 4/effect_1/hf_gain': 0,
    'MASTER/effect_2/delay_a': 420, 'MASTER/effect_2/mix': 15, 'MASTER/effect_2/level': 0, 'MASTER/effect_3/mix': 15, 'MASTER/effect_3/bass': 0, 'MASTER/effect_3/treble': 0, 'MASTER/effect_3/pre_delay': 0 }).filter(([k, v]) => !(Math.abs(readingAt(k, neutral[k]!)! - v) <= v * 0.01 + 0.002)).map(([k]) => `${k} ${readingAt(k, neutral[k]!)}`)
  same(reads, [], 'what a new preset reads'); same(Object.entries(neutral).filter(([k, v]) => v !== 0 && /(master_enable|\/power|\/mute|\/meter|wet_solo|sync|[hl]c_enable)$/.test(k)).map(([k]) => k), [], 'with everything off')
  same(['A/B: "x"?', '..', 'Solo.', 'Ñandú 2'].map(fileName), ['A-B- -x--.oxstomp', 'Preset.oxstomp', 'Solo.oxstomp', 'Ñandú 2.oxstomp'], 'names of files')
}

function equalizer() {
  const near = (a: number, b: number, by: number) => Math.abs(a - b) <= Math.abs(b) * by + 1e-9
  // Position and frequency of every band, as recorded from the pedal.
  for (const [b, x, f] of [['lf', 0.598, 120], ['lmf', 0.865, 400], ['mf', 0.537, 900], ['hmf', 0.5, 4020], ['hf', 0.301, 4000]] as [Band, number, number][]) {
    expect(near(freqAt(b, x), f, 0.005), `${b} at ${x} is ${freqAt(b, x)}, not ${f}`)
    expect(near(freqPosition(b, freqAt(b, x)), x, 1e-9), `${b} there and back`)
  }
  expect(near(qAt(0.5), 2, 1e-9) && gainAt(0.5) === 0 && gainPosition(gainAt(0.3)) === 0.3, 'Q and gain')
  expect(near(response({ freq: 1000, gain: 6, q: 2, shelf: 0 }, 1000), 6, 1e-6), 'a bell reaches its gain')
  expect(near(response({ freq: 100, gain: 6, q: 1, shelf: -1 }, 1), 6, 0.01) && Math.abs(response({ freq: 100, gain: 6, q: 1, shelf: -1 }, 10000)) < 0.01, 'low shelf')
  expect(near(response({ freq: 4000, gain: -6, q: 1, shelf: 1 }, 400000), -6, 0.01) && Math.abs(response({ freq: 4000, gain: -6, q: 1, shelf: 1 }, 40)) < 0.01, 'high shelf')
  expect(near(graph.freq(graph.x(440, 800), 800), 440, 1e-9) && near(graph.gain(graph.y(-7, 200), 200), -7, 1e-9), 'the graph, there and back')
}

/** The same cases as Updates.selfCheck() in the Mac app. */
function updates() {
  for (const [a, b, newer] of [['1.3.1', '1.3.0', true], ['1.10.0', '1.9.9', true], ['2.0.0', '1.99.99', true], ['v1.4.0', '1.3.0', true], ['1.3.0', '1.3.0', false], ['1.2.9', '1.3.0', false], ['1.9.0', '1.10.0', false],
    ['1.4', '1.3.0', false], ['1.4.0-beta', '1.3.0', false], ['1..4', '1.3.0', false], ['', '1.3.0', false]] as const) same(isNewer(a, b), newer, `“${a}” over ${b}`)
  for (const [text, version] of [['{"tag_name":"v1.4.0","html_url":"https://example.com"}', '1.4.0'], ['{"tag_name":"solo"}', undefined], ['{"tag_name":4}', undefined], ['{"message":"Not Found"}', undefined], ['[]', undefined], ['null', undefined], ['<html>', undefined]] as const) same(versionIn(text), version, `GitHub's answer ${text}`)
}

updates(); framing(); messages(); policy(); readings(); typedValues(); presetFiles(); equalizer()
await Promise.all([retries(), conversation(), presetWrites(), faults(), silence(), lostPost(), noHandshake(), notifications()])
console.log(bad.length ? `offline FAILED (${bad.length} of ${count}):\n  ${bad.join('\n  ')}` : `offline: OK (${count} checks)`)
process.exit(bad.length ? 1 : 0)
