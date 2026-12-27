// `npm run selftest`: drives the real pedal through the model and puts it back. With names of parts, only those.
// `npm run selftest -- read` only reads.
import { mkdirSync, writeFileSync } from 'node:fs'
import { Model, sleep } from '../app/model.ts'
import { NodePort, findPort } from '../kit/serial.ts'
import { parts, selfTest, type Part } from './selftest.ts'

const args = process.argv.slice(2), reading = args[0] === 'read', chosen = args.length && !reading ? parts.filter(p => args.includes(p)) : [...parts]
if (!reading && args.some(a => !parts.includes(a as Part))) { console.log(`Parts: ${parts.join(', ')}, or read`); process.exit(2) }
// Stopping halfway would leave the pedal changed, so a closed terminal or Ctrl-C doesn't stop it.
for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP'] as const) process.on(signal, () => { try { console.log('Not stopping before the pedal is put back.') } catch { /* no terminal left */ } })
process.stdout.on('error', () => {})

const start = performance.now(), say = (line: string) => console.log(`${((performance.now() - start) / 1000).toFixed(1).padStart(5)}s  ${line}`)
const model = new Model({ clientID: 'mac:ox-stomp-desktop-check', log: line => say(`     log: ${line}`), open: async () => { const path = await findPort(); return path ? NodePort.open(path) : undefined } })
const running = model.run()
for (let i = 0; i < 300 && model.state.status !== 'connected'; i++) await sleep(50)
const s = model.state
let ok = s.status === 'connected'
if (!ok) say(`not connected: ${s.status} ${s.problem}`)
else {
  say(`connected, firmware ${s.firmware}: ${Object.keys(s.controls).length} controls, preset “${s.currentPresetName}”, bypassed ${s.bypassed}, cab ${s.cab}, mics ${s.mics}, knob on ${s.rigPosition + 1}`)
  say(`banks: ${s.banks.map(b => `${b.id} ${b.presets.length}`).join(', ')}`)
  if (!reading) {
    mkdirSync('out', { recursive: true })
    writeFileSync('out/before-selftest.json', JSON.stringify(s, null, 1)) // in case something can't be put back
    ok = await selfTest(model, chosen, say)
  }
}
await model.stop()
await running
say(ok ? 'model on the pedal: OK' : 'model on the pedal FAILED')
process.exit(ok ? 0 : 1)
