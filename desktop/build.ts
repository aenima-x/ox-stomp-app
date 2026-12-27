// Bundles the app into out/. The checks don't need it: Node runs them from the sources.
import { build } from 'esbuild'
import { cp } from 'node:fs/promises'

const common = { bundle: true, sourcemap: true, logLevel: 'warning' } as const
await Promise.all([
  build({ ...common, entryPoints: ['src/main.ts'], outfile: 'out/main.cjs', platform: 'node', format: 'cjs', external: ['electron', 'serialport'] }),
])
await cp('src/index.html', 'out/index.html')
