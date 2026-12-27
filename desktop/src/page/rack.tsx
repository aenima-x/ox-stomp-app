import type { ComponentChildren } from 'preact'
import { amount, indexOf, isOn, milliseconds, shown } from '../app/controls.ts'
import { Canvas, Scale, useSize } from './canvas.tsx'
import { Knob, type KnobStyle } from './knob.tsx'
import { Lamp } from './parts.tsx'
import { call, control } from './store.ts'

/** The rack's design size. Like the console, it is laid out at it and zoomed whole. */
const full = { width: 828, height: 368 }, inside = full.width - 32

/** A wooden rack holding one unit between two vents. `turn` is how its screws were left. */
function Rack({ unit, height, turn, children }: { unit: string, height: number, turn: number, children: ComponentChildren }) {
  const [ref, size] = useSize<HTMLDivElement>(), k = Math.min(size.width / full.width, size.height / full.height), vent = (full.height - 18 - height) / 2
  return <div class="page"><div class="rack-space" ref={ref}>
    {k > 0 && <Scale.Provider value={k}><div class="rack" style={{ zoom: k }}>
      <div class="wood" />
      <div class="rails">
        <Vent height={vent} turn={35} />
        <Plate kind={unit} height={height} turn={turn}>{children}</Plate>
        <Vent height={vent} turn={70} />
      </div>
      <div class="wood right" />
    </div></Scale.Provider>}
  </div></div>
}

function Vent({ height, turn }: { height: number, turn: number }) {
  return <Plate kind="vent" height={height} turn={turn} screws={1}>
    <Canvas width={inside} height={height} deps={[]} draw={c => {
      for (let i = 0; i <= Math.floor((inside - 92) / 17); i++) for (const [dy, style] of [[1, 'rgb(255 255 255 / 0.13)'], [0, 'rgb(0 0 0 / 0.9)']] as const) {
        c.beginPath(); c.roundRect(46 + i * 17, 6 + dy, 5.5, height - 12, 2.75); c.fillStyle = style; c.fill()
      }
    }} />
  </Plate>
}

/** A metal front panel with its ears and screws. */
function Plate({ kind, height, turn, screws = 2, children }: { kind: string, height: number, turn: number, screws?: number, children: ComponentChildren }) {
  const ear = (a: number, side: string) => <div class={`ear ${side}`}>{Array.from({ length: screws }, (_, i) => <i key={i} class="screw" style={{ '--turn': `${i ? a * 1.7 + 25 : a}deg` }} />)}</div>
  return <div class={`plate ${kind}`} style={{ height }}>{children}{ear(turn, 'left')}{ear(turn + 110, 'right')}</div>
}

/** Silk-screened lettering. */
const Print = ({ children, size = 9, color, faint = false }: { children: string, size?: number, color?: string, faint?: boolean }) =>
  <span class="print" style={{ fontSize: size, color, opacity: faint ? 0.75 : 1 }}>{children}</span>

/** A small push button with a red light over it: a switch, or one of several (`choice`). */
function RackButton({ label, name = label, on, width = 34, color, choice = false, press }: { label: string, name?: string, on: boolean, width?: number, color?: string, choice?: boolean, press: () => void }) {
  return <button class={`rack-button${on ? ' on' : ''}`} role={choice ? 'radio' : 'switch'} aria-checked={on} aria-label={name} style={{ color }} onClick={press}>
    <span class="seat"><Lamp on={on} size={6.5} red /></span><i class="push" style={{ width }} />{label}
  </button>
}
const RackSwitch = ({ id, ...rest }: { id: string, label: string, name?: string, color?: string }) => {
  const c = control(id)
  return c ? <RackButton {...rest} on={isOn(c)} press={() => call('set', [id], isOn(c) ? 0 : 1)} /> : null
}
/** A group of buttons with one lit, for a control with a few positions. `first`: the position of the first button. */
function RackPick({ title, id, titles, first = 0, width, color }: { title: string, id: string, titles?: string[], first?: number, width?: number, color?: string }) {
  const c = control(id)
  return c ? <div class="pick" role="radiogroup" aria-label={title}>
    <Print color={color}>{title}</Print>
    <div>{(titles ?? c.options).map((t, n) => <RackButton key={n} choice label={t} name={`${title} ${c.options[first + n] ?? t}`} on={first + n === indexOf(c)} width={width} color={color} press={() => call('choose', [id], first + n)} />)}</div>
  </div> : null
}

