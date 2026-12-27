// Bundles the app into out/. The checks without a window don't need it: Node runs them from the sources.
import { build } from 'esbuild'
import { cp, mkdir, rm } from 'node:fs/promises'

const common = { bundle: true, logLevel: 'warning' } as const, node = { ...common, platform: 'node', format: 'cjs' } as const
await rm('out/page', { recursive: true, force: true })
await mkdir('out/page', { recursive: true })
await Promise.all([
  build({ ...node, entryPoints: ['src/main.ts'], outfile: 'out/main.cjs', external: ['electron', 'serialport'] }),
  build({ ...node, entryPoints: ['src/preload.ts'], outfile: 'out/preload.cjs', external: ['electron'] }),
  build({ ...common, entryPoints: ['src/page/app.tsx'], outdir: 'out/page', platform: 'browser', format: 'iife', target: 'chrome140', jsx: 'automatic', jsxImportSource: 'preact', loader: { '.woff2': 'file', '.woff': 'empty' }, external: ['art/*'] }),
  cp('icon.png', 'out/icon.png'),
  cp('src/page/index.html', 'out/page/index.html'),
  // The pictures are shared with the Mac app.
  ...['gear', 'desk'].map(d => cp(`../art/images/${d}`, `out/page/art/${d}`, { recursive: true, filter: f => !f.endsWith('.DS_Store') })),
])
