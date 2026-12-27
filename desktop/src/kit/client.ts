import { decode, encode } from './cobs.ts'
import { OxError, passing } from './errors.ts'
import { Action, Gateway, ProtoWriter, expandMulti, isRecord, readIncoming, type Incoming, type Properties } from './message.ts'
import { Service, allowsPost, allowsSet, allowsValue, isSafePresetName, presetLoad, presets } from './policy.ts'

/** What the client needs from a serial port. `frame` gets the bytes between two delimiters. */
export interface Port {
  start(frame: (bytes: Uint8Array) => void, ended: () => void): void
  write(bytes: Uint8Array): Promise<void>
  close(): Promise<void>
}

interface Route { port: number, path: string }
interface Waiter { resolve(m: Incoming): void, reject(e: Error): void }

const keyOf = (r: Route) => `${r.port} ${r.path}`
const sleep = (seconds: number) => new Promise<void>(done => setTimeout(done, seconds * 1000))
const asID = (v: unknown): bigint | undefined => typeof v === 'bigint' ? v : undefined

export class OxClient {
  /** Called with (service port, property path, new value). */
  onChange?: (port: number, path: string, value: unknown) => void
  onDisconnect?: () => void
  /** What the pedal refused. Only commands and errors, no settings. */
  onLog?: (text: string) => void
  /** Frames dropped because they failed the checksum or could not be parsed. */
  damagedFrames = 0
  /** Messages the pedal sent for connections other than this one. */
  foreignFrames = 0

  private readonly port: Port
  /** Fixed per app, so that a crash does not leave an extra subscriber behind on the pedal. */
  private readonly clientID: string
  private readonly session = crypto.randomUUID().slice(0, 8)
  private counter = 0
  private waiters = new Map<string, Waiter>()
  private ids = new Map<string, bigint>()
  private routes = new Map<bigint, Route>()
  private unresolved = new Map<bigint, Incoming[]>()
  private handshake?: { resolve(): void, reject(e: Error): void }
  /** Unpacking a message is asynchronous, so they wait here to be handled in the order they came. */
  private inbox: Promise<void> = Promise.resolve()
  private ended = false

  constructor(port: Port, clientID: string) {
    this.port = port
    this.clientID = clientID
  }

  /** If it fails, the port is closed: left open, it would stay locked for the next try. */
  async connect(): Promise<void> {
    try { await this.greet() } catch (e) { await this.close(); throw e }
  }