/** Knobs in a row, evenly spaced: label, control, and what else each needs. */
type Item = [label: string, id: string, more?: { catches?: boolean, ends?: [string, string], idle?: string }]
const RackKnobs = ({ prefix, items, size, look }: { prefix: string, items: Item[], size: number, look: KnobStyle }) =>
  <div class="rack-knobs">{items.map(([label, id, more]) => <div key={id}><Knob label={label} keys={[prefix + id]} size={size} look={look} {...more} /></div>)}</div>
const zero = { catches: true }

// Compressor, after the black-faced FET limiters

const vu: Mark[] = [[0.02, '20'], [0.2, '10'], [0.36, '7'], [0.45, '5'], [0.55, '3'], [0.70, '0'], [0.86, '2'], [0.98, '3']]

export function CompPage() {
  const p = 'MASTER/effect_1/', ratio = control(p + 'ratio'), on = indexOf(control(p + 'meter')) > 0 // its meter's switch is its power
  return <Rack unit="comp" height={226} turn={15}>
    <RackKnobs prefix={p} size={82} look={{ ink: '#ededed', metal: true }} items={[['INPUT', 'input', { ends: ['OFF', 'MAX'] }], ['OUTPUT', 'output', { ends: ['OFF', 'MAX'] }], ['ATTACK', 'attack', { ends: ['SLOW', 'FAST'] }], ['RELEASE', 'release', { ends: ['SLOW', 'FAST'] }]]} />
    <div class="ratio" role="radiogroup" aria-label="Ratio">
      <Print size={10}>Ratio</Print>
      {ratio?.options.map((t, i) => <button key={t} role="radio" aria-checked={i === indexOf(ratio)} aria-label={`Ratio ${t}`} class={i === indexOf(ratio) ? 'on' : ''} onClick={() => call('choose', [p + 'ratio'], i)}>
        <span>{t.replace(':1', '')}</span><i class="push" /><Lamp on={i === indexOf(ratio)} size={6.5} red />
      </button>).reverse()}
    </div>
    <div class="unit-side">
      <Meter width={168} height={112} title="VU" marks={vu} value={0.70} red={0.70} lit={on} />
      <div class="unit-name" style={{ width: 160 }}>
        <div><Print size={15}>1176</Print><Print size={8.5} faint>Compressor</Print></div>
        <RackButton label="ON" name="Compressor" on={on} press={() => call('setCompressor', !on)} />
      </div>
    </div>
  </Rack>
}

