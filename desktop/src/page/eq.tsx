import { useEffect, useRef, useState } from 'preact/hooks'
import { amount, isOn } from '../app/controls.ts'
import { bandNames, bands, cutResponse, freqAt, freqPosition, gainAt, gainPosition, graph, qAt, response, type Band, type Shape } from '../app/eq.ts'
import { Canvas, useSize } from './canvas.tsx'
import { Knob } from './knob.tsx'
import { KeyRow, LampKey, Panel } from './parts.tsx'
import { call, control, equalizers, look, show, type EQTarget } from './store.ts'

const toggle = (keys: string[]) => (on: boolean) => call('set', keys, on ? 1 : 0)

export function EQPage() {
  const { title, prefixes } = equalizers[look.eqTarget], targets = Object.keys(equalizers) as EQTarget[]
  const k = (id: string) => prefixes.map(p => p + id), lit = (id: string) => isOn(control(prefixes[0] + id))
  const column = (name: string, power: string, enable: string, knobs: preact.ComponentChildren) => <div class="band">
    <header><h3>{name}</h3><LampKey name={power} on={lit(enable)} turn={toggle(k(enable))} /></header>
    <div class="band-knobs">{knobs}</div>
  </div>
  return <div class="page">
    <Panel title={`${title} equalizer`} trailing={<div class="eq-choice">
      <KeyRow label="Equalizer" width={270} options={targets.map(t => equalizers[t].title)} index={targets.indexOf(look.eqTarget)} choose={i => show({ eqTarget: targets[i]! })} />
      <LampKey name={`${title} EQ`} caption="EQ on" on={lit('master_enable')} turn={toggle(k('master_enable'))} />
    </div>}>
      <EQGraph prefixes={prefixes} />
      <div class="bands">
        {bandNames.map(b => column(bands[b].title, bands[b].title, b + '_enable', <>
          <Knob label="Freq" keys={k(b + '_freq')} size={26} name={bands[b].title + ' frequency'} />
          <Knob label="Gain" keys={k(b + '_gain')} size={26} centered name={bands[b].title + ' gain'} />
          <Knob label="Q" keys={k(b + '_q')} size={26} name={bands[b].title + ' Q'} />
        </>))}
        <div class="band cuts">
          {([['Low', 'lc'], ['High', 'hc']] as const).map(([name, id]) => column(name, name + ' cut', id + '_enable', <Knob label="Cut" keys={k(id + '_freq')} size={26} name={name + ' cut frequency'} />))}
        </div>
      </div>
    </Panel>
  </div>
}

interface Point { band: Band, x: number, y: number }

/**
 * The combined shape of the bands, with a point for each that can be dragged: sideways for frequency, up and down for gain.
 * Scrolling or pinching over a point changes its Q, and a double click turns the band on or off.
 * The curve is computed from the settings, not measured.
 */
