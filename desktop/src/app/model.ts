import { OxClient, type Port } from '../kit/client.ts'
import { OxError } from '../kit/errors.ts'
import { isRecord } from '../kit/message.ts'
import { presets as presetRoot } from '../kit/policy.ts'
import { agrees, inFile, inOrder, readFile, writeFile, type Sound } from './file.ts'
import { newName, newSound } from './new.ts'
import { activeUserPreset, assignLosesEdits, codesOf, cleanName, indexOf, isOn, isTaken, isMuted, knobBank, makePreset, muteKeys, muteOf, numberOf, readControl, soloChannels, storedName, tidyName, userBank, type Bank, type Control, type Preset } from './controls.ts'

export interface State {
  status: 'searching' | 'loading' | 'connected' | 'failed'
  /** Why it failed. */
  problem: string
  /** By "<channel>/<effect_n or out>/<control>", such as "MASTER/effect_3/mix". */
  controls: Record<string, Control>
  bypassed: boolean
  cab: number
  mics: [number, number]
  banks: Bank[]
  currentPreset: string
  currentPresetName: string
  firmware: string
  footswitchMode: number
  /** Position on the RIG knob (from 0) of rigs A, B, C and D, and what the six positions hold. */
  rigSlots: number[]
  rigKnob: Preset[]
  /** The position the pedal is on (from 0). */
  rigPosition: number
  /** True once something has changed since the preset was loaded or saved. */
  edited: boolean
  saving: boolean
  /** The name in the file the current sound came from, until it's saved or another preset is loaded. */
  imported: string
  /** It came from New Preset instead of a file. */
  isNew: boolean
  /** The only channels heard, if there are any. The pedal's own solo can't do it, so the app mutes the others. */
  solo: string[]
  /** The channels the user had muted, while there is a solo. */
  ownMutes: string[]
  notice: string
}

const start: State = {
  status: 'searching', problem: '', controls: {}, bypassed: true, cab: 0, mics: [0, 0], banks: [], currentPreset: '', currentPresetName: '', firmware: '',
  footswitchMode: 0, rigSlots: [], rigKnob: [], rigPosition: 0, edited: false, saving: false, imported: '', isNew: false, solo: [], ownMutes: [], notice: '',
}

const panel = '/panel/emperor_state', presetFolder = presetRoot + '/presets', delay = 'MASTER/effect_2/'
export const panA = delay + 'pan_a', panB = delay + 'pan_b', panLink = delay + 'pan_link', timeA = delay + 'delay_a', timeB = delay + 'delay_b', timeLink = delay + 'link'
export const compressorSwitch = 'MASTER/effect_1/meter', outputMute = 'MASTER/out/mute'

/**
 * Controls of the delay that the pedal changes by itself after another one is written. It doesn't announce that
 * to the client that wrote, so they are read back. Each mode has its own longest time, and linked times move together.
 */
const followers: Record<string, string[]> = {
  [panLink]: [panA, panB], [panA]: [panA, panB], [timeLink]: [timeA, timeB], [timeA]: [timeA, timeB], [timeB]: [timeA, timeB],
  [delay + 'mode']: [timeA, timeB, delay + 'recirc', delay + 'rate', delay + 'depth'], [delay + 'sync']: [timeA, timeB, delay + 'rate'],
  [delay + 'rate']: [delay + 'depth'], // with the rate off, the depth reads "--"
}

/** Which effect slots matter, by the pedal's own channel names. */
const wanted: Record<string, number> = { 'SLOT 1': 1, 'SLOT 2': 1, 'AUX 1': 2, 'AUX 2': 2, 'AUX 3': 2, 'AUX 4': 2, MASTER: 4 }

export const sleep = (ms: number) => new Promise<void>(done => setTimeout(done, ms))
const text = (v: unknown) => typeof v === 'string' ? v : ''

export interface Setup {
  clientID: string
  /** Opens the pedal's port, or gives undefined when it isn't plugged in. */
  open(): Promise<Port | undefined>
  /** For the log file: what the pedal refused and the warnings shown. */
  log?(text: string): void
}

/** The single source of truth. The interface only reads `state` and calls these methods. */
export class Model {
  state: State = start
  /** Called once after any number of changes made together. */
  onUpdate?: () => void
  /** Every warning shown so far, also the ones already dismissed. */
  readonly notices: string[] = []
  client?: OxClient

