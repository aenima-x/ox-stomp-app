import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks'
import { activePreset, activeUserPreset, assignLosesEdits, freeName, nameProblem, type Preset } from '../app/controls.ts'
import { Lamp } from './parts.tsx'
import { call, look, pedal, show, updates } from './store.ts'

/** The question asked before anything is written. */
export type Prompt = { kind: 'saveAs' } | { kind: 'rename' | 'replace' | 'delete', preset: Preset } | { kind: 'assign', preset: Preset, position: number } | { kind: 'mode', mode: number, title: string } | { kind: 'import' | 'new' }

const ask = (prompt: Prompt) => show({ prompt, menu: undefined })
const mac = navigator.platform.startsWith('Mac'), shortcut = mac ? '⌘' : 'Ctrl+'

export function askSave() {
  const p = activeUserPreset(pedal!)
  ask(p ? { kind: 'replace', preset: p } : { kind: 'saveAs' }) // factory presets can't be replaced
}
/** Asks only if the pedal could load a preset over changes that aren't saved. */
export function askAssign(preset: Preset, position: number) {
  if (pedal!.rigKnob[position]?.id === preset.id) { show({ menu: undefined }); return }
  if (assignLosesEdits(pedal!, position)) ask({ kind: 'assign', preset, position })
  else { show({ menu: undefined }); call('assign', preset.id, position) }
}
export function askMode(mode: number, title: string) {
  if (mode === pedal!.footswitchMode) return
  if (pedal!.edited) ask({ kind: 'mode', mode, title }); else call('setFootswitchMode', mode)
}

/** It asks first if the file would replace changes that aren't saved. */
function askImport() { if (pedal!.edited) ask({ kind: 'import' }); else { show({ menu: undefined }); window.ox.file('import') } }

function askNew() { if (pedal!.edited) ask({ kind: 'new' }); else { show({ menu: undefined }); call('newPreset') } }

/** Ctrl+N, Ctrl+S and Ctrl+Shift+S, or with Command on a Mac. */
addEventListener('keydown', e => {
  const key = e.key.toLowerCase()
  if (!(key === 's' || (key === 'n' && !e.shiftKey)) || e.altKey || !(mac ? e.metaKey : e.ctrlKey)) return
  e.preventDefault()
  if (e.repeat || pedal?.status !== 'connected' || pedal.saving || look.prompt) return
  if (key === 'n') askNew(); else if (e.shiftKey) ask({ kind: 'saveAs' }); else askSave()
})

/** Save, Save As… and a menu for the active preset, next to its name. */
export function SaveBar() {
  const { edited, saving } = pedal!, p = activeUserPreset(pedal!), active = activePreset(pedal!)
  const key = (title: string, lit: boolean, help: string, action: () => void) => <button class={`key save${lit ? ' lit' : ''}`} disabled={saving} title={help} onClick={action}>{lit && <Lamp on size={6} />}{title}</button>
  return <div class="save-bar">
    {saving && <i class="spinner" role="status" aria-label="Saving" />}
    {p && key('Save', edited, `Replace “${p.title}” with the current sound (${shortcut}S)`, askSave)}
    {key('Save As…', edited && !p, `Save the current sound as a new preset (${mac ? '⇧⌘' : 'Ctrl+Shift+'}S)`, () => ask({ kind: 'saveAs' }))}
    <button class="key save more" disabled={saving} aria-label="Preset actions" aria-haspopup="menu" onClick={e => { const r = e.currentTarget.getBoundingClientRect(); show({ menu: { preset: active, files: true, x: r.right, y: r.bottom + 4, left: true } }) }}>
      <svg width="14" height="4" viewBox="0 0 14 4" fill="currentColor" aria-hidden="true"><circle cx="2" cy="2" r="1.6" /><circle cx="7" cy="2" r="1.6" /><circle cx="12" cy="2" r="1.6" /></svg>
    </button>
  </div>
}

/** `left`: it opens towards the left of the point. `files`: it's for the current sound, which can be exported or replaced with a file's. */
export interface OpenMenu { preset?: Preset, x: number, y: number, left?: boolean, files?: boolean }

