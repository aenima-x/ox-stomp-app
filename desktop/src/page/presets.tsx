import { knobBank, type Bank, type Preset } from '../app/controls.ts'
import { Lamp } from './parts.tsx'
import { call, look, pedal, show } from './store.ts'

/** Shows or hides the preset column. */
export function PresetToggle() {
  const label = look.showsPresets ? 'Hide the presets' : 'Show the presets'
  return <button class="toggle-presets" aria-label={label} title={label} onClick={() => show({ showsPresets: !look.showsPresets })}>
    <svg width="17" height="14" viewBox="0 0 17 14" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" aria-hidden="true"><rect x=".7" y=".7" width="15.6" height="12.6" rx="2.4" /><path d="M6.4 1v12M2.9 3.9h1.3M2.9 6.1h1.3M2.9 8.3h1.3" /></svg>
  </button>
}

function visibleBanks(): Bank[] {
  const plain = (s: string) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase(), wanted = plain(look.search.trim())
  if (!wanted) return pedal!.banks
  return pedal!.banks.filter(b => b.id !== knobBank) // those are in the other lists too
    .map(b => ({ ...b, presets: b.presets.filter(p => plain(p.title).includes(wanted)) })).filter(b => b.presets.length)
}

export function PresetList() {
  const banks = visibleBanks()
  return <nav class="presets" aria-label="Presets">
    <div class="search-row">
      <label class="search">
        <svg width="13" height="13" viewBox="0 0 13 13" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" aria-hidden="true"><circle cx="5.3" cy="5.3" r="4.3" /><path d="m8.6 8.6 3.5 3.5" /></svg>
        <input type="search" placeholder="Search presets" aria-label="Search presets" value={look.search} onInput={e => show({ search: e.currentTarget.value })} />
      </label>
      <PresetToggle />
    </div>
    <div class="banks">
      {banks.map(b => <section key={b.id}><h3>{b.id}</h3>{b.presets.map((p, i) => <Row key={i} preset={p} number={b.id === knobBank ? i + 1 : undefined} />)}</section>)}
      {!banks.length && <p>No preset matches.</p>}
    </div>
  </nav>
}

function Row({ preset, number }: { preset: Preset, number?: number }) {
  const active = !!preset.id && preset.id === pedal!.currentPreset
  return <button class={`preset${active ? ' active' : ''}`} aria-current={active || undefined} disabled={!preset.id} title={preset.title} onClick={() => call('load', preset.id)}
    onContextMenu={e => { e.preventDefault(); if (!pedal!.saving) show({ menu: { preset, x: e.clientX, y: e.clientY } }) }}>
    {number && <b>{number}</b>}<span>{preset.title}</span>{active && !number && <Lamp on size={7} />}
  </button>
}
