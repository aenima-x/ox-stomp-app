import { Action } from '../kit/message.ts'
import { Service, presets } from '../kit/policy.ts'
import { FakePedal } from './fakepedal.ts'

const panel = '/panel/emperor_state', device = '/devices/sim'
interface Sound { controls: Map<string, number>, cab: number, mics: number[] }
interface Stored { name: string, factory: boolean, sound: Sound }

const names = (what: string, n: number) => Array.from({ length: n }, (_, i) => `${what} ${i}`)
const cabs = names('cab', 22), mics = names('mic', 7), rooms = names('room', 6)
/** Channel -> slot -> controls. The ones with a list have options. */
const layout: Record<string, Record<string, Record<string, string[] | null>>> = {
  ...Object.fromEntries(['SLOT 1', 'SLOT 2'].map(n => [n, { effect_0: { input: null }, out: { gain: null, mute: ['OFF', 'ON'] } }])),
  ...Object.fromEntries(['AUX 1', 'AUX 2'].map(n => [n, { effect_0: { cab: cabs, mic: mics, axis: ['OFF', 'ON'] }, effect_1: { master_enable: ['OFF', 'ON'] }, out: { gain: null, mute: ['OFF', 'ON'], pan: null } }])),
  ...Object.fromEntries(['AUX 3', 'AUX 4'].map(n => [n, { effect_0: { cabinet: cabs, room_mic: rooms, room_balance: null }, effect_1: { master_enable: ['OFF', 'ON'] }, out: { gain: null, mute: ['OFF', 'ON'] } }])),
  MASTER: {
    effect_0: { master_enable: ['OFF', 'ON'], lf_gain: null }, effect_1: { meter: ['OFF', '+4', '+8', 'GR'], input: null },
    effect_2: { delay_a: null, delay_b: null, link: ['OFF', 'ON'], pan_a: null, pan_b: null, pan_link: ['OFF', 'ON'], mode: names('mode', 3), sync: ['OFF', 'ON'], recirc: null, rate: null, depth: null },
    effect_3: { mix: null, on: ['OFF', 'ON'] }, out: { gain: null, mute: ['OFF', 'ON'] },
  },
}
const channels = Object.keys(layout), kindOf = (channel: string) => channel.startsWith('SLOT') ? 'tracks' : 'buses'
const pathOf = (key: string) => { const [channel, slot, control] = key.split('/') as [string, string, string]; return `${device}/${kindOf(channel)}/id${channels.indexOf(channel)}/${slot === 'out' ? 'outputs/main' : 'effects/' + slot}/controls/${control}` }
const optionsOf = (key: string) => { const [c, s, n] = key.split('/') as [string, string, string]; return layout[c]![s]![n] ?? undefined }
const keys = channels.flatMap(c => Object.entries(layout[c]!).flatMap(([slot, controls]) => Object.keys(controls).map(n => `${c}/${slot}/${n}`)))
const keyOf = new Map(keys.map(k => [pathOf(k), k])), d = 'MASTER/effect_2/', outputs = ['MASTER/out/mute'] // and what the input sends to the others, as recorded; the app doesn't read that

/**
 * Behaves like the pedal where the app depends on it, as described in CLAUDE.md: bypass that mutes the outputs, sounds
 * that are saved with their mutes, linked times and pans, and changes announced to everyone but the client that wrote.
 * It says nothing about what the real one does beyond that.
 */
export class SimulatedPedal extends FakePedal {
  sound: Sound
  readonly stored = new Map<string, Stored>()
  readonly panel: Record<string, unknown> = { bypassed: false, right_footswitch_mode: 1, current_rig_index: 2, rig_A_index: 0, rig_B_index: 1, rig_C_index: 2, rig_D_index: 5 }
  active: string
  private activeName = ''
  private made = 0