  private readonly setup: Setup
  private device = ''
  /** When the sound was last loaded or saved. What changes in the next moment isn't an edit. */
  private settledAt = -Infinity
  private known = new Map<string, Preset>()
  private knobRead = 0
  /** Every preset on the pedal, by id. */
  private catalog = new Map<string, Preset>()
  private keyByPath = new Map<string, string>()
  private editing = new Set<string>()
  private dirty = new Set<string>()
  private panelDirty = false
  private presetDirty = false
  private knobDirty = false
  private refreshing = false
  private outbox = new Map<string, number>()
  private sending = false
  private updating = false
  private panelWrites = 0
  private muteWrites = 0
  private stopped = false

  constructor(setup: Setup) { this.setup = setup }

  private update(patch: Partial<State>) {
    if (patch.notice) { this.notices.push(patch.notice); this.setup.log?.(`shown: ${patch.notice}`) }
    this.state = { ...this.state, ...patch }
    if (this.updating) return
    this.updating = true
    queueMicrotask(() => { this.updating = false; this.onUpdate?.() })
  }

  // Connection

  /** Looks for the pedal until `stop`, and reconnects after unplugging. */
  async run(): Promise<void> {
    while (!this.stopped) {
      if (!this.client) await this.connect()
      await sleep(this.client ? 1000 : 1500)
    }
  }

  /**
   * Waits for a preset being saved: leaving halfway could leave the pedal out of bypass.
   * A solo ends here, or the other channels would stay muted.
   */
  async stop(): Promise<void> {
    this.stopped = true
    for (let i = 0; i < 250 && this.state.saving; i++) await sleep(20)
    const c = this.client
    this.client = undefined
    if (c) await this.endSolo(c).catch(() => {}) // unplugged
    await c?.disconnect()
  }

  private async connect(): Promise<void> {
    let c: OxClient | undefined
    try {
      const port = await this.setup.open()
      if (!port) { if (this.state.status !== 'searching') this.update({ status: 'searching' }); return }
      c = new OxClient(port, this.setup.clientID)
      if (this.stopped) { await c.close(); return }
      this.client = c
      this.update({ status: 'loading' })
      c.onLog = this.setup.log
      c.onChange = (port, path) => this.announced(port, path)
      c.onDisconnect = () => this.lost(c!)
      await c.connect()
      await this.loadAll(c)
      if (c === this.client) { this.checkSolo(); this.update({ status: 'connected', problem: '', notice: '' }) }
    } catch (e) {
      if (c && c === this.client) this.client = undefined
      await c?.close()
      if (this.stopped) return
      this.update({ status: 'failed', problem: messageOf(e) })
      await sleep(500)
    }
  }

  private lost(c: OxClient) {
    if (c !== this.client) return
    this.client = undefined
    this.keyByPath.clear(); this.dirty.clear(); this.outbox.clear(); this.editing.clear()
    this.update({ controls: {}, status: 'searching' })
  }

  private async loadAll(c: OxClient): Promise<void> {
    const firmware = text(await c.get('system', '/version/version/value').catch(() => '')).split('-')[0]!
    const device = (await c.node('engine', '/devices')).children[0]
    if (!device) throw new OxError('unexpected', 'no device')
    this.device = device
    const root = '/devices/' + device, controls: Record<string, Control> = {}
    await c.subscribe('engine', root, true)
    await c.subscribe('panel', panel, true)
    for (const kind of ['tracks', 'buses']) for (const channel of (await c.node('engine', `${root}/${kind}`)).children) {
      const base = `${root}/${kind}/${channel}`, name = text((await c.node('engine', base)).properties.name)
      const folders = Array.from({ length: wanted[name] ?? 0 }, (_, n) => [`effect_${n}`, `${base}/effects/effect_${n}/controls`] as const)
      if (!folders.length) continue
      for (const [label, folder] of [...folders, ['out', `${base}/outputs/main/controls`] as const]) for (const child of (await c.node('engine', folder)).children) {
        const path = `${folder}/${child}`, key = `${name}/${label}/${child}`, control = readControl(path, (await c.node('engine', path)).properties)
        if (control) { controls[key] = control; this.keyByPath.set(path, key) }
      }
    }
    this.update({ firmware, controls })
    await this.refreshPanel(c)
    await this.refreshPreset(c)
    await this.loadPresets(c)
  }