  private async greet(): Promise<void> {
    this.port.start(frame => { this.inbox = this.inbox.then(() => this.receive(frame)) }, () => { this.inbox = this.inbox.then(() => this.finish()) })
    await new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => this.handshake?.reject(new OxError('timeout', 'handshake')), 3000)
      const settle = () => { clearTimeout(timer); this.handshake = undefined }
      this.handshake = { resolve() { settle(); resolve() }, reject(e) { settle(); reject(e) } }
      this.port.write(encode(new Uint8Array())).catch(() => this.handshake?.reject(new OxError('disconnected')))
    })
    await this.gateway('capabilities', { deflate: true })
  }

  async close(): Promise<void> { await this.port.close() }

  /** Tells the pedal to drop this client's subscriptions, then closes the port. */
  async disconnect(): Promise<void> {
    await this.gateway('disconnect', {}, 0.7).catch(() => {})
    await this.close()
  }

  // Operations

  async get(service: Service, path: string): Promise<unknown> { return (await this.request(service, path, 'get')).data }

  async node(service: Service, path: string): Promise<{ properties: Properties, children: string[] }> {
    const d = await this.get(service, path)
    if (!isRecord(d)) throw new OxError('unexpected', path)
    const children = Array.isArray(d.children) ? d.children.flatMap(c => isRecord(c) && typeof c.path === 'string' ? [c.path] : []) : []
    return { properties: isRecord(d.properties) ? d.properties : {}, children }
  }

  async set(service: Service, path: string, value: unknown): Promise<unknown> {
    if (!allowsSet(service, path) || !allowsValue(path, value)) throw new OxError('forbidden', path)
    return (await this.request(service, path, 'set', { body: value })).data
  }

  async subscribe(service: Service, path: string, recursive = false): Promise<void> { await this.request(service, path, 'subscribe', { recursive }) }

  async loadPreset(uid: string, device: string): Promise<void> { await this.post('engine', presetLoad, { session_uid: device, preset_uid: uid }) }

  /**
   * Stores the current sound as a new preset, which becomes the active one. Returns its id.
   * If the name is taken the pedal adds "_1" instead of replacing anything.
   */
  async savePresetAs(name: string, device: string): Promise<string> {
    if (!isSafePresetName(name)) throw new OxError('forbidden', 'preset name')
    const folder = (await this.node('engine', presets)).properties.user_root
    if (typeof folder !== 'string' || !folder) throw new OxError('unexpected', 'no user folder')
    const reply = await this.post('engine', presets + '/save_as', { session_uid: device, name, path: folder })
    if (!isRecord(reply) || typeof reply.uid !== 'string') throw new OxError('unexpected', 'saving the preset')
    return reply.uid
  }
  /** Replaces a user preset with the current sound. */
  async savePreset(uid: string, device: string): Promise<void> {
    await this.requireUserPreset(uid)
    await this.post('engine', presets + '/save', { session_uid: device, preset_uid: uid })
  }
  async renamePreset(uid: string, name: string): Promise<void> {
    if (!isSafePresetName(name)) throw new OxError('forbidden', 'preset name')
    await this.requireUserPreset(uid)
    await this.post('engine', presets + '/rename', { uid, name })
  }
  async deletePreset(uid: string): Promise<void> {
    await this.requireUserPreset(uid)
    await this.post('engine', presets + '/delete', { uid })
  }
  private async requireUserPreset(uid: string): Promise<void> {
    if (!uid || uid.includes('/') || (await this.node('engine', `${presets}/presets/${uid}`)).properties.factory !== false) throw new OxError('forbidden', 'factory preset')
  }

  // Plumbing

  private async post(service: Service, path: string, body: Properties): Promise<unknown> {
    if (!allowsPost(service, path)) throw new OxError('forbidden', path)
    return (await this.request(service, path, 'post', { body, timeout: 6 })).data
  }

  /** Reads and writes are safe to repeat, so a lost answer gets a second try. Posts are not repeated. */
  private async request(service: Service, path: string, action: Action, options: { body?: unknown, recursive?: boolean, timeout?: number } = {}): Promise<Incoming> {
    // Loading a preset or saving over one twice gives the same result; creating, renaming and deleting don't.
    const repeatable = action !== 'post' || path === presetLoad || path === presets + '/save'
    const route = { port: Service[service], path }, { body, recursive = false, timeout = 1.5 } = options
    return persist(repeatable ? 6 : 1, 0.12, text => this.onLog?.(`${action} ${service} ${path}: ${text}`), async () => {
      try {
        const reply = await this.send(route, action, body, recursive, timeout)
        if (reply.gateway !== Gateway.unknownPath) return reply
        this.forget(route) // the pedal no longer knows our number for this path
      } catch (e) {
        if (!(e instanceof OxError && e.kind === 'timeout' && action !== 'post')) throw e
      }
      return this.send(route, action, body, recursive, timeout)
    })
  }

  private forget(route: Route) {
    const id = this.ids.get(keyOf(route))
    if (id !== undefined) { this.ids.delete(keyOf(route)); this.routes.delete(id) }
  }

  private async send(route: Route, action: Action, body: unknown, recursive: boolean, timeout: number): Promise<Incoming> {
    const id = await this.pathID(route)
    return this.exchange(route.path, timeout, message => {
      const w = new ProtoWriter()
        .message(1, m => m.number(2, id))
        .message(2, m => {
          if (action === 'get') m.number(3, 1).number(6, 1)
          if (recursive) m.number(8, 1)
          if (action === 'set') m.string(10, 'set_command')
          m.string(11, message)
        })
        .number(3, Action[action])
      return body === undefined ? w : w.string(4, JSON.stringify(body))
    })
  }

  private gateway(command: keyof typeof Gateway, body: Properties | string, timeout = 3): Promise<Incoming> {
    return this.exchange('connection', timeout, message => new ProtoWriter()
      .message(1, m => m.message(1, p => p.string(2, '/')))
      .message(2, m => m.string(11, message))
      .number(3, Action.post)
      .string(4, typeof body === 'string' ? body : JSON.stringify(body))
      .number(5, Gateway[command]))
  }

  private async pathID(route: Route): Promise<bigint> {
    const known = this.ids.get(keyOf(route))
    if (known !== undefined) return known
    const { data } = await this.gateway('registerPath', { path: route.path, port: route.port })
    const id = isRecord(data) ? asID(data.pathId) : undefined
    if (!id) throw new OxError('unexpected', `registering ${route.path}`)
    this.ids.set(keyOf(route), id)
    this.routes.set(id, route)
    return id
  }

  private async exchange(label: string, timeout: number, build: (message: string) => ProtoWriter): Promise<Incoming> {
    if (this.ended) throw new OxError('disconnected')
    const id = `${this.clientID}:${this.session}:${++this.counter}`
    const frame = new ProtoWriter().data(1, new TextEncoder().encode(this.clientID)).data(2, build(id).bytes)
    let timer: ReturnType<typeof setTimeout> | undefined
    try {
      const reply = await new Promise<Incoming>((resolve, reject) => {
        this.waiters.set(id, { resolve, reject })
        timer = setTimeout(() => reject(new OxError('timeout', label)), timeout * 1000)
        this.port.write(encode(frame.bytes)).catch(() => reject(new OxError('disconnected')))
      })
      if (reply.error) throw new OxError('pedal', reply.error)
      return reply
    } finally {
      clearTimeout(timer)
      this.waiters.delete(id)
    }
  }

  private async receive(raw: Uint8Array): Promise<void> {
    let m: Incoming | null
    try {
      const payload = decode(raw)
      if (!payload.length) { this.handshake?.resolve(); return }
      m = await readIncoming(payload, this.clientID)
    } catch { this.damagedFrames++; return }
    if (!m) { this.foreignFrames++; return }
    const waiter = this.waiters.get(m.messageID ?? '')
    if (waiter) { waiter.resolve(m); return }
    if (m.gateway === Gateway.unknownPath) {
      const id = isRecord(m.data) ? asID(m.data.pathId) : undefined, route = id === undefined ? undefined : this.routes.get(id)
      if (route) { this.routes.delete(id!); this.ids.delete(keyOf(route)) }
      return
    }
    if (m.gateway !== 0 || m.pathID === undefined) return
    const route = this.routes.get(m.pathID)
    if (route) { this.publish(route, m); return }
    // A notification for a path the pedal numbered itself: ask for its name once.
    const held = this.unresolved.get(m.pathID)
    if (held) held.push(m)
    else { this.unresolved.set(m.pathID, [m]); void this.resolve(m.pathID) }
  }

  private async resolve(id: bigint): Promise<void> {
    const data = await this.gateway('lookupPath', `{"pathId":${id}}`).then(r => r.data, () => undefined)
    const held = this.unresolved.get(id) ?? []
    this.unresolved.delete(id)
    if (!isRecord(data) || typeof data.path !== 'string' || typeof data.port !== 'number') return
    const route = { port: data.port, path: data.path }
    this.routes.set(id, route)
    for (const m of held) this.publish(route, m)
  }

  private publish(route: Route, m: Incoming) {
    for (const [path, value] of expandMulti(m.data) ?? [[route.path, m.data] as const]) {
      try { this.onChange?.(route.port, path, value) } catch (e) { console.error(e) } // the listener's mistake; the connection goes on
    }
  }

  private finish() {
    if (this.ended) return
    this.ended = true
    this.handshake?.reject(new OxError('disconnected'))
    for (const w of this.waiters.values()) w.reject(new OxError('disconnected'))
    this.onDisconnect?.()
  }
}

/** Repeats `work` after a passing error, waiting a little longer each time. */
export async function persist<T>(tries: number, pause: number, note: (text: string) => void, work: () => Promise<T>): Promise<T> {
  for (let n = 1; ; n++) {
    try {
      const result = await work()
      if (n > 1) note(`worked on try ${n}`)
      return result
    } catch (e) {
      if (!(e instanceof OxError && e.kind === 'pedal')) throw e
      note(`${e.detail}, try ${n} of ${tries}`)
      if (!passing.has(e.detail) || n >= tries) throw e
      await sleep(pause * n)
    }
  }
}
