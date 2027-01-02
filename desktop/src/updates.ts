// Tells that there is a newer release on GitHub. It only opens the download page: the apps aren't signed, so they don't replace themselves.
// Sources/OxStomp/Updates.swift does the same; change them together.
import { app, dialog, net, shell, type BrowserWindow } from 'electron'
import { readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { isNewer, versionIn, type UpdateAction, type UpdateState } from './app/updates.ts'

const page = 'https://github.com/aenima-x/ox-stomp-app/releases/latest', source = 'https://api.github.com/repos/aenima-x/ox-stomp-app/releases/latest', day = 86_400_000
interface Saved { automatic?: boolean, latest?: string, checked?: number, dismissed?: string }

export class Updates {
  state: UpdateState
  onUpdate = () => {}
  private saved: Saved = {}
  private asking = false
  private readonly demo: boolean
  private readonly file = join(app.getPath('userData'), 'updates.json')

  /** Demo mode remembers nothing, and only looks if OX_VERSION pretends to be another version. */
  constructor(demo: boolean) {
    this.demo = demo
    this.state = { current: process.env.OX_VERSION ?? app.getVersion(), automatic: true }
  }

  /** When the app opens: what the last check found, and a new one if a day has gone by. If it fails, it says nothing and the next opening tries again. */
  async start() {
    if (!this.demo) {
      const saved: unknown = await readFile(this.file, 'utf8').then(JSON.parse).catch(() => undefined)
      if (saved && typeof saved === 'object') this.saved = saved
    }
    this.change({ automatic: this.saved.automatic !== false })
    await this.look()
  }

  private async look() {
    if (!this.state.automatic || (this.demo && !process.env.OX_VERSION)) return
    this.offer(this.saved.latest)
    const age = Date.now() - (this.saved.checked ?? 0)
    if (age < 0 || age >= day) await this.check()
  }

  act(what: UpdateAction, window: BrowserWindow) {
    switch (what) {
      case 'ask': return void this.ask(window)
      case 'open': return void shell.openExternal(page)
      case 'dismiss': this.save({ dismissed: this.state.available }); return this.change({ available: undefined }) // until there is another version
      case 'on': this.save({ automatic: true }); this.change({ automatic: true }); return void this.look()
      case 'off': this.save({ automatic: false }); return this.change({ automatic: false, available: undefined })
    }
  }

  offer(version: unknown) {
    this.change({ available: typeof version === 'string' && isNewer(version, this.state.current) && version !== this.saved.dismissed ? version : undefined })
  }

  /** The latest version, or undefined if it couldn't be known. */
  private async check(): Promise<string | undefined> {
    const version = await net.fetch(source, { headers: { accept: 'application/vnd.github+json', 'user-agent': 'OX-Stomp' }, credentials: 'omit', cache: 'no-store', signal: AbortSignal.timeout(10_000) })
      .then(async r => r.status === 200 ? versionIn(await r.text()) : undefined).catch(() => undefined)
    if (!version) return undefined
    this.save({ latest: version, checked: Date.now() })
    if (this.state.automatic) this.offer(version)
    return version
  }

  /** From the menu: it always answers. */
  private async ask(window: BrowserWindow) {
    if (this.asking) return
    this.asking = true
    try {
      const version = await this.check(), { current } = this.state, newer = !!version && isNewer(version, current)
      if (window.isDestroyed()) return
      const [message, detail] = newer ? [`OX Stomp ${version} is available`, `You have ${current}.`]
        : version ? ['OX Stomp is up to date', `You have ${current}, the latest version.`]
        : ["Couldn't check for updates", "GitHub didn't answer. Check your internet connection and try again."]
      const { response } = await dialog.showMessageBox(window, { type: version ? 'info' : 'warning', title: 'OX Stomp', message, detail, buttons: newer ? ['Download…', 'Later'] : ['OK'], defaultId: 0, cancelId: newer ? 1 : 0, noLink: true })
      if (newer && response === 0) await shell.openExternal(page)
    } finally { this.asking = false }
  }

  private change(patch: Partial<UpdateState>) { this.state = { ...this.state, ...patch }; this.onUpdate() }
  private writing: Promise<unknown> = Promise.resolve()
  private save(patch: Saved) {
    this.saved = { ...this.saved, ...patch }
    if (!this.demo) this.writing = this.writing.then(() => writeFile(this.file, JSON.stringify(this.saved))).catch(() => {})
  }
}