  private async loadPresets(c: OxClient): Promise<void> {
    const sets = await c.get('panel', panel + '/rig_sets/value'), parsed: unknown = typeof sets === 'string' ? JSON.parse(sets) : undefined
    const list = (v: unknown) => Array.isArray(v) ? v.filter(isRecord) : []
    const factory: Bank[] = list(isRecord(parsed) ? parsed.banks : undefined).map(b => ({
      id: text(b.name),
      presets: list(b.slots).flatMap(s => typeof s.preset_uid === 'string' && typeof s.preset_name === 'string' ? [makePreset(s.preset_uid, s.preset_name)] : []),
    }))
    const catalog = new Map<string, Preset>()
    for (const p of factory.flatMap(b => b.presets)) if (!catalog.has(p.id)) catalog.set(p.id, p)
    const others: Preset[] = []
    for (const uid of (await c.node('engine', presetFolder)).children) {
      if (catalog.has(uid)) continue
      const p = this.known.get(uid) ?? await this.readPreset(c, uid)
      if (p) { this.known.set(uid, p); others.push(p) }
    }
    others.sort((a, b) => a.title.localeCompare(b.title, undefined, { numeric: true }))
    for (const p of others) catalog.set(p.id, p)
    this.catalog = catalog
    const more = [{ id: userBank, presets: others.filter(p => p.isUser) }, { id: 'Other Presets', presets: others.filter(p => !p.isUser) }]
    this.update({ banks: [{ id: knobBank, presets: this.state.rigKnob }, ...more.filter(b => b.presets.length), ...factory] })
    await this.refreshKnob(c)
  }

  private async readPreset(c: OxClient, uid: string): Promise<Preset | undefined> {
    const p = (await c.node('engine', `${presetFolder}/${uid}`)).properties
    return typeof p.preset_name === 'string' ? makePreset(uid, p.preset_name, p.factory === false) : undefined
  }

  /** What the six positions of the RIG knob hold right now. */
  private async refreshKnob(c: OxClient): Promise<void> {
    const mine = ++this.knobRead, all: Preset[] = []
    for (let i = 1; i <= 6; i++) {
      const uid = text(await c.get('panel', `${panel}/rig_uid_${i}/value`))
      if (uid && !this.catalog.has(uid)) { // made elsewhere since
        const p = await this.readPreset(c, uid).catch(() => undefined)
        if (p) this.catalog.set(uid, p)
      }
      all.push(this.catalog.get(uid) ?? { id: '', title: '–', rawName: '–', isUser: false })
    }
    if (mine !== this.knobRead) return // a later reading has newer values
    this.update({ rigKnob: all, banks: this.state.banks.map(b => b.id === knobBank ? { ...b, presets: all } : b) })
  }

  // Changes coming from the pedal

  /** The pedal says that something changed. It only marks it: `refresh` reads the values. */
  announced(_port: number, path: string) {
    if (path.startsWith(panel)) { this.panelDirty = true; if (path.includes('/rig_uid_')) this.knobDirty = true }
    else if (path.startsWith(`/devices/${this.device}/preset_`)) this.presetDirty = true
    else {
      const key = this.keyByPath.get(path.match(/^\/devices\/.*?\/controls\/[^/]+/)?.[0] ?? '')
      if (key) this.dirty.add(key)
    }
    this.readChanges()
  }

  private get anythingDirty() { return this.panelDirty || this.presetDirty || this.dirty.size > 0 }

  private readChanges(keys: Iterable<string> = []) {
    for (const k of keys) if (this.state.controls[k]) this.dirty.add(k)
    if (this.refreshing || !this.anythingDirty) return
    this.refreshing = true
    void this.refresh()
  }

  private async refresh(): Promise<void> {
    try { await this.readUntilClean() } finally { this.refreshing = false }
  }