type Mark = [at: number, text: string]
/** A moving-coil meter. `value` runs from 0 to 1 along the scale; from `red` on, the scale is red. */
function Meter({ width, height, title, marks, value, lit, red = 2 }: { width: number, height: number, title: string, marks: Mark[], value: number, lit: boolean, red?: number }) {
  return <Canvas width={width} height={height} deps={[value, lit, document.fonts.status]} draw={c => {
    const edge = 7, w = width - 14, h = height - 14, mid = width / 2, bottom = height - edge, ink = '#1a1a1a', hot = '#b8140d'
    const box = c.createLinearGradient(0, 0, 0, height)
    box.addColorStop(0, '#383838'); box.addColorStop(1, '#0a0a0a')
    c.beginPath(); c.roundRect(0.5, 0.5, width - 1, height - 1, 5); c.fillStyle = box; c.fill(); c.strokeStyle = '#000'; c.lineWidth = 1; c.stroke()
    const light = c.createRadialGradient(mid, edge + 8, 0, mid, edge + 8, w * 0.75)
    light.addColorStop(0, lit ? '#ffedb8' : '#8f8773'); light.addColorStop(1, lit ? '#f2c778' : '#66604f')
    c.beginPath(); c.roundRect(edge, edge, w, h, 3); c.fillStyle = light; c.fill(); c.clip()
    const pivot = bottom + h * 0.28, r = h * 0.93, angle = (v: number) => (-46 + 92 * v) * Math.PI / 180
    const at = (v: number, radius: number) => [mid + Math.sin(angle(v)) * radius, pivot - Math.cos(angle(v)) * radius] as const
    const arc = (from: number, to: number, style: string, line: number) => { c.beginPath(); c.arc(mid, pivot, r, angle(from) - Math.PI / 2, angle(to) - Math.PI / 2); c.strokeStyle = style; c.lineWidth = line; c.stroke() }
    const line = (v: number, from: number, to: number, style: string, thick: number, shift = 0) => { const a = at(v, from), b = at(v, to); c.beginPath(); c.moveTo(a[0] + shift, a[1] + shift); c.lineTo(b[0] + shift, b[1] + shift); c.strokeStyle = style; c.lineWidth = thick; c.stroke() }
    arc(0, Math.min(red, 1), ink, 1.2)
    if (red < 1) arc(red, 1, hot, 3)
    c.textAlign = 'center'; c.textBaseline = 'middle'
    for (const [v, text] of marks) {
      line(v, r, r + 5, v >= red ? hot : ink, 1.1)
      c.fillStyle = v >= red ? hot : ink; c.font = "600 8.5px 'Inter Variable'"; c.fillText(text, ...at(v, r + 11))
    }
    c.fillStyle = ink; c.font = "700 9.5px 'Inter Variable'"; c.fillText(title, mid, bottom - 17)
    line(value, r * 0.3, r + 3, 'rgb(0 0 0 / 0.22)', 1.6, 2)
    line(value, r * 0.3, r + 3, '#000', 1.3)
    c.fillStyle = '#141414'; c.fillRect(edge, bottom - 7, w, 7)
    c.beginPath(); c.moveTo(edge, edge); c.lineTo(edge + w * 0.55, edge); c.lineTo(edge + w * 0.2, bottom); c.lineTo(edge, bottom); c.fillStyle = 'rgb(255 255 255 / 0.09)'; c.fill()
  }} />
}

// Delay, after the blue digital delays of the eighties

const accent = '#facc59', phases = ['0°', '90°', '180°']