  constructor() {
    super()
    this.piece = 4096
    const sound = (n: number): Sound => ({ controls: new Map(keys.map((k, i) => [k, Math.fround(k.endsWith('/mute') || optionsOf(k) ? 0 : ((i * 37 + n * 11) % 90 + 5) / 100)])), cab: n % 22, mics: [n % 6, (n + 2) % 6] })
    for (let n = 0; n < 12; n++) this.stored.set((n + 1).toString(16).padStart(32, 'a'), { name: `0000${n + 10}_Factory ${n}_cab${n % 22}_mic${n % 6}_mic${(n + 2) % 6}`, factory: n !== 10, sound: sound(n) })
    const ids = [...this.stored.keys()]
    ids.slice(0, 6).forEach((id, i) => { this.panel[`rig_uid_${i + 1}`] = id })
    this.panel.rig_sets = JSON.stringify({ banks: [{ name: 'Rock', slots: ids.slice(0, 8).map(id => ({ preset_uid: id, preset_name: this.stored.get(id)!.name })) }] })
    this.sound = sound(0)
    this.active = ''
    this.load(ids[2]!)
  }

  /** The channels that reach the output. */
  get heard() { return channels.filter(c => c.startsWith('AUX') && [c, 'MASTER'].every(m => this.sound.controls.get(m + '/out/mute') === 0)) }

  value(key: string) { return this.sound.controls.get(key)! }
  text(key: string): string {
    const v = this.value(key), options = optionsOf(key)
    if (key === d + 'depth' && this.value(d + 'rate') === 0) return '--'
    return options ? options[Math.round(v * (options.length - 1))]! : (v * 100).toFixed(2) + ' %'
  }

  private readonly later: string[] = []
  /** The real one saves the values of a moment before, although it already reads the new ones. */
  private readonly late = new Map<string, { was: number, at: number }>()
  private change(key: string, value: number, announce = true) {
    if (this.value(key) === Math.fround(value)) return
    this.late.set(key, { was: this.value(key), at: performance.now() })
    this.sound.controls.set(key, Math.fround(value))
    if (announce) this.later.push(`4718 ${pathOf(key)}/normalized_value`)
  }

  private follow() { // the cabinet and the microphones belong to the panel, and the effects follow it
    const { cab, mics: [a, b] } = this.sound
    for (const k of ['AUX 1/effect_0/cab', 'AUX 2/effect_0/cab', 'AUX 3/effect_0/cabinet', 'AUX 4/effect_0/cabinet']) this.change(k, cab / 21)
    this.change('AUX 1/effect_0/mic', a! / 6); this.change('AUX 2/effect_0/mic', b! / 6)
  }

  /** Someone turns a knob on the pedal before the app connects. */
  edit(property: string, value: unknown) { this.set(Service.panel, `${panel}/${property}`, value); this.later.length = 0 }

  private load(id: string) {
    const p = this.stored.get(id)
    if (!p) return
    for (const [k, v] of p.sound.controls) this.change(k, v) // its mutes too, even in bypass
    this.sound.cab = p.sound.cab; this.sound.mics = [...p.sound.mics]
    this.follow()
    this.active = id; this.activeName = p.name
    this.later.push(`4718 ${device}/preset_uid`, `4715 ${panel}/current_cab_selection/value`)
  }

  private set(port: number, path: string, body: unknown) {
    if (port === Service.engine) {
      const key = keyOf.get(path.replace(/\/normalized_value$/, ''))!, v = body as number, a = this.value(d + 'delay_a'), b = this.value(d + 'delay_b'), linked = this.value(d + 'link') === 1, mirrored = this.value(d + 'pan_link') === 1
      if ((key === d + 'delay_b' && linked) || (key === d + 'pan_b' && mirrored)) return
      this.change(key, v, false)
      if (key === d + 'delay_a' && linked) this.change(d + 'delay_b', a < 1e-4 ? v : Math.min(b * v / a, 1), false)
      if ((key === d + 'pan_a' && mirrored) || (key === d + 'pan_link' && v === 1)) this.change(d + 'pan_b', 1 - this.value(d + 'pan_a'), false)
      return
    }
    const name = path.slice(panel.length + 1)
    if (name === 'current_cab_selection') { this.sound.cab = body as number; this.follow(); return }
    if (/^current_mic[12]_selection$/.test(name)) { this.sound.mics[Number(name[11]) - 1] = body as number; this.follow(); return }
    if (this.panel[name] === body && name === 'bypassed') return
    this.panel[name] = body
    if (name === 'right_footswitch_mode' && body as number > 1) this.load(this.panel[`rig_uid_${this.panel.current_rig_index as number + 1}`] as string)
    if (name === 'bypassed') for (const k of outputs) this.change(k, body ? 1 : 0)
    if (name === `rig_uid_${this.panel.current_rig_index as number + 1}`) this.load(body as string)
  }

