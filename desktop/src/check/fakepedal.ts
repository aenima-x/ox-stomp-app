import { decode, encode, FrameSplitter } from '../kit/cobs.ts'
import type { Port } from '../kit/client.ts'
import { Action, Gateway, ProtoReader, ProtoWriter } from '../kit/message.ts'
import { deflateSync } from 'node:zlib'

/** Answers like the pedal, as far as the client can tell, and misbehaves on request. */
export class FakePedal implements Port {
  /** What a "get" answers, by "<port> <path>". */
  readonly tree = new Map<string, unknown>()
  /** Every command received, as "set 4718 /path body". */
  readonly log: string[] = []
  /** Faults for the coming commands (not gateway ones), one each. An unknown fault name is sent as the pedal's error. */
  readonly faults: ('lost' | 'forgotten' | (string & {}))[] = []
  /** Splits what it sends into pieces of this size. */
  piece = 7
  disconnected = false
  /** Doesn't even answer the handshake. */
  silent = false
  closed = false
  private paths = new Map<bigint, string>()
  protected client = ''
  private next = 2n ** 53n // too big for a JavaScript number to tell from the one after it
  private frame?: (bytes: Uint8Array) => void
  private ended?: () => void
  private readonly incoming = new FrameSplitter()
  private readonly outgoing = new FrameSplitter()

  start(frame: (bytes: Uint8Array) => void, ended: () => void) { this.frame = frame; this.ended = ended }
  async write(bytes: Uint8Array) { for (const f of this.incoming.push(bytes)) await this.handle(decode(f)) }
  async close() { this.closed = true; const e = this.ended; this.ended = undefined; e?.() }

  number(port: number, path: string): bigint {
    const known = [...this.paths].find(([, p]) => p === `${port} ${path}`)
    if (known) return known[0]
    this.paths.set(++this.next, `${port} ${path}`)
    return this.next
  }

  /** Sends a frame as it comes, for damaged or foreign ones. */
  raw(bytes: Uint8Array) {
    for (let i = 0; i < bytes.length; i += this.piece) for (const f of this.outgoing.push(bytes.subarray(i, i + this.piece))) this.frame?.(f)
  }

  send(client: string, m: { pathID?: bigint, message?: string, json?: string, gateway?: number, error?: string }) {
    const packet = new ProtoWriter().message(1, w => w.number(2, m.pathID ?? 0)).message(2, w => { if (m.message) w.string(11, m.message) })
    const { json } = m
    if (json !== undefined && json.length > 100) packet.message(3, w => w.message(2, z => z.number(1, Buffer.byteLength(json)).data(2, deflateSync(json))))
    else if (json !== undefined) packet.string(3, json)
    packet.number(4, m.gateway ?? 0)
    if (m.error) packet.string(5, m.error)
    this.raw(encode(new ProtoWriter().data(1, Buffer.from(client)).data(3, packet.bytes).bytes))
  }

  private async handle(payload: Uint8Array) {
    if (this.silent) return
    if (!payload.length) { this.raw(encode(new Uint8Array())); return }
    const frame = new ProtoReader(payload), client = Buffer.from(frame.blobs.get(1)!).toString(), packet = frame.nested(2)
    this.client = client
    const message = await packet.nested(2).text(11), body = await packet.text(4), gateway = Number(packet.numbers.get(5) ?? 0n)
    if (gateway) {
      let json = '{}'
      if (gateway === Gateway.registerPath) { const { path, port } = JSON.parse(body!); json = `{"pathId":${this.number(port, path)}}` }
      if (gateway === Gateway.lookupPath) { const [port, path] = this.paths.get(BigInt(body!.match(/\d+/)![0]))!.split(' '); json = JSON.stringify({ port: Number(port), path }) }
      if (gateway === Gateway.disconnect) this.disconnected = true
      this.send(client, { message, json, gateway })
      return
    }
    const id = packet.nested(1).numbers.get(2)!, route = this.paths.get(id)!, code = Number(packet.numbers.get(3))
    this.log.push(`${Object.entries(Action).find(([, n]) => n === code)![0]} ${route}${body === undefined ? '' : ' ' + body}`)
    const fault = this.faults.shift()
    if (fault === 'lost') return
    if (fault === 'forgotten') { this.paths.delete(id); this.send(client, { message, json: `{"pathId":${id}}`, gateway: Gateway.unknownPath }); return }
    if (fault) { this.send(client, { message, error: fault }); return }
    this.send(client, { pathID: id, message, json: JSON.stringify(this.answer(code, Number(route.split(' ')[0]), route.slice(route.indexOf(' ') + 1), body === undefined ? undefined : JSON.parse(body)) ?? null) })
  }

  /** What a command returns. A subclass can do something with it. */
  protected answer(_action: number, port: number, path: string, _body: unknown): unknown { return this.tree.get(`${port} ${path}`) }
}
