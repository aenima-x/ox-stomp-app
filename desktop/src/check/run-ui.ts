// Runs the parts of the interface's checks at the same time, each in its own hidden window with recorded data. Arguments: the parts to run.
import { spawn } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import electron from 'electron'

const parts = process.argv.length > 2 ? process.argv.slice(2) : ['console', 'eq', 'rack', 'presets', 'assign', 'sizes']
mkdirSync('out/shots', { recursive: true })
const results = await Promise.all(parts.map(part => new Promise<boolean>(done => {
  const p = spawn(electron as unknown as string, ['.'], { env: { ...process.env, OX_DEMO: '../research/nodes.json', OX_SNAPSHOT: 'out/shots', OX_PART: part } })
  let output = ''
  p.stdout.on('data', d => { output += d }); p.stderr.on('data', d => { output += d })
  const late = setTimeout(() => { output += 'FAIL took over a minute\n'; p.kill() }, 60_000)
  p.on('close', code => { clearTimeout(late); console.log(`${part}\n${output.split('\n').filter(l => /^(OK|FAIL|page|.*Error)/.test(l)).map(l => '  ' + l).join('\n')}`); done(code === 0) })
})))
console.log(results.every(Boolean) ? 'interface: OK' : 'interface FAILED')
process.exit(results.every(Boolean) ? 0 : 1)