  private post(path: string, body: Record<string, string>): unknown {
    const settled = (k: string, v: number) => { const l = this.late.get(k); return l && performance.now() - l.at < 90 ? l.was : v }
    const copy = (s: Sound): Sound => ({ controls: new Map([...s.controls].map(([k, v]) => [k, settled(k, v)])), cab: s.cab, mics: [...s.mics] }), p = this.stored.get(body.preset_uid ?? body.uid ?? '')
    switch (path.slice(presets.length + 1)) {
      case 'load': this.load(body.preset_uid!); return {}
      case 'save': p!.sound = copy(this.sound); return {}
      case 'save_as': {
        const uid = (++this.made).toString(16).padStart(32, 'b'), taken = [...this.stored.values()].some(s => s.name === body.name)
        this.stored.set(uid, { name: body.name! + (taken ? '_1' : ''), factory: false, sound: copy(this.sound) })
        this.active = uid; this.activeName = this.stored.get(uid)!.name
        return { uid }
      }
      case 'rename': p!.name = body.name!; return {} // the active one keeps showing its old name until it's loaded again
      case 'delete': this.stored.delete(body.uid!); return {}
    }
  }

  private get(port: number, path: string): unknown {
    const node = (properties: object, children: Iterable<string> = []) => ({ properties, children: Array.from(children, path => ({ path })) })
    if (port === Service.system) return '9.9.9-sim'
    if (port === Service.panel) {
      const name = path.slice(panel.length + 1).replace(/\/value$/, '')
      return { ...this.panel, current_cab_selection: this.sound.cab, current_mic1_selection: this.sound.mics[0], current_mic2_selection: this.sound.mics[1] }[name]
    }
    const key = keyOf.get(path)
    if (key) return node({ name: key.split('/')[2], normalized_value: this.value(key), string_value: this.text(key) + ' ', ...optionsOf(key) && { string_values: optionsOf(key) } })
    if (path === '/devices') return node({}, ['sim'])
    if (path === device) return node({ preset_uid: this.active, preset_name: this.activeName })
    if (path === presets) return node({ user_root: '/user' })
    if (path === presets + '/presets') return node({}, this.stored.keys())
    if (path.startsWith(presets + '/presets/')) { const p = this.stored.get(path.slice(presets.length + 9)); return p && node({ preset_name: p.name, factory: p.factory }) }
    const [, , , kind, id, , slot] = path.split('/')
    if (!id) return node({}, channels.filter(c => kindOf(c) === kind).map(c => `id${channels.indexOf(c)}`))
    const channel = channels[Number(id.slice(2))]!
    return slot ? node({}, Object.keys(layout[channel]![slot === 'main' ? 'out' : slot] ?? {})) : node({ name: channel })
  }

  protected override answer(action: number, port: number, path: string, body: unknown): unknown {
    if (action === Action.get) return this.get(port, path)
    const reply = action === Action.set ? this.set(port, path, body) : action === Action.post ? this.post(path, body as Record<string, string>) : null
    const client = this.client, news = this.later.splice(0)
    setTimeout(() => { for (const n of news) { const [port, path] = n.split(' ') as [string, string]; this.send(client, { pathID: this.number(Number(port), path), json: '0' }) } }, 5)
    return reply ?? {}
  }
}
