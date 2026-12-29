// Exporting and importing presets: the dialogs and the files. What is in them belongs to src/app/file.ts.
import { app, dialog, type BrowserWindow } from 'electron'
import { readFile, stat, writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { extension, fileName, longestFile } from './app/file.ts'
import type { Model } from './app/model.ts'

const filters = [{ name: 'OX Stomp preset', extensions: [extension] }]
const why = (e: unknown) => e instanceof Error ? e.message : String(e)
let open = false

export async function presetFile(what: 'import' | 'export', window: BrowserWindow, model: Model) {
  if (open || model.state.status !== 'connected' || model.state.saving) return
  open = true
  try {
    if (what === 'export') {
      const sound = await model.exportPreset()
      if (!sound) return
      const { filePath } = await dialog.showSaveDialog(window, { title: 'Export Preset', defaultPath: join(app.getPath('documents'), fileName(sound.name)), filters })
      if (!filePath) return
      // Linux doesn't add the extension, and then nobody has asked about a file that is already there.
      const named = filePath.toLowerCase().endsWith('.' + extension)
      await writeFile(named ? filePath : `${filePath}.${extension}`, sound.text, { flag: named ? 'w' : 'wx' }).catch(e => model.tell(`The preset wasn't exported. ${why(e)}`))
    } else {
      const { filePaths: [path] } = await dialog.showOpenDialog(window, { title: 'Import Preset', filters, properties: ['openFile'] })
      if (!path) return
      const text = await stat(path).then(s => s.size > longestFile ? '' : readFile(path, 'utf8')).catch(e => { model.tell(`The file couldn't be read. ${why(e)}`) })
      if (text !== undefined) await model.importPreset(text)
    }
  } finally { open = false }
}
