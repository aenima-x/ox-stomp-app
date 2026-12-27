import { OxClient } from '../kit/client.ts'
import { isRecord } from '../kit/message.ts'
import { presets } from '../kit/policy.ts'
import { NodePort, findPort } from '../kit/serial.ts'

/** Reads everything the app will need from a real pedal. It writes nothing, and leaves the pedal's identifier out of the report. */
export async function readPedal(): Promise<{ ok: boolean, text: string }> {
  const lines: string[] = [], start = performance.now()
  const say = (text: string) => lines.push(`${((performance.now() - start) / 1000).toFixed(2)}s  ${text}`)
  let client: OxClient | undefined, port: string | undefined, ok = false, events = 0
  try {
    port = await findPort()
    if (!port) throw new Error('No pedal found.')
    say(`pedal found on ${process.platform} ${process.arch}`)
    client = new OxClient(await NodePort.open(port), 'mac:ox-stomp-desktop-check')
    client.onChange = () => events++
    client.onLog = say
    await client.connect()
    say(`connected, firmware ${String(await client.get('system', '/version/version/value')).split('-')[0]}`)

    const root = '/devices/' + (await client.node('engine', '/devices')).children[0]
    await client.subscribe('engine', root, true)
    await client.subscribe('panel', '/panel/emperor_state', true)
    let controls = 0
    const channels: string[] = []
    for (const kind of ['tracks', 'buses']) for (const channel of (await client.node('engine', `${root}/${kind}`)).children) {
      const base = `${root}/${kind}/${channel}`, name = String((await client.node('engine', base)).properties.name)
      const slots = ({ 'SLOT 1': 1, 'SLOT 2': 1, 'AUX 1': 2, 'AUX 2': 2, 'AUX 3': 2, 'AUX 4': 2, MASTER: 4 } as Record<string, number>)[name]
      if (!slots) continue
      channels.push(name)
      for (const folder of [...Array.from({ length: slots }, (_, n) => `effects/effect_${n}`), 'outputs/main']) {
        for (const child of (await client.node('engine', `${base}/${folder}/controls`)).children) {
          if (typeof (await client.node('engine', `${base}/${folder}/controls/${child}`)).properties.normalized_value === 'number') controls++
        }
      }
    }
    say(`${controls} controls in ${channels.join(', ')}`)

    const panel = (await client.node('panel', '/panel/emperor_state')).properties
    say(`panel: ${Object.keys(panel).length} properties, bypassed ${panel.bypassed}`)
    const sets = await client.get('panel', '/panel/emperor_state/rig_sets/value'), banks: unknown = typeof sets === 'string' ? JSON.parse(sets) : undefined
    say(`${isRecord(banks) && Array.isArray(banks.banks) ? banks.banks.length : 'no'} factory banks, ${(await client.node('engine', presets + '/presets')).children.length} presets`)
    ok = controls > 0 && channels.length === 7 && client.damagedFrames === 0
    say(`${events} changes announced, ${client.damagedFrames} damaged frames, ${client.foreignFrames} for other clients`)
  } catch (e) { say(e instanceof Error ? e.message : String(e)) }
  await client?.disconnect()
  // The longest answer, many times over: a port that is read too slowly loses part of it.
  if (ok) for (const waking of [false, true]) {
    const result = await repeat(port!, waking)
    say(`${waking ? 'with' : 'without'} the timer: ${result.text}`)
    if (waking === (process.platform === 'darwin')) ok = result.ok // the way the app does it here
  }
  say(ok ? 'pedal: OK' : 'pedal FAILED')
  return { ok, text: lines.join('\n') }
}

async function repeat(path: string, waking: boolean): Promise<{ ok: boolean, text: string }> {
  let client: OxClient | undefined, reads = 0, failed = 0
  try {
    client = new OxClient(await NodePort.open(path, waking), 'mac:ox-stomp-desktop-check')
    await client.connect()
    const start = performance.now()
    while (reads < 300 && performance.now() - start < 8000) { reads++; await client.node('panel', '/panel/emperor_state').catch(() => failed++) }
    return { ok: reads === 300 && !failed && !client.damagedFrames, text: `${reads} long reads in ${((performance.now() - start) / 1000).toFixed(1)}s, ${failed} failed, ${client.damagedFrames} damaged frames` }
  } catch (e) { return { ok: false, text: e instanceof Error ? e.message : String(e) } } finally { await client?.disconnect() }
}
