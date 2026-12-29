import type { ComponentChildren } from 'preact'
import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks'
import { shown, side } from '../app/controls.ts'
import { scaleKey, typed } from '../app/typed.ts'
import { Canvas } from './canvas.tsx'
import { call, control } from './store.ts'

const white = (w: number, a = 1) => `rgb(${w * 255} ${w * 255} ${w * 255} / ${a})`
const amber = '#ffa842', cream = '#ede3cf'

/** Follows the mouse from a press to its release, wherever it goes. Shift gives fine steps (Alt too, where the desktop doesn't take it). */
export function useDrag(keys: string[], moved: (value: number, dx: number, dy: number, fine: boolean) => { keep: number, send: number }) {
  const drag = useRef<{ x: number, y: number, value: number, keys: string[] } | null>(null)
  const end = () => { const d = drag.current; drag.current = null; if (d) call('setEditing', d.keys, false) }
  useEffect(() => end, []) // also when it disappears mid-drag, so the control is not left marked as being edited
  return {
    onPointerDown(e: PointerEvent) {
      if (e.button !== 0 || drag.current) return
      ;(e.currentTarget as Element).setPointerCapture(e.pointerId)
      drag.current = { x: e.clientX, y: e.clientY, value: control(keys[0]!)?.normalized ?? 0, keys }
      call('setEditing', keys, true)
    },
    onPointerMove(e: PointerEvent) {
      const d = drag.current
      if (!d || (e.clientX === d.x && e.clientY === d.y)) return
      const { keep, send } = moved(d.value, e.clientX - d.x, d.y - e.clientY, e.shiftKey || e.altKey)
      d.x = e.clientX; d.y = e.clientY; d.value = Math.min(Math.max(keep, 0), 1)
      call('set', d.keys, Math.min(Math.max(send, 0), 1))
    },
    onPointerUp: end, onLostPointerCapture: end,
  }
}

/** For the keyboard and for screen readers. */
export function slider(name: string, keys: string[], value: number, text: string) {
  const steps: Record<string, number> = { ArrowUp: 0.02, ArrowRight: 0.02, ArrowDown: -0.02, ArrowLeft: -0.02, PageUp: 0.1, PageDown: -0.1, Home: -1, End: 1 }
  return {
    role: 'slider' as const, tabIndex: 0, 'aria-label': name, 'aria-valuemin': 0, 'aria-valuemax': 100, 'aria-valuenow': Math.round(value * 100), 'aria-valuetext': text,
    onKeyDown(e: KeyboardEvent) {
      const step = steps[e.key]
      if (step === undefined) return
      e.preventDefault()
      call('set', keys, Math.min(Math.max(value + step * (e.shiftKey ? 0.15 : 1), 0), 1))
    },
  }
}

/** What a control reads. A click lets the user type another value: Return sets it and Escape leaves it as it was. */
export function Reading({ name, keys, text, idle = false, style, children }: { name: string, keys: string[], text: string, idle?: boolean, style?: Record<string, string | number | undefined>, children?: ComponentChildren }) {
  const [typing, setTyping] = useState(false), [wrong, setWrong] = useState(false), done = useRef(false), field = useRef<HTMLInputElement>(null)
  const start = () => { done.current = false; setWrong(false); setTyping(true) }, close = () => { done.current = true; setTyping(false) }
  /** Something that isn't a value stays there to be corrected, unless the user has gone elsewhere. */
  const accept = (leaving: boolean) => {
    if (done.current) return // the field also loses the focus when it's taken away
    const c = control(keys[0]!), now = field.current?.value ?? text, value = c && now.trim() !== text ? typed(scaleKey(keys[0]!, control), c, now) : undefined
    if (value !== undefined) call('set', keys, value)
    if (value !== undefined || leaving || now.trim() === text) close(); else { setWrong(true); field.current?.select() }
  }
  const leave = useRef(accept); leave.current = accept
  useLayoutEffect(() => { // at once, before any key arrives
    if (!typing) return
    field.current?.focus(); field.current?.select()
    // Not left to the field's blur: a window in the background doesn't send it.
    const elsewhere = (e: PointerEvent) => { if (e.target !== field.current) leave.current(true) }
    addEventListener('pointerdown', elsewhere, true)
    return () => removeEventListener('pointerdown', elsewhere, true)
  }, [typing])
  return <span class={`reading${idle ? ' idle' : ''}`} style={style}>
    {idle ? text : <button class="typed" aria-label={name + ' value'} title="Click to type a value" onClick={start}>{text}</button>}
    {children}
    {typing && <input ref={field} class={wrong ? 'wrong' : ''} aria-label={'Type ' + name} aria-invalid={wrong} spellcheck={false} defaultValue={text} onInput={() => setWrong(false)} onBlur={() => accept(true)}
      onKeyDown={e => { if (e.key === 'Enter') accept(false); else if (e.key === 'Escape') close(); else return; e.preventDefault(); e.stopPropagation() }} />}
  </span>
}

/** How a knob looks on a printed panel: the colour of the lettering and marks, and a metal or black cap. Without one it has the app's lit ring. */
export interface KnobStyle { ink: string, metal: boolean }

interface KnobProps { label: string, keys: string[], size?: number, name?: string, look?: KnobStyle
  centered?: boolean
  /** Reads L, C or R, and catches at the centre. */
  pan?: boolean
  /** Catches at the centre, where it means zero. */
  catches?: boolean
  /** What its two ends mean. */
  ends?: [string, string]
  /** Why it does nothing, shown dimmed while the pedal gives it no value ("--"). */
  idle?: string }

