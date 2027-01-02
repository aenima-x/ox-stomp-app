import { app, BrowserWindow, ipcMain, Menu, protocol, screen, session, type WebContents } from 'electron'
import { appendFile, readFile, stat, writeFile } from 'node:fs/promises'
import { extname, join, normalize, sep } from 'node:path'
import { Model, type State } from './app/model.ts'
import { difference, isAllowed } from './bridge.ts'
import { presetFile } from './files.ts'
import { updateActions } from './app/updates.ts'
import { Updates } from './updates.ts'
import { RecordedPedal } from './check/recorded.ts'
import { checkPage } from './check/ui.ts'
import { NodePort, findPort } from './kit/serial.ts'

// OX_DEMO=<nodes.json> shows recorded values without touching the pedal. With OX_SNAPSHOT=<folder> it also
// tries the page with real mouse events, saves pictures there and quits. OX_PART says which part of that; without it, it only takes a picture of each page.
const demo = process.env.OX_DEMO, snapshots = process.env.OX_SNAPSHOT
const page = join(__dirname, 'page'), home = 'ox://app/'
const types: Record<string, string> = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.woff2': 'font/woff2', '.map': 'application/json' }
protocol.registerSchemesAsPrivileged([{ scheme: 'ox', privileges: { standard: true, secure: true } }])
if (demo) app.setPath('userData', join(app.getPath('temp'), 'ox-stomp-demo-' + (process.env.OX_PART ?? 'window')))

/** Serves the page's own files, and nothing outside their folder. */
async function serve(request: Request): Promise<Response> {
  const file = normalize(join(page, decodeURIComponent(new URL(request.url).pathname)))
  const type = types[extname(file)]
  if (!file.startsWith(page + sep) || !type) return new Response(null, { status: 404 })
  return readFile(file).then(data => new Response(new Uint8Array(data), { headers: { 'content-type': type } }), () => new Response(null, { status: 404 }))
}

/** Commands and errors, no settings. Started again when it grows too long. */
let writing: Promise<unknown> = Promise.resolve()
function log(text: string) {
  if (demo) return
  const file = join(app.getPath('logs'), 'OX Stomp.log'), line = `${new Date().toISOString()} ${text}\n`
  writing = writing.then(async () => (await stat(file).then(s => s.size, () => 0)) < 500_000 ? appendFile(file, line) : writeFile(file, line)).catch(() => {})
}

async function open() {
  if (demo) return new RecordedPedal(JSON.parse(await readFile(demo, 'utf8')))
  const path = await findPort()
  return path ? NodePort.open(path) : undefined
}

const model = new Model({ clientID: `${process.platform === 'win32' ? 'windows' : process.platform}:ox-stomp-desktop`, open, log })
let window: BrowserWindow | undefined

function connectPage() {
  let listener: WebContents | undefined, sent: State | undefined
  model.onUpdate = () => {
    if (!listener || listener.isDestroyed() || sent === model.state) return
    listener.send('patch', difference(sent, model.state))
    sent = model.state
  }
  ipcMain.on('listen', e => { listener = e.sender; sent = undefined; model.onUpdate!() })
  ipcMain.on('call', (e, name: unknown, args: unknown) => {
    if (!e.senderFrame?.url.startsWith(home) || !isAllowed(name, args)) return
    void (model[name] as (...args: unknown[]) => unknown).apply(model, args as unknown[])
  })
}

ipcMain.on('file', (e, what: unknown) => { if (window && e.senderFrame?.url.startsWith(home) && (what === 'import' || what === 'export')) void presetFile(what, window, model) })

const updates = new Updates(!!demo)
let told: WebContents | undefined
updates.onUpdate = () => { if (told && !told.isDestroyed()) told.send('updates', updates.state) }
ipcMain.on('listen-updates', e => { told = e.sender; updates.onUpdate() })
ipcMain.on('update', (e, what: unknown) => { const action = updateActions.find(a => a === what); if (window && action && e.senderFrame?.url.startsWith(home)) updates.act(action, window) })

async function start() {
  session.defaultSession.setPermissionRequestHandler((_, __, answer) => answer(false))
  session.defaultSession.setPermissionCheckHandler(() => false)
  protocol.handle('ox', serve)
  connectPage()
  void model.run()
  void updates.start()

  const room = screen.getPrimaryDisplay().workAreaSize
  window = new BrowserWindow({
    title: 'OX Stomp', width: snapshots ? 1120 : Math.min(1180, room.width), height: snapshots ? 812 : Math.min(812, room.height - 40), useContentSize: true, minWidth: 660, minHeight: 500,
    show: false, backgroundColor: '#161311', icon: process.platform === 'linux' ? join(__dirname, 'icon.png') : undefined, autoHideMenuBar: true,
    webPreferences: { preload: join(__dirname, 'preload.cjs'), sandbox: true, contextIsolation: true, nodeIntegration: false, backgroundThrottling: false },
  })
  if (process.platform !== 'darwin') Menu.setApplicationMenu(null)
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  window.webContents.on('will-navigate', e => e.preventDefault())
  if (snapshots && process.platform === 'linux') window.showInactive() // there, a hidden window's pictures are out of date
  if (snapshots) window.webContents.on('console-message', e => { if (e.level !== 'info') console.log(`page: ${e.message}`) })
  else window.once('ready-to-show', () => window?.show())
  await window.loadURL(home + 'index.html')
  if (snapshots) { const ok = await checkPage(window, model, updates, snapshots, demo ? process.env.OX_PART : undefined); await model.stop(); app.exit(ok ? 0 : 1) }
}

if (!demo && !app.requestSingleInstanceLock()) app.quit()
else {
  app.on('second-instance', () => { if (window?.isMinimized()) window.restore(); window?.focus() })
  app.on('window-all-closed', () => app.quit())
  // The pedal must be told that the app leaves, and a preset being saved has to finish.
  let leaving = false
  app.on('will-quit', e => {
    if (leaving) return
    leaving = true
    e.preventDefault()
    void model.stop().finally(() => app.exit())
  })
  app.whenReady().then(start).catch(e => { console.error(e); app.exit(1) })
}
