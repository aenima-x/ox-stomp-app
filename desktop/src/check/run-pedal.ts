import { readPedal } from './pedal.ts'

setTimeout(() => { console.error('The check took too long.'); process.exit(1) }, 60_000).unref()
const { ok, text } = await readPedal()
console.log(text)
process.exit(ok ? 0 : 1)
