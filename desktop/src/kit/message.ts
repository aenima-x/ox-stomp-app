// The small subset of Protobuf needed to talk to the pedal, and the messages it sends.

export const Action = { get: 1, set: 2, post: 3, subscribe: 4 } as const
export type Action = keyof typeof Action
export const Gateway = { registerPath: 1, lookupPath: 2, unknownPath: 3, capabilities: 4, disconnect: 5 } as const

const utf8 = new TextEncoder()
const fromUTF8 = (bytes: Uint8Array) => new TextDecoder('utf-8', { ignoreBOM: true }).decode(bytes)

export class ProtoWriter {
  private out: number[] = []
  get bytes(): Uint8Array { return Uint8Array.from(this.out) }

  private varint(value: number | bigint) {
    let v = BigInt(value)
    while (v >= 0x80n) { this.out.push(Number(v & 0x7fn) | 0x80); v >>= 7n }
    this.out.push(Number(v))
  }
  number(field: number, value: number | bigint): this {
    if (BigInt(value) !== 0n) { this.varint(field << 3); this.varint(value) }
    return this
  }
  data(field: number, value: Uint8Array): this {
    this.varint(field << 3 | 2); this.varint(value.length)
    for (const b of value) this.out.push(b)
    return this
  }
  message(field: number, build: (w: ProtoWriter) => void): this {
    const inner = new ProtoWriter()
    build(inner)
    return this.data(field, inner.bytes)
  }
  string(field: number, value: string): this { return this.message(field, w => w.data(1, utf8.encode(value))) }
}

export class ProtoReader {
  /** 64-bit, since the pedal chooses the path numbers. */
  readonly numbers = new Map<number, bigint>()
  readonly blobs = new Map<number, Uint8Array>()

  constructor(bytes: Uint8Array) {
    let i = 0
    const varint = () => {
      let value = 0n
      for (let shift = 0n; ; shift += 7n) {
        const b = bytes[i++]
        if (b === undefined || shift >= 64n) throw new Error('malformed')
        value |= BigInt(b & 0x7f) << shift
        if (b < 0x80) return BigInt.asUintN(64, value)
      }
    }
    while (i < bytes.length) {
      const key = varint(), field = Number(key >> 3n), kind = Number(key & 7n)
      if (kind === 0) this.numbers.set(field, varint())
      else if (kind === 2) {
        const n = varint()
        if (n > BigInt(bytes.length - i)) throw new Error('malformed')
        this.blobs.set(field, bytes.subarray(i, i += Number(n)))
      } else throw new Error('malformed')
    }
  }
  nested(field: number) { return new ProtoReader(this.blobs.get(field) ?? new Uint8Array()) }

  /** A string is either literal (1) or a zlib blob (2) with its original size. */
  async text(field: number): Promise<string | undefined> {
    const raw = this.blobs.get(field)
    if (!raw) return undefined
    const m = new ProtoReader(raw), packed = m.blobs.get(2)
    if (!packed) return fromUTF8(m.blobs.get(1) ?? new Uint8Array())
    const z = new ProtoReader(packed), body = z.blobs.get(2), size = z.numbers.get(1)
    if (!body || size === undefined || size >= 16_000_000n) throw new Error('malformed')
    return fromUTF8(await inflate(body, Number(size)))
  }
}

async function inflate(body: Uint8Array, size: number): Promise<Uint8Array> {
  const out = new Uint8Array(size)
  let n = 0
  const stream = new Blob([body as Uint8Array<ArrayBuffer>]).stream().pipeThrough(new DecompressionStream('deflate'))
  const reader = stream.getReader()
  while (true) {
    const { done, value } = await reader.read()
    if (done) break
    if (n + value.length > size) { reader.cancel().catch(() => {}); throw new Error('malformed') }
    out.set(value, n)
    n += value.length
  }
  if (n !== size) throw new Error('malformed')
  return out
}

export interface Incoming { pathID?: bigint, messageID?: string, gateway: number, data?: unknown, error?: string }

/**
 * Returns null for messages addressed to another client. The pedal keeps serving connections
 * that vanished, and their path numbers mean something else than ours.
 */
export async function readIncoming(payload: Uint8Array, client: string): Promise<Incoming | null> {
  const frame = new ProtoReader(payload), to = frame.blobs.get(1)
  if (!to || fromUTF8(to) !== client) return null
  const packet = frame.nested(3), json = await packet.text(3)
  return {
    pathID: packet.nested(1).numbers.get(2),
    messageID: await packet.nested(2).text(11),
    gateway: Number(packet.numbers.get(4) ?? 0n),
    error: await packet.text(5),
    data: json ? parseJSON(json) : undefined,
  }
}

/** Path numbers are kept as they were written, because a JavaScript number may not hold them exactly. */
function parseJSON(text: string): unknown {
  if (!text.includes('"pathId"')) return JSON.parse(text)
  const exact = (key: string, value: unknown, context?: { source?: string }) =>
    key === 'pathId' && typeof value === 'number' && /^\d+$/.test(context?.source ?? '') ? BigInt(context!.source!) : value
  return JSON.parse(text, exact)
}

export type Properties = Record<string, unknown>
export const isRecord = (v: unknown): v is Properties => typeof v === 'object' && v !== null && !Array.isArray(v)

/** Expands the pedal's compact "multi" notification into (path, value) pairs. */
export function expandMulti(data: unknown): [string, unknown][] | null {
  if (!isRecord(data)) return null
  const { data: values, string: strings, name: names, parent: parents, path: paths } = data
  const integers = (v: unknown): v is number[] => Array.isArray(v) && v.every(Number.isInteger)
  if (!Array.isArray(values) || !Array.isArray(strings) || !strings.every(s => typeof s === 'string') || !integers(names) || !integers(parents) || !integers(paths)) return null
  const path = (start: number): string | null => {
    const parts: string[] = []
    for (let i = start; parts.length < 32;) {
      const parent = parents[i], text = strings[names[i] ?? -1]
      if (parent === undefined || text === undefined) return null
      parts.unshift(text)
      if (parent === i) return '/' + parts.join('/')
      i = parent
    }
    return null
  }
  return paths.slice(0, values.length).flatMap((p, n) => { const full = path(p); return full === null ? [] : [[full, values[n]] as [string, unknown]] })
}