  private async readUntilClean(): Promise<void> {
    let failures = 0
    for (let c = this.client; c && this.anythingDirty; c = this.client) {
      await sleep(25) // let bursts settle
      const keys = this.dirty, panelToo = this.panelDirty, preset = this.presetDirty, knob = this.knobDirty, writes = this.muteWrites, active = this.state.currentPreset
      this.dirty = new Set(); this.panelDirty = this.presetDirty = this.knobDirty = false
      try {
        if (panelToo) await this.refreshPanel(c)
        if (knob) await this.refreshKnob(c)
        if (preset) await this.refreshPreset(c)
        if (this.state.solo.length && !this.state.saving && this.state.currentPreset !== active) { // its mutes came with it
          this.update({ solo: [], ownMutes: [] })
          for (const k of muteKeys) if (this.state.controls[k]) keys.add(k)
        }
        const fresh = new Map<string, Control>()
        for (const key of keys) {
          const path = this.state.controls[key]?.path, control = path && readControl(path, (await c.node('engine', path)).properties)
          if (control) fresh.set(key, control)
        }
        if (c !== this.client) return
        const controls = { ...this.state.controls }
        let edited = this.state.edited, overruled = false
        for (const [key, control] of fresh) {
          const old = controls[key]
          if (old && (this.editing.has(key) || this.outbox.has(key))) control.normalized = old.normalized
          if (old && this.state.solo.length && muteKeys.includes(key)) {
            if (this.state.saving || writes !== this.muteWrites) continue // read before the solo's own mutes were sent
            overruled ||= isOn(old) !== isOn(control)
          }
          if (old && !key.endsWith('/mute') && Math.abs(old.normalized - control.normalized) > 1e-4 && performance.now() - this.settledAt > 1500) edited = true
          controls[key] = control
        }
        this.update({ controls, edited })
        if (overruled) this.update({ solo: [], ownMutes: [] }) // something else changed the mutes: what the pedal has now stands
        failures = 0
      } catch (e) {
        // Nothing may be forgotten here, or the window would show stale values.
        if (c !== this.client) return
        for (const k of keys) this.dirty.add(k)
        this.panelDirty ||= panelToo; this.presetDirty ||= preset; this.knobDirty ||= knob
        failures++
        this.setup.log?.(`refresh failed (${failures}): ${messageOf(e)}`)
        if (failures === 3) this.update({ notice: "The pedal isn't responding properly; values may be out of date." })
        if (failures > 10) { await c.close(); return } // reconnects from scratch
        await sleep(200)
      }
    }
  }

  private async refreshPanel(c: OxClient): Promise<void> {
    const number = async (key: string, old: number) => { const v = await c.get('panel', `${panel}/${key}/value`); return typeof v === 'number' ? v : old }
    const was = this.state, writes = this.panelWrites, bypassed = await c.get('panel', panel + '/bypassed/value')
    const next: Partial<State> = {
      bypassed: typeof bypassed === 'boolean' ? bypassed : was.bypassed,
      cab: await number('current_cab_selection', was.cab),
      footswitchMode: await number('right_footswitch_mode', was.footswitchMode),
      rigPosition: await number('current_rig_index', was.rigPosition),
      rigSlots: [await number('rig_A_index', -1), await number('rig_B_index', -1), await number('rig_C_index', -1), await number('rig_D_index', -1)],
      mics: [await number('current_mic1_selection', was.mics[0]), await number('current_mic2_selection', was.mics[1])],
    }
    if (c !== this.client) return
    if (writes !== this.panelWrites) return this.refreshPanel(c) // the user changed something meanwhile, and this may be older
    this.update(next)
  }

  private async refreshPreset(c: OxClient): Promise<void> {
    const p = (await c.node('engine', '/devices/' + this.device)).properties, uid = text(p.preset_uid)
    if (uid !== this.state.currentPreset) { this.settled(); this.update({ imported: '', isNew: false }) }
    // After renaming, the pedal keeps the old name here until the preset is loaded again.
    this.update({ currentPreset: uid, currentPresetName: this.known.get(uid)?.title ?? cleanName(text(p.preset_name)) })
  }

  // Changes made by the user

  /** With the delay's pan link on, the pedal mirrors Pan A in Pan B, and ignores whatever is sent to B without saying so. */
  private mirror(key: string): string | undefined {
    if ((key !== panA && key !== panB) || !isOn(this.state.controls[panLink])) return undefined
    return key === panA ? panB : panA
  }

  /** While a knob is dragged, the values coming from the pedal don't move it. */
  setEditing(keys: string[], on: boolean) {
    const all = [...keys, ...keys.flatMap(k => this.mirror(k) ?? [])]
    if (isOn(this.state.controls[timeLink]) && all.some(k => k === timeA || k === timeB)) all.push(timeA, timeB)
    for (const k of all) if (on) this.editing.add(k); else this.editing.delete(k)
    if (!on) this.readChanges(all)
  }

  // Mutes and solos

  /** Takes channels into the solo or out of it. It's for listening: it isn't an edit, and it's never saved. */
  setSolo(channels: string[], on: boolean) {
    const { solo } = this.state, asked = channels.filter(c => soloChannels.includes(c))
    const ownMutes = soloChannels.filter(c => isMuted(this.state, c)), next = soloChannels.filter(c => asked.includes(c) ? on : solo.includes(c))
    this.update({ solo: next, ownMutes })
    this.putMutes(ownMutes)
  }