/** A rotary control bound to one or more linked pedal controls. Drag up or down to turn it. */
export function Knob({ label, keys, size = 58, name = label, look, centered = false, pan = false, catches = pan, ends, idle }: KnobProps) {
  const drag = useDrag(keys, (value, dx, dy, fine) => {
    const keep = Math.min(Math.max(value + (dx + dy) / 190 * (fine ? 0.15 : 1), 0), 1)
    return { keep, send: catches && !fine && Math.abs(keep - 0.5) < 0.015 ? 0.5 : keep }
  })
  const c = control(keys[0]!)
  if (!c) return null
  const off = idle !== undefined && shown(c) === '--', reading = off ? idle : pan ? side(c) : shown(c), small = size < 30
  return <div class={`knob${look ? ' printed' : ''}`} style={{ minWidth: size + (small ? 14 : 18), gap: look ? 0 : size < 40 ? 2 : 5, color: look?.ink }}>
    {label && <span class="knob-label" style={{ fontSize: look ? 10.5 : small ? 10 : 11 }}>{label}</span>}
    <div class={`turns${off ? ' idle' : ''}`} title={`${name}. Drag up or down. Hold Shift for fine control.`} {...slider(name, keys, c.normalized, reading)} {...drag}>
      <KnobFace value={c.normalized} size={size + 16} centered={centered} look={look} />
    </div>
    <Reading name={name} keys={keys} text={reading} idle={off} style={{ fontSize: !look && small ? 9.5 : 11, minWidth: ends && size + 16 }}>
      {ends?.map((e, i) => <small key={i} style={{ left: i ? size * 0.86 + 16 : size * 0.14 }}>{e}</small>)}
    </Reading>
  </div>
}

function KnobFace({ value, size, centered, look }: { value: number, size: number, centered: boolean, look?: KnobStyle }) {
  return <Canvas width={size} height={size} deps={[value, centered, look?.ink, look?.metal]} draw={(c, sharp) => {
    const mid = size / 2, outer = mid - 1, r = outer - (look ? Math.max(7, outer * 0.17) : 8)
    const angle = (v: number) => (135 + 270 * v) * Math.PI / 180
    const at = (v: number, radius: number) => [mid + Math.cos(angle(v)) * radius, mid + Math.sin(angle(v)) * radius] as const
    const disc = (radius: number, dy = 0) => { c.beginPath(); c.arc(mid, mid + dy, radius, 0, 7) }
    const line = (v: number, from: number, to: number, style: string, width: number) => { c.beginPath(); c.moveTo(...at(v, from)); c.lineTo(...at(v, to)); c.strokeStyle = style; c.lineWidth = width; c.stroke() }
    const arc = (a: number, b: number, style: string, width: number) => { c.beginPath(); c.arc(mid, mid, outer - 2, angle(Math.min(a, b)), angle(Math.max(a, b))); c.strokeStyle = style; c.lineWidth = width; c.stroke() }
    const blurred = (radius: number, draw: () => void) => { c.save(); c.filter = `blur(${radius * sharp}px)`; draw(); c.restore() }

    if (look) for (let i = 0; i <= 10; i++) {
      const major = i % 5 === 0
      c.globalAlpha = major ? 1 : 0.75
      line(i / 10, r + 2.5, outer - (major ? 0 : 1.5), look.ink, major ? 1.8 : 1.1)
      c.globalAlpha = 1
    } else {
      c.lineCap = 'round'
      arc(0, 1, 'rgb(0 0 0 / 0.55)', 3.5)
      const from = centered ? 0.5 : 0
      if (Math.abs(value - from) > 0.001) { blurred(3, () => arc(from, value, 'rgb(255 168 66 / 0.6)', 4)); arc(from, value, amber, 3) }
      c.lineCap = 'butt'
    }
    blurred(4, () => { disc(r, 4); c.fillStyle = 'rgb(0 0 0 / 0.65)'; c.fill() })
    // Skirt with grip notches that turn with the value.
    const skirt = c.createLinearGradient(0, mid - r, 0, mid + r)
    skirt.addColorStop(0, white(0.36)); skirt.addColorStop(1, white(0.09))
    disc(r); c.fillStyle = skirt; c.fill()
    for (let i = 0; i < 30; i++) line(value + i / 30 * 360 / 270, r - 0.5, r * 0.84, 'rgb(0 0 0 / 0.5)', 1.4)
    // Brushed metal cap.
    const cap = r * 0.76, metal = c.createConicGradient(-Math.PI / 3, mid, mid)
    const shine = look && !look.metal ? [0.10, 0.19, 0.11, 0.08, 0.16, 0.10, 0.07, 0.14, 0.10] : [0.30, 0.62, 0.34, 0.24, 0.52, 0.30, 0.20, 0.44, 0.30]
    shine.forEach((s, i) => metal.addColorStop(i / 8, `rgb(${s * 263} ${s * 252} ${s * 240})`))
    disc(cap); c.fillStyle = metal; c.fill()
    c.strokeStyle = 'rgb(0 0 0 / 0.6)'; c.lineWidth = 1; c.stroke()
    const rim = c.createLinearGradient(0, mid - cap, 0, mid)
    rim.addColorStop(0, 'rgb(255 255 255 / 0.45)'); rim.addColorStop(1, 'rgb(255 255 255 / 0)')
    disc(cap - 1); c.strokeStyle = rim; c.lineWidth = 0.8; c.stroke()
    c.lineCap = 'round'
    line(value, cap * 0.38, r * 0.95, 'rgb(0 0 0 / 0.6)', 4.5)
    line(value, cap * 0.38, r * 0.95, cream, 2.4)
  }} />
}
