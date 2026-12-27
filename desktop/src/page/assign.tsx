import type { ComponentChildren } from 'preact'
import { useMemo } from 'preact/hooks'
import { knobBank } from '../app/controls.ts'
import { Canvas } from './canvas.tsx'
import { Panel } from './parts.tsx'
import { askAssign, askMode } from './saving.tsx'
import { call, pedal } from './store.ts'

type Line = [text: string, light?: 'red' | 'green']
interface Mode { title: string, left: Line[], right: Line[], detail: string, rigs: number }
const pair: Line[] = [['Rig A On', 'red'], ['Rig B On', 'green']]
const toggles = (what: string, light: 'red' | 'green' = 'red'): Line[] => [[what + ' On', light], [what + ' Off']]
const switches = 'The left footswitch switches between Rigs A and B.'

/**
 * The six modes described in the manual, in the order of the numbers the pedal uses. Checked on it: 0 to 3 by its lights,
 * 5 by pressing the right footswitch (delay and reverb flip together). `rigs`: how many of the rigs A to D it uses.
 */
const modes: Mode[] = [
  { title: 'A | B', left: toggles('Rig A'), right: toggles('Rig B', 'green'), rigs: 2, detail: 'The left footswitch turns Rig A on and off, the right one Rig B. With neither on, the pedal is bypassed.' },
  { title: 'Delay | Reverb', left: toggles('Delay'), right: toggles('Reverb'), rigs: 0, detail: 'The left footswitch turns the delay on and off, the right one the reverb. Choose the rig with the RIG knob or from this app.' },
  { title: 'A / B | C / D', left: pair, right: [['Rig C On', 'red'], ['Rig D On', 'green']], rigs: 4, detail: 'The left footswitch switches between Rigs A and B, the right one between C and D. One rig is always on.' },
  { title: 'A / B | Delay', left: pair, right: toggles('Delay'), rigs: 2, detail: `${switches} The right one turns the delay on and off. One rig is always on.` },
  { title: 'A / B | Reverb', left: pair, right: toggles('Reverb'), rigs: 2, detail: `${switches} The right one turns the reverb on and off. One rig is always on.` },
  { title: 'A / B | Effects', left: pair, right: toggles('Effects'), rigs: 2, detail: `${switches} The right one flips delay and reverb together: if only one is on, they swap. One rig is always on.` },
]