  /** Muting a channel in solo takes it out of the solo. */
  setMute(channels: string[], on: boolean) {
    const { solo } = this.state
    if (!solo.length) return this.set(channels.map(muteOf), on ? 1 : 0)
    const ownMutes = soloChannels.filter(c => channels.includes(c) ? on : isMuted(this.state, c))
    this.update({ solo: on ? solo.filter(c => !channels.includes(c)) : solo, ownMutes, edited: true })
    this.putMutes(ownMutes)
  }

  /** What the pedal must have for the solo to be heard, or for the user's own mutes if there is none. */
  private silenced(own: string[]) { const { solo } = this.state; return solo.length ? soloChannels.filter(c => !solo.includes(c)) : own }
  private putMutes(own: string[]) {
    const silent = this.silenced(own)
    this.muteWrites++
    for (const on of [false, true]) { // first what is going to be heard, so that the sound isn't cut
      const keys = soloChannels.filter(c => silent.includes(c) === on && isOn(this.state.controls[muteOf(c)]) !== on).map(muteOf)
      if (keys.length) this.set(keys, on ? 1 : 0, false)
    }
  }
  private async writeMutes(c: OxClient, silent: string[]) {
    for (const ch of soloChannels) { const path = this.state.controls[muteOf(ch)]?.path; if (path) await c.set('engine', path + '/normalized_value', silent.includes(ch) ? 1 : 0) }
  }

  /** Puts the user's own mutes back and waits for it. */
  private async endSolo(c: OxClient): Promise<void> {
    const { solo, ownMutes } = this.state, controls = { ...this.state.controls }
    if (!solo.length) return
    for (const k of muteKeys) this.outbox.delete(k)
    this.muteWrites++
    await this.writeMutes(c, ownMutes)
    for (const ch of soloChannels) { const k = muteOf(ch); if (controls[k]) controls[k] = { ...controls[k], normalized: ownMutes.includes(ch) ? 1 : 0 } }
    this.update({ solo: [], ownMutes: [], controls })
  }

  /** After plugging the cable back: the solo goes on if the pedal still has its mutes. */
  private checkSolo() {
    const { solo, ownMutes, controls } = this.state, silent = this.silenced(ownMutes)
    if (solo.length && soloChannels.some(c => isOn(controls[muteOf(c)]) !== silent.includes(c))) this.update({ solo: [], ownMutes: [] })
  }

  /** Writes one value to every linked control. Only the latest value of each is kept while sending. */
  set(keys: string[], value: number, edits = true) {
    if (!Number.isFinite(value)) return
    const v = Math.min(Math.max(value, 0), 1), controls = { ...this.state.controls }
    const put = (key: string, normalized: number) => { if (controls[key]) controls[key] = { ...controls[key], normalized } }
    for (const k of keys) {
      const old = controls[k]?.normalized, a = controls[timeA]?.normalized, b = controls[timeB]?.normalized, other = this.mirror(k)
      if (old === undefined) continue
      put(k, v)
      if ((k === timeA || k === timeB) && a !== undefined && b !== undefined && isOn(controls[timeLink])) {
        // Linked times move together and keep their proportion. Only A is sent: the official app doesn't let B be moved either.
        const follow = (other: number) => old < 1e-4 ? v : Math.min(other * v / old, 1)
        if (k === timeA) put(timeB, follow(b)); else put(timeA, follow(a))
        this.outbox.set(timeA, controls[timeA]!.normalized)
      } else if (other) {
        put(other, 1 - v)
        this.outbox.set(panA, k === panA ? v : 1 - v)
      } else this.outbox.set(k, v)
    }
    this.update({ controls, edited: this.state.edited || edits })
    void this.sendAll()
  }

  private async sendAll(): Promise<void> {
    if (this.sending) return
    this.sending = true
    for (let c = this.client; c; c = this.client) {
      const next = this.outbox.entries().next().value
      if (!next) break
      const [key, v] = next, path = this.state.controls[key]?.path
      this.outbox.delete(key)
      if (!path) continue
      await this.attempt(() => c!.set('engine', path + '/normalized_value', v))
      // The pedal doesn't announce what this client wrote, so its text is read back. A knob being dragged waits until it's released.
      if (!this.outbox.has(key)) this.readChanges([...this.editing.has(key) ? [] : [key], ...followers[key] ?? []])
    }
    this.sending = false
  }