function EQGraph({ prefixes }: { prefixes: string[] }) {
  const [ref, { width, height }] = useSize<HTMLDivElement>()
  const [held, hold] = useState<Band | undefined>() // under the pointer, or being dragged
  // `x`, `y`: where the dragged point really is, before it catches at 0 dB.
  const drag = useRef<{ band: Band, x: number, y: number, fromX: number, fromY: number, keys: string[] } | null>(null)
  const read = (id: string) => control(prefixes[0] + id), keys = (id: string) => prefixes.map(p => p + id), active = (b: Band) => isOn(read(b + '_enable'))

  const shape = (b: Band): Shape | undefined => {
    const f = read(b + '_freq'), g = read(b + '_gain'), q = read(b + '_q'), shelf = (b === 'lf' || b === 'hf') && isOn(read(b + '_shelf_enable'))
    return f && g && q && { freq: freqAt(b, f.normalized), gain: gainAt(g.normalized), q: qAt(q.normalized), shelf: !shelf ? 0 : b === 'lf' ? -1 : 1 }
  }
  const point = (b: Band): Point | undefined => { const s = shape(b); return s && { band: b, x: graph.x(s.freq, width), y: graph.y(s.gain, height) } }
  /** Where the points are drawn: those on top of each other are moved apart, so that all can be seen and picked up. */
  const points = () => {
    const all = bandNames.flatMap(b => point(b) ?? []).sort((a, b) => a.x - b.x || bands[a.band].low - bands[b.band].low), dragged = drag.current?.band
    for (let i = 1; i < all.length; i++) {
      const a = all[i - 1]!, b = all[i]!, need = 20 - (b.x - a.x)
      if (need <= 0 || Math.abs(a.y - b.y) >= 18) continue
      a.x -= dragged === a.band ? 0 : dragged === b.band ? need : need / 2 // the one being dragged stays under the pointer
      b.x += dragged === b.band ? 0 : dragged === a.band ? need : need / 2
    }
    return all
  }
  const nearest = (e: MouseEvent) => {
    const r = ref.current!.getBoundingClientRect(), x = e.clientX - r.x, y = e.clientY - r.y
    return points().map(p => ({ band: p.band, far: Math.hypot(p.x - x, p.y - y) })).filter(p => p.far < 26).sort((a, b) => a.far - b.far)[0]?.band
  }

  const release = () => { const d = drag.current; drag.current = null; if (d) call('setEditing', d.keys, false) }
  useEffect(() => release, [])
  const hands = {
    onPointerDown(e: PointerEvent) {
      const b = nearest(e), p = b && point(b)
      if (e.button !== 0 || drag.current || !p) return
      ;(e.currentTarget as Element).setPointerCapture(e.pointerId)
      drag.current = { ...p, fromX: e.clientX, fromY: e.clientY, keys: [...keys(b + '_freq'), ...keys(b + '_gain')] }
      hold(b)
      call('setEditing', drag.current.keys, true)
    },
    onPointerMove(e: PointerEvent) {
      const d = drag.current
      if (!d) { hold(nearest(e)); return }
      if (e.clientX === d.fromX && e.clientY === d.fromY) return
      const fine = e.shiftKey || e.altKey, k = fine ? 0.15 : 1
      d.x += (e.clientX - d.fromX) * k; d.y += (e.clientY - d.fromY) * k
      d.fromX = e.clientX; d.fromY = e.clientY
      if (!active(d.band)) call('set', keys(d.band + '_enable'), 1)
      const g = graph.gain(d.y, height)
      call('set', keys(d.band + '_freq'), freqPosition(d.band, graph.freq(d.x, width)))
      call('set', keys(d.band + '_gain'), gainPosition(Math.abs(g) < 0.4 && !fine ? 0 : g))
    },
    onPointerUp: release, onLostPointerCapture: release,
    onPointerLeave() { if (!drag.current) hold(undefined) },
    onDblClick(e: MouseEvent) { const b = nearest(e); if (b) call('set', keys(b + '_enable'), active(b) ? 0 : 1) },
    onWheel(e: WheelEvent) {
      const b = drag.current?.band ?? nearest(e), q = b && read(b + '_q')
      if (!q) return
      e.preventDefault()
      // A mouse wheel turns in notches of 120; anything else is a trackpad. Pinching arrives as a wheel with Ctrl, and Shift turns it sideways.
      const { wheelDeltaY, wheelDeltaX } = e as WheelEvent & { wheelDeltaY: number, wheelDeltaX: number }, turned = wheelDeltaY || wheelDeltaX
      const by = turned && turned % 120 === 0 ? turned / 120 * 0.04 : e.ctrlKey ? e.deltaY * 0.005 : -(e.deltaY || e.deltaX) * 0.0025
      call('set', keys(b + '_q'), Math.min(Math.max(q.normalized + by * (e.shiftKey || e.altKey ? 0.15 : 1), 0), 1))
    },
  }

  const enabled = isOn(read('master_enable')), dragging = !!drag.current, all = points().map(p => ({ ...p, on: active(p.band) }))
  const shapes = bandNames.filter(active).flatMap(b => shape(b) ?? []), cut = (id: string) => isOn(read(id + '_enable')) ? amount(read(id + '_freq')?.text) : undefined, low = cut('lc'), high = cut('hc')

  const caption = () => {
    const v = held && shape(held)
    if (!v) return null
    const f = v.freq < 1000 ? `${v.freq.toFixed(0)} Hz` : `${(v.freq / 1000).toFixed(2)} kHz`, g = Math.abs(v.gain) < 0.05 ? 0 : v.gain
    const q = v.shelf === 0 ? `Q ${v.q.toFixed(2)}` : `Q ${((read(held + '_q')?.normalized ?? 0) * 100).toFixed(0)} %`
    return <span class="caption">{[bands[held].title, f, `${g < 0 ? '-' : '+'}${Math.abs(g).toFixed(1)} dB`, q, ...active(held) ? [] : ['off']].join('   ')}</span>
  }

  // The knobs below do the same for the keyboard and for screen readers.
  return <div class={`graph${held ? ' over' : ''}`} ref={ref} aria-hidden="true" title={held ? undefined : 'Drag a point to set its frequency and gain. Scroll over it to change its Q. Double-click to turn the band on or off.'} {...hands}>
    {width > 0 && <Canvas width={width} height={height} deps={[JSON.stringify([all, shapes, low, high, enabled, held, dragging]), document.fonts.status]} draw={(c, sharp) => {
      const color = (a: number) => enabled ? `rgb(255 168 66 / ${a})` : `rgb(158 148 133 / ${a})`, dim = '#9e9485'
      const tint = (b: Band, a = 1) => `color-mix(in srgb, color-mix(in srgb, ${bands[b].color} ${enabled ? 100 : 40}%, ${dim}) ${a * 100}%, transparent)`
      const write = (t: string, x: number, y: number) => { c.fillStyle = dim; c.font = "9px 'Inter Variable'"; c.textAlign = 'left'; c.textBaseline = 'middle'; c.fillText(t, x, y) }
      if (dragging && held) { // as far as this band reaches
        const from = graph.x(bands[held].low, width)
        c.fillStyle = tint(held, 0.09); c.fillRect(from, 0, graph.x(bands[held].high, width) - from, height)
      }
      for (const f of [50, 100, 200, 500, 1000, 2000, 5000, 10000]) {
        const x = graph.x(f, width)
        c.fillStyle = 'rgb(255 255 255 / 0.05)'; c.fillRect(x, 0, 1, height)
        write(f < 1000 ? String(f) : `${f / 1000}k`, x + 3, height - 9)
      }
      for (const d of [-18, -12, -6, 0, 6, 12, 18]) {
        const y = graph.y(d, height)
        c.fillStyle = `rgb(255 255 255 / ${d === 0 ? 0.16 : 0.05})`; c.fillRect(0, y, width, 1)
        if (d % 12 === 0) write(d > 0 ? `+${d}` : String(d), 6, y - 7)
      }
      const total = (f: number) => shapes.reduce((sum, s) => sum + response(s, f), 0) + (low ? cutResponse(low, f) : 0) + (high ? cutResponse(f, high) : 0)
      const line = new Path2D()
      for (let x = 0; x <= width + 2; x += 2) line.lineTo(x, graph.y(Math.min(Math.max(total(graph.freq(x, width)), -60), 60), height))
      const area = new Path2D(line), middle = graph.y(0, height)
      area.lineTo(width + 2, middle); area.lineTo(0, middle); area.closePath()
      c.fillStyle = color(enabled ? 0.2 : 0.08); c.fill(area)
      if (enabled) { c.save(); c.filter = `blur(${4 * sharp}px)`; c.strokeStyle = color(0.7); c.lineWidth = 4; c.stroke(line); c.restore() }
      c.strokeStyle = color(enabled ? 1 : 0.6); c.lineWidth = 2; c.stroke(line)

      for (const p of all) {
        const r = held === p.band ? 10.5 : 8.5, circle = (radius: number) => { c.beginPath(); c.arc(p.x, p.y, radius, 0, 7) }
        if (held === p.band) { circle(r + 3); c.strokeStyle = tint(p.band, 0.6); c.lineWidth = 1.5; c.stroke() }
        circle(r); c.fillStyle = p.on ? tint(p.band) : '#0d0b0b'; c.fill()
        c.strokeStyle = p.on ? 'rgb(0 0 0 / 0.5)' : tint(p.band); c.lineWidth = p.on ? 1 : 1.4; c.stroke()
        c.fillStyle = p.on ? '#000' : tint(p.band); c.font = "800 10.5px 'Nunito Variable'"; c.textAlign = 'center'; c.textBaseline = 'middle'
        c.fillText(String(bandNames.indexOf(p.band) + 1), p.x, p.y + 0.5)
      }
    }} />}
    {caption()}
  </div>
}
