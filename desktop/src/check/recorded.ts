import { Action } from '../kit/message.ts'
import { Service, presets } from '../kit/policy.ts'
import { FakePedal } from './fakepedal.ts'

type Node = Record<string, unknown>
const panel = '/panel/emperor_state', folder = presets + '/presets/'
/** What the cabinet and microphones chosen on the panel move, by channel name. */
const followers: Record<string, [string, string][]> = {
  current_cab_selection: [['AUX 1', 'cab'], ['AUX 2', 'cab'], ['AUX 3', 'cabinet'], ['AUX 4', 'cabinet']],
  current_mic1_selection: [['AUX 1', 'mic']], current_mic2_selection: [['AUX 2', 'mic']],
}

/** A pedal made from research/nodes.json, for looking at the interface. Values can be changed; their texts can't be worked out, except for lists. */
export class RecordedPedal extends FakePedal {
  private readonly nodes: Record<string, Node>
  private readonly children = new Map<string, Set<string>>()
  private readonly device: string
  private readonly panel: Record<string, unknown>

  constructor(nodes: Record<string, Node>) {
    super()
    this.piece = 4096
    this.nodes = nodes
    this.device = Object.keys(nodes).find(p => nodes[p]!.type === 'device')!
    for (const path of Object.keys(nodes)) for (let p = path; p;) {
      const cut = p.lastIndexOf('/'), parent = p.slice(0, cut)
      if (!this.children.has(parent)) this.children.set(parent, new Set())
      this.children.get(parent)!.add(p.slice(cut + 1))
      p = parent
    }
    const active = String(nodes[this.device]!.preset_uid), all = [...this.children.get(folder.slice(0, -1)) ?? []].filter(id => id !== active)
    this.panel = { bypassed: false, right_footswitch_mode: 5, current_rig_index: 0, rig_A_index: 3, rig_B_index: 1, rig_C_index: 2, rig_D_index: 3 }
    ;[active, ...all].slice(0, 6).forEach((id, i) => { this.panel[`rig_uid_${i + 1}`] = id })
    this.put(this.pathOf('MASTER', 'mute', 'outputs/main'), 0) // it was recorded in bypass
    for (const [name, [first]] of Object.entries(followers)) {
      const c = this.control(...first!), n = (c?.string_values as string[] | undefined)?.length ?? 1
      this.panel[name] = Math.round(Number(c?.normalized_value ?? 0) * (n - 1))
    }
  }

  private pathOf(channel: string, control: string, slot = 'effects/effect_0') {
    const base = Object.keys(this.nodes).find(p => p.startsWith(this.device + '/buses/') && p.split('/').length === 5 && this.nodes[p]!.name === channel)
    return `${base}/${slot}/controls/${control}`
  }
  private control(channel: string, control: string): Node | undefined { return this.nodes[this.pathOf(channel, control)] }

  private put(path: string, value: number) {
    const c = this.nodes[path], options = c?.string_values
    if (!c) return
    c.normalized_value = Math.fround(value)
    if (Array.isArray(options) && options.length > 1) c.string_value = options[Math.round(value * (options.length - 1))]
  }

  /** The delay's times and pans can be linked: A takes B along, and B can't be moved by itself. */
  private turn(path: string, value: number) {
    const [, base, id] = path.match(/^(.*\/)([^/]+)$/)!, at = (name: string) => Number(this.nodes[base + name]?.normalized_value ?? 0)
    if ((id === 'delay_b' && at('link') === 1) || (id === 'pan_b' && at('pan_link') === 1)) return
    if (id === 'delay_a' && at('link') === 1) this.put(base + 'delay_b', at('delay_a') < 1e-4 ? value : Math.min(at('delay_b') * value / at('delay_a'), 1))
    if (id === 'pan_a' && at('pan_link') === 1) this.put(base + 'pan_b', 1 - value)
    this.put(path, value)
  }

  private made = 0
  /** Only the name changes: the recording doesn't have the sound of each preset. */
  private load(id: string) { Object.assign(this.nodes[this.device]!, { preset_uid: id, preset_name: this.nodes[folder + id]?.preset_name }) }

  protected override answer(action: number, port: number, path: string, body: unknown): unknown {
    if (action === Action.get) {
      if (port === Service.system) return 'demo'
      if (port === Service.panel) return this.panel[path.slice(panel.length + 1).replace(/\/value$/, '')]
      return { properties: this.nodes[path] ?? {}, children: [...this.children.get(path) ?? []].map(path => ({ path })) }
    }
    const news: string[] = []
    if (action === Action.set && port === Service.engine) this.turn(path.replace(/\/normalized_value$/, ''), body as number)
    else if (action === Action.set) {
      const name = path.slice(panel.length + 1)
      this.panel[name] = body
      if (name === 'bypassed') this.put(this.pathOf('MASTER', 'mute', 'outputs/main'), body ? 1 : 0)
      const current = `rig_uid_${Number(this.panel.current_rig_index) + 1}`
      if (name === current || (name === 'right_footswitch_mode' && Number(body) > 1)) { this.load(String(this.panel[current])); news.push(this.device + '/preset_uid') }
      for (const [channel, control] of followers[name] ?? []) {
        const p = this.pathOf(channel, control), n = (this.nodes[p]?.string_values as string[] | undefined)?.length ?? 2
        this.put(p, Number(body) / (n - 1)); news.push(p)
      }
    } else if (action === Action.post) {
      const { preset_uid, uid = preset_uid, name } = body as Record<string, string>, all = this.children.get(folder.slice(0, -1))!
      switch (path.slice(presets.length + 1)) {
        case 'load': this.load(uid!); news.push(this.device + '/preset_uid'); break
        case 'save_as': {
          const id = (++this.made).toString(16).padStart(32, 'b')
          this.nodes[folder + id] = { type: 'preset', preset_name: name, factory: false }
          all.add(id)
          this.load(id)
          return { uid: id }
        }
        case 'rename': this.nodes[folder + uid]!.preset_name = name; break
        case 'delete': delete this.nodes[folder + uid]; all.delete(uid!)
      }
    }
    const client = this.client
    setTimeout(() => { for (const p of news) this.send(client, { pathID: this.number(Service.engine, p), json: '0' }) }, 5)
    return {}
  }
}