  choose(keys: string[], index: number) {
    const n = this.state.controls[keys[0] ?? '']?.options.length ?? 0
    if (n > 1) this.set(keys, index / (n - 1))
  }

  /** The compressor has no power control of its own. As on a real 1176, its meter switch does it: OFF, +4, +8 or GR. */
  get compressorOn() { return indexOf(this.state.controls[compressorSwitch]) > 0 }
  setCompressor(on: boolean) { if (on !== this.compressorOn) this.choose([compressorSwitch], on ? 3 : 0) }

  /** Seen from mode 0 to 3: the pedal loads the rig it is on, over whatever was there. The other changes weren't tried, so they count too. */
  get footswitchModeNeedsAsking() { return this.state.edited }
  setFootswitchMode(i: number) { this.update({ footswitchMode: i }); this.panelSet('right_footswitch_mode', i) }
  setBypass(on: boolean) { this.update({ bypassed: on }); this.panelSet('bypassed', on) }
  setCab(i: number) { this.update({ cab: i, edited: true }); this.panelSet('current_cab_selection', i) }
  setMic(mic: 0 | 1, i: number) {
    this.update({ mics: mic === 0 ? [i, this.state.mics[1]] : [this.state.mics[0], i], edited: true })
    this.panelSet(`current_mic${mic + 1}_selection`, i)
  }
  /** Chooses which position of the RIG knob rig A, B, C or D uses. It applies from the next press. */
  setRigSlot(slot: number, position: number) {
    if (!(slot in this.state.rigSlots) || !(position in this.state.rigKnob)) return
    this.update({ rigSlots: this.state.rigSlots.with(slot, position) })
    this.panelSet(`rig_${'ABCD'[slot]}_index`, position)
  }
  dismissNotice() { this.update({ notice: '' }) }

  private panelSet(key: string, value: unknown) {
    const c = this.client
    if (!c) return
    this.panelWrites++
    void this.attempt(async () => { try { await c.set('panel', `${panel}/${key}`, value) } finally { this.panelWrites++ } })
  }

  /** Choosing the active preset again discards the edits. */
  async load(id: string): Promise<void> {
    const c = this.client
    if (!c || !id) return
    this.settledAt = Infinity // what changes while loading isn't an edit
    await this.attempt(async () => {
      await this.endSolo(c)
      const keepBypass = this.state.bypassed
      await c.loadPreset(id, this.device)
      this.update({ imported: '', isNew: false })
      if (!keepBypass) return
      // Loading un-mutes the output even in bypass, and re-sending "true" is ignored, so switch it off and on again.
      await sleep(150)
      await c.set('panel', panel + '/bypassed', false)
      await c.set('panel', panel + '/bypassed', true)
    })
    this.settled()
  }

  private settled() { this.settledAt = performance.now(); this.update({ edited: false }) }

  // Saving presets

  /** The active preset, if it is one the user can replace, rename or delete. */
  get userPreset(): Preset | undefined { return activeUserPreset(this.state) }
  /** The preset as it is now: the one the interface asked about may have been renamed since. */
  private current(id: string): Preset {
    const p = this.catalog.get(id)
    if (!p) throw new Refusal('That preset is no longer on the pedal, so nothing was changed.')
    return p
  }

  async saveAs(typed: string): Promise<void> {
    const title = tidyName(typed)
    await this.write(true, async c => {
      if (!title || isTaken(this.state.banks, title)) throw new Refusal("That name can't be used, so nothing was changed.")
      await this.withOutputOpen(c, async () => {
        await this.refreshPanel(c) // the name carries the cabinet and microphones
        await c.savePresetAs(storedName(title, this.state.cab, this.state.mics), this.device)
      })
    })
  }

  async replace(id: string): Promise<void> {
    await this.write(true, async c => {
      if (id !== this.state.currentPreset) throw new Refusal('Another preset was loaded in the meantime, so nothing was saved.')
      const p = this.current(id)
      await this.withOutputOpen(c, async () => { await this.refreshPanel(c); await c.savePreset(id, this.device) })
      const name = storedName(p.title, this.state.cab, this.state.mics, numberOf(p.rawName))
      if (name !== p.rawName) { await c.renamePreset(id, name); this.known.delete(id) }
    })
  }

  async rename(id: string, typed: string): Promise<void> {
    const title = tidyName(typed)
    if (title === this.catalog.get(id)?.title) return
    await this.write(false, async c => {
      const p = this.current(id)
      if (!title || isTaken(this.state.banks, title, id)) throw new Refusal("That name can't be used, so nothing was changed.")
      await c.renamePreset(id, `${numberOf(p.rawName)}_${title}${codesOf(p.rawName)}`)
      this.known.delete(id)
    })
  }