export function AssignPage() {
  const { rigKnob, rigSlots, rigPosition, footswitchMode, banks, saving } = pedal!, mode = modes[footswitchMode]
  // Hundreds of options, so they are only built again when the presets change. The first bank is the knob itself.
  const all = useMemo(() => banks.filter(b => b.id !== knobBank).map(b => <optgroup key={b.id} label={b.id}>{b.presets.map((p, i) => <option key={i} value={p.id}>{p.title}</option>)}</optgroup>), [banks])
  const assign = (id: string, position: number) => { const p = banks.flatMap(b => b.presets).find(p => p.id === id); if (p) askAssign(p, position) }
  return <div class="page">
    <Panel title="RIG Knob" width={272}>
      <div class="knob-slots">{rigKnob.map((p, i) => <Slot key={i} badge={String(i + 1)} lit={i === rigPosition} label={`RIG knob position ${i + 1}`} value={p.id} disabled={saving} choose={id => assign(id, i)}>
        {!p.id && <option value="">{p.title}</option>}{all}
      </Slot>)}</div>
    </Panel>
    <Panel title="Footswitch Mode">
      <div class="modes" role="radiogroup" aria-label="Footswitch mode">
        {modes.map((m, i) => <button key={i} class="key" role="radio" aria-checked={m === mode} disabled={saving} onClick={() => askMode(i, m.title)}>{m.title}</button>)}
      </div>
      {mode ? <>
        <div class="switches"><Side title="Left" lines={mode.left} /><hr /><Side title="Right" lines={mode.right} /></div>
        {mode.rigs > 0 && <div class="rig-slots">{[...'ABCD'].slice(0, mode.rigs).map((letter, i) => <Slot key={letter} badge={letter} lit label={`Rig ${letter}`} value={String(rigSlots[i])} disabled={saving} choose={v => call('setRigSlot', i, Number(v))}>
          {rigKnob.map((p, k) => <option key={k} value={k}>{k + 1} · {p.title}</option>)}
        </Slot>)}</div>}
        <p class="mode-detail">{mode.detail}</p>
        <p class="mode-note">{footswitchMode === 0 ? 'Choosing another mode loads the rig on that footswitch and turns the pedal on.' : 'In this mode, bypass the pedal with the switch on the Master channel.'}</p>
      </> : <p class="missing">The pedal is using a mode this app doesn't know ({footswitchMode}).</p>}
    </Panel>
  </div>
}

/** One place that holds a preset, with the menu to change it. */
function Slot({ badge, lit, label, value, disabled, choose, children }: { badge: string, lit: boolean, label: string, value: string, disabled: boolean, choose: (value: string) => void, children: ComponentChildren }) {
  return <label class="slot">
    <b class={lit ? 'lit' : ''}>{badge}</b>
    <select aria-label={label} value={value} disabled={disabled} onChange={e => choose(e.currentTarget.value)}>{children}</select>
    <svg width="8" height="12" viewBox="0 0 8 12" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M1.2 4.2 4 1.4l2.8 2.8M1.2 7.8 4 10.6l2.8-2.8" /></svg>
  </label>
}

function Side({ title, lines }: { title: string, lines: Line[] }) {
  return <div class="side"><HexSwitch /><div><h3>{title}</h3>{lines.map(([text, light]) => <p key={text}><i class={light} />{text}</p>)}</div></div>
}

/** Footswitch with its hexagonal nut, seen from above. */
function HexSwitch() {
  const size = 66
  return <Canvas width={size} height={size} deps={[]} draw={(c, sharp) => {
    const mid = size / 2, r = mid - 5
    const metal = (g: CanvasGradient, v: number[]) => { v.forEach((w, i) => g.addColorStop(i / (v.length - 1), `rgb(${w * 255} ${w * 251} ${w * 245})`)); return g }
    const disc = (k: number, dy = 0) => { c.beginPath(); c.arc(mid, mid + dy, r * k, 0, 7) }
    const cone = (from: number, v: number[]) => metal(c.createConicGradient(from * Math.PI / 180, mid, mid), v)
    const edge = (a: number, width: number) => { c.strokeStyle = `rgb(0 0 0 / ${a})`; c.lineWidth = width; c.stroke() }
    c.save(); c.filter = `blur(${5 * sharp}px)`; disc(1, 5); c.fillStyle = 'rgb(0 0 0 / 0.7)'; c.fill(); c.restore()
    disc(1); c.fillStyle = cone(20, [0.42, 0.72, 0.38, 0.62, 0.33, 0.68, 0.42]); c.fill(); edge(0.6, 1)
    c.beginPath()
    for (let i = 0; i < 6; i++) { const a = (i + 0.5) * Math.PI / 3; c.lineTo(mid + Math.cos(a) * r * 0.93, mid + Math.sin(a) * r * 0.93) }
    c.closePath(); c.fillStyle = metal(c.createLinearGradient(mid - r * 0.5, mid - r, mid + r * 0.5, mid + r), [0.80, 0.50, 0.66, 0.34]); c.fill(); edge(0.45, 1)
    disc(0.70); c.fillStyle = 'rgb(0 0 0 / 0.45)'; c.fill()
    disc(0.66); c.fillStyle = cone(-50, [0.55, 0.95, 0.6, 0.45, 0.88, 0.55]); c.fill()
    disc(0.56); c.fillStyle = metal(c.createRadialGradient(mid - r * 0.16, mid - r * 0.2, 0, mid - r * 0.16, mid - r * 0.2, r * 0.72), [0.98, 0.74, 0.50]); c.fill(); edge(0.25, 0.8)
  }} />
}