export function DelayPage() {
  const p = 'MASTER/effect_2/', look = { ink: '#ededE0', metal: false }, on = isOn(control(p + 'power')), text = (id: string) => { const c = control(p + id); return c ? shown(c) : '' }
  return <Rack unit="delay" height={304} turn={48}>
    <div class="row">
      <div class="delay-name"><Print color={accent}>Stereo</Print><Print size={12}>Digital Delay</Print></div>
      <div class="glass digits"><Digits label="A" text={text('delay_a')} on={on} /><Digits label="B" text={text('delay_b')} on={on} /></div>
      <Echoes a={milliseconds(text('delay_a'))} b={milliseconds(text('delay_b'))} feedback={text('recirc')} on={on} />
      <div class="buttons">
        <RackSwitch id={p + 'link'} label="TIME LINK" name="Link Time A and Time B" />
        {/* The tempo can't be set, so this is only offered to turn it off when a preset brings it on. */}
        {isOn(control(p + 'sync')) && <RackSwitch id={p + 'sync'} label="SYNC" name="Sync to tempo" />}
        <RackSwitch id={p + 'power'} label="ON" name="Delay" color={accent} />
      </div>
    </div>
    <hr />
    <div class="row">
      <RackKnobs prefix={p} size={46} look={look} items={[['TIME A', 'delay_a'], ['TIME B', 'delay_b'], ['FEEDBACK', 'recirc', zero], ['MIX', 'mix', zero], ['LEVEL', 'level', zero]]} />
      <RackPick title="Mode" id={p + 'mode'} color={accent} width={36} titles={['Dual', 'Crossover', 'Ping Pong', 'Chorus', 'Flanger']} />
    </div>
    <hr />
    <div class="row">
      <RackKnobs prefix={p} size={34} look={look} items={[['LOW CUT', 'hi_pass'], ['HIGH CUT', 'lo_pass'], ['PAN A', 'pan_a', zero]]} />
      <RackSwitch id={p + 'pan_link'} label="PAN LINK" name="Link Pan A and Pan B" />
      <RackKnobs prefix={p} size={34} look={look} items={[['PAN B', 'pan_b', zero], ['MOD RATE', 'rate'], ['MOD DEPTH', 'depth', { idle: 'Rate off' }]]} />
      {/* One control with six positions: two waves, each with three phases between the left and right sides. Like the depth, it does nothing with the rate off. */}
      <div class="waves" style={{ opacity: text('rate').toUpperCase() === 'OFF' ? 0.45 : 1 }}>
        <RackPick title="LFO Sine" id={p + 'lfo'} color={accent} titles={phases} width={30} />
        <RackPick title="LFO Triangle" id={p + 'lfo'} color={accent} titles={phases} first={3} width={30} />
      </div>
    </div>
  </Rack>
}

const glow = (a: number) => `rgb(255 43 26 / ${a})`
const segments: Record<string, number[]> = { 0: [0, 1, 2, 3, 4, 5], 1: [1, 2], 2: [0, 1, 6, 4, 3], 3: [0, 1, 6, 2, 3], 4: [5, 6, 1, 2], 5: [0, 5, 6, 2, 3], 6: [0, 5, 4, 3, 2, 6], 7: [0, 1, 2], 8: [0, 1, 2, 3, 4, 5, 6], 9: [0, 1, 2, 3, 5, 6], '-': [6] }
/** Both ends of each segment, in a digit 11 wide and 26 high. */
const strokes = [[1.5, 0, 9.5, 0], [11, 1.5, 11, 11.5], [11, 14.5, 11, 24.5], [1.5, 26, 9.5, 26], [0, 14.5, 0, 24.5], [0, 1.5, 0, 11.5], [1.5, 13, 9.5, 13]] as const

/** A delay time in seven-segment digits, dimmed while the delay is off. Anything that isn't a number is written out. */
function Digits({ label, text, on }: { label: string, text: string, on: boolean }) {
  const [number = '', unit = ''] = text.split(/\s+/, 2), side = { color: glow(on ? 0.8 : 0.4) }
  return <div class="time" aria-hidden="true">
    <b style={side}>{label}</b>
    {/^[-\d.]+$/.test(number) ? <><Canvas width={68} height={28} deps={[number, on]} draw={(c, sharp) => {
      const digit = (character: string, slot: number, strength: number) => {
        const place = (x: number, y: number) => [slot * 17 + 3.5 + x - y * 0.08, y + 1] as const // slightly slanted
        c.beginPath()
        for (const s of segments[character] ?? []) { const [ax, ay, bx, by] = strokes[s]!; c.moveTo(...place(ax, ay)); c.lineTo(...place(bx, by)) }
        c.strokeStyle = glow(strength); c.lineWidth = 2.6; c.lineCap = 'round'; c.stroke()
      }
      for (let i = 0; i < 4; i++) digit('8', i, 0.07)
      let slot = Math.max(4 - number.replaceAll('.', '').length, 0) // right-aligned over unlit places
      for (const n of number) {
        if (n === '.') { c.beginPath(); c.arc(slot * 17 - 2.1, 26.5, 1.5, 0, 7); c.fillStyle = glow(on ? 1 : 0.4); c.fill(); continue }
        if (on) { c.save(); c.filter = `blur(${3 * sharp}px)`; digit(n, slot, 0.6); c.restore() }
        digit(n, slot++, on ? 1 : 0.4)
      }
    }} /><b class="unit" style={side}>{unit}</b></> : <span class="words" style={{ color: glow(on ? 1 : 0.4) }}>{text}</span>}
  </div>
}