  async delete(id: string): Promise<void> {
    await this.write(false, async c => {
      await this.loadPresets(c) // the RIG knob may have been set up elsewhere since
      const p = this.current(id)
      if (this.state.rigKnob.some(k => k.id === id)) throw new Refusal(`“${p.title}” is on the RIG knob. Assign another preset to that position first.`)
      await c.deletePreset(id)
      this.known.delete(id)
    })
  }

  // Files

  /** For what goes wrong with a file. */
  tell(notice: string) { this.update({ notice }) }

  /** The current sound as a file. Everything is read again, so that it carries what the pedal has. */
  async exportPreset(): Promise<{ name: string, text: string } | undefined> {
    const c = this.client
    if (!c || this.state.saving) return undefined
    let file: { name: string, text: string } | undefined
    await this.attempt(async () => {
      for (let i = 0; i < 100 && (this.sending || this.outbox.size); i++) await sleep(20)
      await this.refreshPanel(c)
      const controls = await this.readControls(c, Object.keys(this.state.controls).filter(inFile)), s = this.state, sound: Sound = { name: s.imported || s.currentPresetName || 'Preset', cab: s.cab, mics: s.mics, controls: {} }
      for (const [k, control] of Object.entries(controls)) sound.controls[k] = control.normalized
      // A solo isn't part of the sound: the user's own mutes are.
      if (s.solo.length) for (const ch of soloChannels) { const k = muteOf(ch), on = s.ownMutes.includes(ch); if (controls[k]) { sound.controls[k] = on ? 1 : 0; controls[k] = { ...controls[k], text: controls[k].options[on ? 1 : 0] ?? '' } } }
      file = { name: sound.name, text: writeFile(sound, controls, s.firmware) }
    })
    return file
  }

  private async readControls(c: OxClient, keys: string[]): Promise<Record<string, Control>> {
    const all: Record<string, Control> = {}
    for (const key of keys) {
      const path = this.state.controls[key]?.path, control = path && readControl(path, (await c.node('engine', path)).properties)
      if (control) all[key] = control
    }
    return all
  }

  /** Puts a file's sound on the pedal, as changes that aren't saved: no preset is touched. */
  async importPreset(text: string): Promise<void> {
    let file: ReturnType<typeof readFile>
    try { file = readFile(text, this.state.controls) } catch (e) { return this.tell(messageOf(e)) }
    const left = await this.bring(async () => file)
    if (left === undefined) return
    this.update({ imported: file.name, isNew: false })
    if (left || file.skipped) this.tell(`“${file.name}” was imported, but ${left || file.skipped} of its settings ${left ? "didn't stay on the pedal" : "don't match this pedal's, and were left alone"}. It may sound different.`)
  }

  /** Puts a neutral sound on the pedal, to start a preset from: also changes that aren't saved. The cabinet and the microphones stay. */
  async newPreset(): Promise<void> {
    const left = await this.bring(async c => { await this.refreshPanel(c); return { name: newName, cab: this.state.cab, mics: this.state.mics, controls: newSound(this.state.controls) } })
    if (left === undefined) return
    this.update({ imported: newName, isNew: true })
    if (left) this.tell(`The new preset is ready, but ${left} of its settings didn't stay on the pedal. Check it before saving.`)
  }

  /** Gives how many settings the pedal didn't take, or undefined if it failed. */
  private async bring(sound: (c: OxClient) => Promise<Sound>): Promise<number | undefined> {
    let begun = false, left: number | undefined
    await this.write(false, async c => {
      const all = await sound(c)
      await this.endSolo(c)
      begun = true
      left = await this.putSound(c, all)
    })
    if (begun) this.update({ edited: true }) // even if it stopped halfway
    return left
  }

