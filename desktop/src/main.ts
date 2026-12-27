import { app, BrowserWindow, session } from 'electron'
import { join } from 'node:path'
import { readPedal } from './check/pedal.ts'

// Until there is an interface, the window shows what the check reads. `--check` prints it too and quits.
async function start() {
  session.defaultSession.setPermissionRequestHandler((_, __, answer) => answer(false))
  session.defaultSession.setPermissionCheckHandler(() => false)
  const checking = process.argv.includes('--check')
  const window = new BrowserWindow({ width: 760, height: 420, show: !checking, title: 'OX Stomp', backgroundColor: '#161311', webPreferences: { sandbox: true, contextIsolation: true, nodeIntegration: false } })
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  window.webContents.on('will-navigate', e => e.preventDefault())
  await window.loadFile(join(__dirname, 'index.html'))
  const { ok, text } = await readPedal()
  if (!window.isDestroyed()) await window.webContents.executeJavaScript(`document.getElementById('report').textContent = ${JSON.stringify(text)}`)
  if (checking) { console.log(text); app.exit(ok ? 0 : 1) }
}

app.on('window-all-closed', () => app.quit())
app.whenReady().then(start).catch(e => { console.error(e); app.exit(1) })
