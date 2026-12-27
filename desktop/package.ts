// Makes the installers in dist/. Arguments: linux, win (both by default). They aren't signed.
import { listPackage } from '@electron/asar'
import { build, Arch, Platform } from 'electron-builder'
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import './build.ts'

const wanted = process.argv.length > 2 ? process.argv.slice(2) : ['linux', 'win']
await rm('dist', { recursive: true, force: true })
await mkdir('dist/work', { recursive: true })

// The licences of what is inside. Electron adds its own and Chromium's.
const lock = JSON.parse(await readFile('package-lock.json', 'utf8')) as { packages: Record<string, { dev?: boolean, license?: string }> }
const bundled = /\/(@fontsource[^/]*\/[^/]+|preact)$/ // development dependencies, but their files end up in the page
const parts = await Promise.all(Object.entries(lock.packages).filter(([p, i]) => p && (!i.dev || bundled.test(p))).map(async ([p, i]) => {
  const texts = await Promise.all(['LICENSE', 'LICENSE.md', 'license', 'LICENSE.txt'].map(f => readFile(`${p}/${f}`, 'utf8').catch(() => '')))
  return `${p.replace(/^.*node_modules\//, '')} (${i.license})\n\n${texts.find(Boolean) ?? ''}`.trim()
}))
await writeFile('dist/work/licenses.txt', parts.join(`\n\n${'-'.repeat(80)}\n\n`) + '\n')

// The usual script, and then the rule for the pedal's port, applied to one that is already plugged in.
await writeFile('dist/work/after-install.tpl', await readFile('node_modules/app-builder-lib/templates/linux/after-install.tpl', 'utf8') + `
if hash udevadm 2>/dev/null; then
    udevadm control --reload-rules || true
    udevadm trigger --subsystem-match=tty || true
fi
`)

/** Our own files, and the serial port module compiled for one system only. */
const files = (system: string) => ['out/main.cjs', 'out/preload.cjs', 'out/icon.png', 'out/page/**', 'package.json', '!**/bindings-cpp/{src,binding.gyp,build}{,/**}',
  ...['android-arm', 'android-arm64', 'darwin-x64+arm64', 'linux-arm', 'linux-arm64', 'linux-x64', 'win32-arm64', 'win32-ia32', 'win32-x64'].filter(p => p !== system).map(p => `!**/prebuilds/${p}{,/**}`)]

/** Stops if anything else got in: out/ also has pictures and what the self-test saved from a pedal. */
async function inspect(folder: string, system: string) {
  const inside = listPackage(join(folder, 'resources/app.asar'), { isPack: false }).map(f => f.replaceAll('\\', '/')), top = (f: string) => f.split('/').slice(0, 3).join('/')
  const strange = inside.filter(f => !f.startsWith('/node_modules') && !['/out', '/out/main.cjs', '/out/preload.cjs', '/out/icon.png', '/out/page', '/package.json'].includes(top(f)))
  const modules = inside.filter(f => /prebuilds\/[^/]+$/.test(f)).map(f => f.replace(/.*\//, ''))
  if (strange.length || modules.join() !== system) throw new Error(`The package isn't what it should be: ${[...strange.slice(0, 5), ...modules].join(', ')}`)
}

const systems = { linux: { platform: Platform.LINUX, module: 'linux-x64', formats: ['AppImage', 'deb'] }, win: { platform: Platform.WINDOWS, module: 'win32-x64', formats: ['nsis'] } }
for (const [name, system] of Object.entries(systems)) if (wanted.includes(name)) await build({
  targets: new Map([[system.platform, new Map([[Arch.x64, system.formats]])]]),
  publish: 'never',
  config: {
    appId: 'local.oxstomp.desktop', productName: 'OX Stomp', icon: 'icon.png', files: files(system.module),
    afterPack: c => inspect(c.appOutDir, system.module),
    npmRebuild: false, // the serial port module comes compiled for every system
    electronLanguages: ['en-US'],
    extraResources: [{ from: 'dist/work/licenses.txt', to: 'licenses.txt' }],
    linux: { syncDesktopName: true, category: 'AudioVideo', executableName: 'ox-stomp', maintainer: 'aenima-x <aenima-x@users.noreply.github.com>', synopsis: 'Controls an OX Stomp pedal', artifactName: 'OX-Stomp-${version}-linux-${arch}.${ext}' },
    deb: { packageName: 'ox-stomp', afterInstall: 'dist/work/after-install.tpl', fpm: [`${resolve('linux/70-ox-stomp.rules')}=/usr/lib/udev/rules.d/70-ox-stomp.rules`] },
    nsis: { artifactName: 'OX-Stomp-${version}-windows-setup.${ext}', oneClick: true, perMachine: false }, // for this user only, so it asks for no permissions
  },
})