  /** Writes it with the output muted, because halfway it's neither one sound nor the other. Gives how many controls the pedal didn't take. */
  private async putSound(c: OxClient, sound: Sound): Promise<number> {
    const output = this.state.controls[outputMute]?.path
    if (!output) throw new Refusal("The pedal's output wasn't found, so nothing was changed.")
    const put = (path: string, v: number) => c.set('engine', path + '/normalized_value', v), at = (key: string) => this.state.controls[key]!.path
    await put(output, 1)
    try {
      for (const [k, v] of [['current_cab_selection', sound.cab], ['current_mic1_selection', sound.mics[0]], ['current_mic2_selection', sound.mics[1]]] as const) await c.set('panel', `${panel}/${k}`, v)
      const keys = Object.keys(sound.controls), { links } = inOrder(keys)
      let left = keys
      for (let pass = 0; pass < 4 && left.length; pass++) { // some values settle a moment after others are written
        for (const k of links) await put(at(k), 0)
        for (const k of inOrder(left).rest) await put(at(k), sound.controls[k]!)
        for (const k of links) await put(at(k), sound.controls[k]!)
        await sleep(200)
        const now = await this.readControls(c, Object.keys(this.state.controls).filter(k => k !== outputMute))
        this.update({ controls: { ...this.state.controls, ...now } })
        left = keys.filter(k => !now[k] || !agrees(now[k], sound.controls[k]!))
      }
      return left.length
    } finally { if (await c.get('panel', panel + '/bypassed/value') !== true) await put(output, 0) }
  }

  // Assigning rigs

  assignNeedsAsking(position: number) { return assignLosesEdits(this.state, position) }

  async assign(id: string, position: number): Promise<void> {
    await this.write(false, async c => {
      await this.loadPresets(c)
      if (!Number.isInteger(position) || position < 0 || position > 5 || !this.catalog.has(id)) throw new Refusal('That preset is no longer on the pedal, so it wasn’t assigned.')
      await this.refreshPanel(c)
      await this.endSolo(c) // it may load a preset
      await c.set('panel', `${panel}/rig_uid_${position + 1}`, id)
      await sleep(500) // the pedal loads it if that position is in use
    })
  }

  /** Wraps what changes presets and rigs: waits for the knobs still on their way, then reads everything again. */
  private async write(marksSaved: boolean, work: (c: OxClient) => Promise<void>): Promise<void> {
    const c = this.client
    if (!c || this.state.saving) return
    const { edited, currentPreset } = this.state
    this.update({ saving: true })
    for (let i = 0; i < 100 && (this.sending || this.outbox.size); i++) await sleep(20)
    this.settledAt = Infinity // the brief switch out of bypass isn't an edit
    let done = false
    await this.attempt(async () => { await work(c); done = true })
    await this.attempt(async () => { await this.loadPresets(c); await this.refreshPreset(c); await this.refreshPanel(c) })
    this.settled()
    this.update({ saving: false, edited: !(done && marksSaved) && this.state.currentPreset === currentPreset && edited })
    if (done && marksSaved) this.update({ imported: '', isNew: false })
    if (this.state.solo.length) this.readChanges(muteKeys)
  }

  /**
   * Bypass works by muting the outputs, and the mutes are part of what gets saved: a preset saved in
   * bypass would load silent. So the pedal is switched on for a moment, and nothing is saved unless it was.
   * With a solo on, the user's own mutes are put back meanwhile, for the same reason.
   */
  private async withOutputOpen(c: OxClient, work: () => Promise<void>): Promise<void> {
    const mute = this.state.controls[outputMute]?.path
    if (!mute) throw new Refusal("The pedal's output wasn't found, so nothing was saved.")
    const now = await c.get('panel', panel + '/bypassed/value'), wasBypassed = typeof now === 'boolean' ? now : this.state.bypassed
    try {
      if (wasBypassed) await c.set('panel', panel + '/bypassed', false)
      let ready = false
      for (let i = 0; i < 30 && !ready; i++) {
        ready = (await c.node('engine', mute)).properties.normalized_value === 0
        if (!ready) await sleep(30)
      }
      if (!ready) throw new Refusal("The pedal's output stayed muted, so nothing was saved.")
      const solo = this.state.solo.length > 0
      try {
        if (solo) await this.writeMutes(c, this.state.ownMutes)
        await sleep(300) // the pedal saves the values of a moment before (0 ms was too soon, 100 was enough), and the other channels follow the output
        await work()
      } finally { if (solo) await this.writeMutes(c, this.silenced(this.state.ownMutes)) }
    } finally {
      if (wasBypassed) await c.set('panel', panel + '/bypassed', true)
    }
  }

  private async attempt(work: () => Promise<unknown>): Promise<void> {
    try { await work() } catch (e) {
      this.update({ notice: messageOf(e) })
      this.panelDirty = true
      this.readChanges(Object.keys(this.state.controls)) // show what the pedal really has
    }
  }
}

/** Something this app declines to do. The message is for the user. */
class Refusal extends Error {}
const messageOf = (e: unknown) => e instanceof Error ? e.message : String(e)