/**
 * The echoes of both sides fading over three seconds, from the delay time and feedback the pedal reports.
 * The feedback comes as the time to fade away, or in the short modes (chorus and flanger) as a percentage. Below zero it is inverted.
 */
function Echoes({ a, b, feedback, on }: { a: number, b: number, feedback: string, on: boolean }) {
  const [ref, { width, height }] = useSize<HTMLDivElement>()
  return <div class="glass echoes" ref={ref} aria-hidden="true">{width > 0 && <Canvas width={width} height={height} deps={[a, b, feedback, on, document.fonts.status]} draw={c => {
    const strength = Math.abs(amount(feedback) ?? 0), span = 3000, mid = height / 2, room = mid - 7
    const fade = (n: number, time: number) => feedback.includes('%') ? Math.min(strength / 100, 1) ** (n - 1) : 10 ** (-3 * (n - 1) * time / 1000 / Math.max(strength, 0.05))
    // Side A above, side B below, and how much time the whole width covers.
    c.font = "700 8px 'Inter Variable'"; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillStyle = glow(on ? 0.7 : 0.4)
    c.fillText('A', 9, mid - 10); c.fillText('B', 9, mid + 10); c.fillText('3 s', width - 13, mid)
    const bar = (t: number, level: number, up: boolean, light: number) => {
      const h = Math.max(level * room, 0.8), x = 20 + t / span * (width - 46)
      c.fillStyle = glow(light * (on ? 1 : 0.4)); c.fillRect(x - 1.3, up ? mid - 1 - h : mid + 1, 2.6, h)
    }
    bar(0, 1, true, 1); bar(0, 1, false, 1)
    for (const [time, up] of [[a, true], [b, false]] as const) if (time > 5) for (let n = 1; n <= 120 && n * time < span; n++) bar(n * time, 0.9 * fade(n, time), up, 0.8)
  }} />}</div>
}

// Reverb, after the remote controls of the big studio plates

export function ReverbPage() {
  const p = 'MASTER/effect_3/', look = { ink: '#1a1d1c', metal: false }, time = amount(control(p + 'reverb_time')?.text) ?? 0, scale = (s: number) => 0.02 + 0.16 * s
  return <Rack unit="reverb" height={270} turn={80}>
    <div class="unit-side">
      <Meter width={176} height={122} title="SECONDS" marks={[0, 1, 2, 3, 4, 5, 6].map(s => [scale(s), String(s)])} value={scale(Math.min(time, 6))} lit={isOn(control(p + 'power'))} />
      <div class="unit-name" style={{ width: 170 }}>
        <div><Print size={15}>Plate</Print><Print size={8.5} faint>Reverberation</Print></div>
        <RackSwitch id={p + 'power'} label="ON" name="Reverb" />
      </div>
    </div>
    <div class="groove" />
    <div class="reverb-knobs">
      <div class="row">
        <RackKnobs prefix={p} size={62} look={look} items={[['DECAY', 'reverb_time'], ['PRE-DELAY', 'pre_delay'], ['MIX', 'mix', { ends: ['DRY', 'WET'] }]]} />
        <RackPick title="Plate" id={p + 'plate_a_b_c'} />
      </div>
      <div class="row">
        <RackKnobs prefix={p} size={34} look={look} items={[['BASS', 'bass', zero], ['TREBLE', 'treble', zero], ['WIDTH', 'width'], ['BALANCE', 'balance', zero], ['MOD RATE', 'mod_rate'], ['DEPTH', 'mod_depth']]} />
        <RackPick title="Low cut" id={p + 'input_filter'} />
      </div>
    </div>
  </Rack>
}
