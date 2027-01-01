import type { ComponentChildren } from 'preact'
import type { Note } from './gear.ts'

export function Panel({ title, trailing, children, width }: { title: string, trailing?: ComponentChildren, children: ComponentChildren, width?: number }) {
  return <section class="panel" style={width ? { width, flex: 'none' } : { flex: 1, minWidth: 0 }}>
    <header><h2>{title}</h2>{trailing}</header>
    <div class="panel-body">{children}</div>
  </section>
}

export function Lamp({ on, size = 8, red = false }: { on: boolean, size?: number, red?: boolean }) {
  return <i class={`lamp${on ? ' on' : ''}${red ? ' red' : ''}`} style={{ width: size, height: size, '--glow': `${size * 1.2}px` }} />
}

export const Chevron = ({ left = false, size = 10, weight = 2.4 }: { left?: boolean, size?: number, weight?: number }) =>
  <svg width={size * 0.62} height={size} viewBox="0 0 6.2 10" fill="none" stroke="currentColor" stroke-width={weight} stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d={left ? 'M4.9 1.3 1.3 5l3.6 3.7' : 'M1.3 1.3 4.9 5 1.3 8.7'} /></svg>

/** Previous / menu / next, on a dark display. */
export function Chooser({ label, options, index, choose, help }: { label: string, options: string[], index: number, choose: (i: number) => void, help?: string }) {
  const step = (by: number) => () => { if (options.length) choose((index + by + options.length) % options.length) }
  return <div class="chooser" title={help}>
    <button aria-label={`Previous ${label}`} onClick={step(-1)}><Chevron left /></button>
    <select aria-label={label} value={index} onChange={e => choose(Number(e.currentTarget.value))}>
      {options.map((o, i) => <option key={i} value={i}>{o}</option>)}
      {!options[index] && <option value={index}>–</option>}
    </select>
    <button aria-label={`Next ${label}`} onClick={step(1)}><Chevron /></button>
  </div>
}

export const InfoMark = ({ size }: { size: number }) =>
  <svg class="info-mark" width={size} height={size} viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" aria-hidden="true"><circle cx="8" cy="8" r="6.8" /><path d="M8 7.4v3.8M8 4.7v.1" /></svg>
export const aboutLine = (n: Note) => `${n.about}. Universal Audio’s name: ${n.original}`

/** A button that tells what Universal Audio calls a cabinet or a microphone, and how it sounds. The browser closes the card with Escape or a click elsewhere. */
export function Info({ id, name, note, look, above = false, children }: { id: string, name: string, note: Note, look: string, above?: boolean, children: ComponentChildren }) {
  return <>
    <button class={look} aria-label={name} title={aboutLine(note)} popovertarget={id} style={{ anchorName: `--${id}` }}>{children}</button>
    <div id={id} class={`note${above ? ' above' : ''}`} popover="auto" style={{ positionAnchor: `--${id}` }}><h3>Universal Audio’s name</h3><b>{note.original}</b><p>{note.about}</p><p class="sound">{note.sound}</p></div>
  </>
}

/** The pedal's logo in one colour. */
export const Logo = ({ color, width }: { color: string, width: number }) => <div class="logo" style={{ width, height: width * 356 / 1030, background: color }} />

/** A row of keys, one lit, for choosing between a few. */
export function KeyRow({ label, options, index, choose, width }: { label: string, options: string[], index: number, choose: (i: number) => void, width: number }) {
  return <div class="key-row" role="radiogroup" aria-label={label} style={{ width }}>
    {options.map((o, i) => <button key={o} class="key" role="radio" aria-checked={i === index} aria-label={`${label}: ${o}`} onClick={() => choose(i)}>{o}</button>)}
  </div>
}

/** A push button with its own lamp. Without a caption it is only the lamp. */
export function LampKey({ name, on, caption, turn }: { name: string, on: boolean, caption?: string, turn: (on: boolean) => void }) {
  return <button class="key lamp-key" role="switch" aria-checked={on} aria-label={name} title={`${name} on/off`} onClick={() => turn(!on)}><Lamp on={on} red size={caption ? 8 : 10} />{caption}</button>
}