/** What can be done with a preset, from the list (right click) or from the active one's button. */
export function PresetMenu({ menu: { preset, x, y, left, files } }: { menu: OpenMenu }) {
  const ref = useRef<HTMLDivElement>(null), close = () => show({ menu: undefined }), { rigKnob } = pedal!, onKnob = rigKnob.some(k => k.id === preset?.id)
  useLayoutEffect(() => {
    const before = document.activeElement as HTMLElement | null, box = ref.current!, { width, height } = box.getBoundingClientRect()
    box.style.left = `${Math.max(6, Math.min(left ? x - width : x, innerWidth - width - 6))}px`
    box.style.top = `${Math.max(6, Math.min(y, innerHeight - height - 6))}px`
    box.focus()
    addEventListener('resize', close); addEventListener('blur', close)
    return () => { removeEventListener('resize', close); removeEventListener('blur', close); before?.focus() }
  }, [preset, x, y])
  const move = (e: KeyboardEvent) => {
    if (e.key === 'Escape' || e.key === 'Tab') { e.preventDefault(); close(); return }
    const all = [...ref.current!.querySelectorAll<HTMLElement>('button:enabled')], at = all.indexOf(document.activeElement as HTMLElement)
    const to = { ArrowDown: (at + 1) % all.length, ArrowUp: at < 1 ? all.length - 1 : at - 1, Home: 0, End: all.length - 1 }[e.key]
    if (to !== undefined) { e.preventDefault(); all[to]!.focus() }
  }
  return <div class="menu-back" onPointerDown={e => { if (e.target === e.currentTarget) close() }} onContextMenu={e => { e.preventDefault(); if (e.target === e.currentTarget) close() }}>
    <div class="menu" role="menu" aria-label={preset?.title ?? 'Preset'} tabIndex={-1} ref={ref} onKeyDown={move}>
      {files && <>
        <button role="menuitem" title={`Start from a neutral sound (${shortcut}N)`} onClick={askNew}><i />New Preset</button>
        <button role="menuitem" onClick={askImport}><i />Import from File…</button>
        <button role="menuitem" onClick={() => { close(); window.ox.file('export') }}><i />Export to File…</button>
      </>}
      {files && preset && <hr />}
      {preset && <h3>Assign to RIG Knob</h3>}
      {preset && rigKnob.map((k, i) => <button key={i} role="menuitem" onClick={() => askAssign(preset, i)}><i>{k.id === preset.id && '✓'}</i>{i + 1} · {k.title}</button>)}
      {preset?.isUser && <>
        <hr />
        <button role="menuitem" onClick={() => ask({ kind: 'rename', preset })}><i />Rename…</button>
        <button role="menuitem" class="danger" disabled={onKnob} onClick={() => ask({ kind: 'delete', preset })}><i />Delete…</button>
        {onKnob && <p>On the RIG knob, so it can't be deleted</p>}
      </>}
      {files && <>
        <hr />
        <button role="menuitem" onClick={() => { close(); window.ox.update('ask') }}><i />Check for Updates…</button>
        <button role="menuitemcheckbox" aria-checked={updates.automatic} onClick={() => { close(); window.ox.update(updates.automatic ? 'off' : 'on') }}><i>{updates.automatic && '✓'}</i>Check for Updates Automatically</button>
      </>}
    </div>
  </div>
}

function wording(p: Prompt): { title: string, detail: string, verb: string } {
  const blip = pedal!.bypassed ? ' The pedal turns on for a moment while saving.' : ''
  switch (p.kind) {
    case 'saveAs': return { title: 'Save as New Preset', detail: "It's stored on the pedal, under Your Presets." + blip, verb: 'Save' }
    case 'rename': return { title: 'Rename Preset', detail: 'Its sound stays the same.', verb: 'Rename' }
    case 'replace': return { title: `Replace “${p.preset.title}”?`, detail: "The saved sound is replaced by the current one. This can't be undone." + blip, verb: 'Replace' }
    case 'delete': return { title: `Delete “${p.preset.title}”?`, detail: "It's erased from the pedal. This can't be undone.", verb: 'Delete' }
    case 'assign': return { title: `Assign “${p.preset.title}” to position ${p.position + 1}?`, detail: "The pedal may load it at once, and the changes you haven't saved would be lost.", verb: 'Assign' }
    case 'new': return { title: 'Start a new preset?', detail: "A neutral sound replaces the current one, and the changes you haven't saved would be lost.", verb: 'Start' }
    case 'import': return { title: 'Import a preset?', detail: "The sound in the file replaces the current one, and the changes you haven't saved would be lost.", verb: 'Choose File…' }
    case 'mode': return { title: `Change the footswitches to ${p.title}?`, detail: "The pedal may load the rig it is on, and the changes you haven't saved would be lost.", verb: 'Change' }
  }
}

export function PromptSheet({ prompt }: { prompt: Prompt }) {
  const ref = useRef<HTMLDialogElement>(null), { title, detail, verb } = wording(prompt), named = prompt.kind === 'saveAs' || prompt.kind === 'rename'
  const [name, setName] = useState(() => prompt.kind === 'saveAs' ? freeName(pedal!.banks, pedal!.imported || pedal!.currentPresetName) : prompt.kind === 'rename' ? prompt.preset.title : '')
  const problem = named ? nameProblem(pedal!.banks, name, prompt.kind === 'rename' ? prompt.preset.id : undefined) : undefined
  const close = () => show({ prompt: undefined })
  useEffect(() => { ref.current!.showModal(); ref.current!.querySelector('input')?.select() }, [])
  const confirm = () => {
    if (problem) return
    close()
    switch (prompt.kind) {
      case 'saveAs': return call('saveAs', name)
      case 'rename': return call('rename', prompt.preset.id, name)
      case 'replace': return call('replace', prompt.preset.id)
      case 'delete': return call('delete', prompt.preset.id)
      case 'assign': return call('assign', prompt.preset.id, prompt.position)
      case 'mode': return call('setFootswitchMode', prompt.mode)
      case 'new': return call('newPreset')
      case 'import': return window.ox.file('import')
    }
  }
  return <dialog class="prompt" ref={ref} aria-labelledby="prompt-title" onCancel={e => { e.preventDefault(); close() }}>
    <form onSubmit={e => { e.preventDefault(); if (named) confirm() }}>
      <h2 id="prompt-title">{title}</h2>
      <p>{detail}</p>
      {named && <><input aria-label="Name" autofocus spellcheck={false} value={name} onInput={e => setName(e.currentTarget.value)} /><p class="problem" role="status">{problem}</p></>}
      <footer>
        {/* Without a name to type, Cancel has the focus: Return alone never replaces or deletes anything. */}
        <button type="button" class="key" autofocus={!named} onClick={close}>Cancel</button>
        {named ? <button type="submit" class="key main" disabled={!!problem}>{verb}</button> : <button type="button" class={`key ${prompt.kind === 'delete' || prompt.kind === 'replace' ? 'danger' : 'main'}`} onClick={confirm}>{verb}</button>}
      </footer>
    </form>
  </dialog>
}
