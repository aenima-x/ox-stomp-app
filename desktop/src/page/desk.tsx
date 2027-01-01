import { indexOf, isMuted, isOn, muteOf, shown } from '../app/controls.ts'
import { Canvas, Scale } from './canvas.tsx'
import { micArt, micName, micNotes, roomArt, roomMics, roomNotes, type Note } from './gear.ts'
import { Knob, slider, useDrag, Reading } from './knob.tsx'
import { Chevron, Chooser, Info, InfoMark, Lamp, Logo } from './parts.tsx'
import { call, control, equalizers, look, pedal, show, type EQTarget, type Tab } from './store.ts'

/** The console's design size. It is laid out at it and zoomed whole, so it keeps its proportions in any window. */
const full = { width: 942, height: 337 }, least = 309 // fits the narrowest window

/** As tall as the width can fill, as long as the pages above keep enough room. */
export const deskHeight = (space: { width: number, height: number }) =>
  Math.max(least, Math.min(space.width / full.width * full.height, space.height - 398, space.height * 0.47))

const ink = '#1c1c1c', printed = { ink, metal: true }
const toggle = (keys: string[], on: boolean) => call('set', keys, on ? 1 : 0)

/** The mixer: a small console with wooden ends, one strip per channel, always visible under the pages. */
export function Desk({ height }: { height: number }) {
  const k = height / full.height, sides = ['AUX 3/', 'AUX 4/'], room = indexOf(control('AUX 3/effect_0/room_mic'))
  return <div class="desk-area" style={{ height }}>
    <Scale.Provider value={k}>
      <div class="desk" style={{ zoom: k }}>
        <div class="wood" />
        <div class="bed">
          {([0, 1] as const).map(i => {
            const p = `AUX ${i + 1}/`, mic = pedal!.mics[i], mics = control(p + 'effect_0/mic')?.options ?? []
            return <Strip key={i} title={`Mic ${i + 1}`} target={i === 0 ? 'mic1' : 'mic2'} outputs={[p]} pan={['Pan', [p + 'out/pan']]} picture={micArt[mic]} note={micNotes[mics[mic] ?? '']}
              chooser={<Chooser label={`mic ${i + 1}`} options={mics.map(micName)} index={mic} choose={n => call('setMic', i, n)} />}>
              <CapSwitch art="switch_off_axis" name={`Mic ${i + 1} off axis`} keys={[p + 'effect_0/axis']} inverted />
              <CapSwitch art="switch_lo_cut" name={`Mic ${i + 1} low cut`} keys={[p + 'effect_0/hp']} />
            </Strip>
          })}
          <Strip title="Room" target="room" outputs={sides} pan={['Balance', sides.map(s => s + 'effect_0/room_balance')]} picture={roomArt[room]} note={roomNotes[room]}
            chooser={<Chooser label="room mic" options={roomMics} index={room} choose={n => call('choose', sides.map(s => s + 'effect_0/room_mic'), n)} />}>
            <CapSwitch art="switch_damp" name="Room damping" keys={sides.map(s => s + 'effect_0/room_damp')} />
            <CapSwitch art="switch_lo_cut" name="Room low cut" keys={sides.map(s => s + 'effect_0/room_hp')} />
          </Strip>
          <Master />
        </div>
        <div class="wood right" />
      </div>
    </Scale.Provider>
  </div>
}

type Children = preact.ComponentChildren
/** One channel: its mic, fader, pan and switches. The room is two linked outputs. */
function Strip({ title, target, outputs, pan, chooser, picture, note, children }: { title: string, target: EQTarget, outputs: string[], pan: [string, string[]], chooser: Children, picture?: string, note?: Note, children: Children }) {
  const channels = outputs.map(o => o.slice(0, -1)), first = channels[0]!, silent = isOn(control(muteOf(first))), muted = isMuted(pedal!, first), solo = pedal!.solo.includes(first), { prefixes } = equalizers[target], power = prefixes.map(p => p + 'master_enable')
  const portrait = `portrait${silent ? ' muted' : ''}`, photo = picture && <img src={`art/gear/front_${picture}.png`} alt="" draggable={false} />
  return <div class="strip">
    <div class="strip-body">
      {chooser}
      <div class="strip-row">
        {note ? <Info id={`about-${target}`} name={`About ${title === 'Room' ? 'room mic' : title.toLowerCase()}`} note={note} look={portrait} above>{photo}<InfoMark size={11} /></Info> : <div class={portrait}>{photo}</div>}
        <Fader label={`${title} volume`} keys={outputs.map(o => o + 'out/gain')} dark={silent} />
        <div class="strip-side">
          <Knob label={pan[0]} keys={pan[1]} size={34} pan name={`${title} ${pan[0].toLowerCase()}`} look={printed} />
          <div class="caps">
            <EffectKey label="EQ" name={`${title} equalizer`} on={isOn(control(power[0]!))} showing={look.tab === 'eq' && look.eqTarget === target} turn={on => toggle(power, on)} open={() => show({ eqTarget: target, tab: 'eq' })} />
            {children}
            <PictureCap art="switch_mute" name={`${title} mute`} on={muted} turn={on => call('setMute', channels, on)} />
            <PictureCap art="switch_solo" name={`${title} solo`} on={solo} turn={on => call('setSolo', channels, on)} />
          </div>
        </div>
      </div>
    </div>
    <div class="tape">{title}</div>
  </div>
}

/** Output level, bypass and the effects, which all work on the whole mix. They are listed in the order the sound goes through them. */
function Master() {
  const on = !pedal!.bypassed, eq = ['MASTER/effect_0/master_enable']
  const power = (label: string, key: string, tab: Tab) =>
    <EffectKey label={label.toUpperCase()} name={label} on={isOn(control(key))} showing={look.tab === tab} turn={on => toggle([key], on)} open={() => show({ tab })} />
  return <div class="strip master">
    <div class="strip-body">
      <div class="strip-row">
        <Fader label="Output" keys={['MASTER/out/gain']} dark={!on} />
        <div class="master-side">
          <button class="power" role="switch" aria-label="Pedal active" aria-checked={on} title={on ? 'Bypass the pedal' : 'Turn the pedal on'} onClick={() => call('setBypass', on)}>
            <span class="lamp-seat"><Lamp on={on} size={10} red /></span>
            <span class={on ? 'here' : ''}>ACTIVE</span>
            <BatSwitch up={on} />
            <span class={on ? '' : 'here'}>BYPASS</span>
          </button>
          <Logo color="#5c371f" width={96} />
          <div class="caps">
            <EffectKey label="EQ" name="Master equalizer" on={isOn(control(eq[0]!))} showing={look.tab === 'eq' && look.eqTarget === 'master'} turn={on => toggle(eq, on)} open={() => show({ eqTarget: 'master', tab: 'eq' })} />
            <EffectKey label="COMP" name="Compressor" on={indexOf(control('MASTER/effect_1/meter')) > 0} showing={look.tab === 'comp'} turn={on => call('setCompressor', on)} open={() => show({ tab: 'comp' })} />
            {power('Delay', 'MASTER/effect_2/power', 'delay')}
            {power('Reverb', 'MASTER/effect_3/power', 'reverb')}
          </div>
        </div>
      </div>
    </div>
    <div class="tape">Master</div>
  </div>
}

/** A chrome toggle switch with a bat lever, like an amplifier's power switch. The lever points at the position it is in. */
function BatSwitch({ up }: { up: boolean }) {
  const nut = Array.from({ length: 6 }, (_, i) => `${25 + 16 * Math.cos(i * Math.PI / 3)},${37 + 16 * Math.sin(i * Math.PI / 3)}`).join(' ')
  const bat = 'M21.2 39 18 10a7 7 0 0 1 14 0L28.8 39a3.8 3.8 0 0 1-7.6 0Z'
  return <svg class="bat" width="50" height="74" viewBox="0 0 50 74" aria-hidden="true">
    <defs>
      <linearGradient id="washer" x2="1" y2="1"><stop stop-color="#ededed" /><stop offset="1" stop-color="#8f8f8f" /></linearGradient>
      <linearGradient id="bush" x2="0" y2="1"><stop stop-color="#737373" /><stop offset="1" stop-color="#d9d9d9" /></linearGradient>
      <linearGradient id="nut" x2="1" y2="1"><stop stop-color="#8c8c8c" /><stop offset=".35" stop-color="#eee" /><stop offset=".7" stop-color="#9a9a9a" /><stop offset="1" stop-color="#6b6b6b" /></linearGradient>
      <linearGradient id="chrome">{[[0, 77], [16, 184], [34, 255], [48, 204], [66, 87], [86, 148], [100, 61]].map(([at, w]) => <stop key={at} offset={`${at}%`} stop-color={`rgb(${w} ${w} ${w})`} />)}</linearGradient>
      <linearGradient id="shade" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".35" /><stop offset=".3" stop-color="#888" stop-opacity="0" /><stop offset="1" stop-opacity=".45" /></linearGradient>
      <radialGradient id="hole"><stop offset=".25" /><stop offset="1" stop-color="#292929" /></radialGradient>
    </defs>
    <circle class="washer" cx="25" cy="37" r="19.6" fill="url(#washer)" stroke="#0007" stroke-width=".7" />
    <polygon class="nut" points={nut} fill="url(#nut)" stroke="#0008" stroke-width=".8" />
    <circle cx="25" cy="37" r="9.5" fill="url(#bush)" /><circle cx="25" cy="37" r="7.5" fill="url(#hole)" />
    <g class={`lever${up ? '' : ' down'}`}><path d={bat} fill="url(#chrome)" /><path d={bat} fill="url(#shade)" stroke="#0009" stroke-width=".7" /></g>
  </svg>
}

/** A square push button that lights up when it is on. Its face is a picture with both states. */
function CapSwitch({ art, name, keys, inverted = false }: { art: string, name: string, keys: string[], inverted?: boolean }) {
  const c = control(keys[0]!), on = isOn(c) !== inverted
  return c ? <PictureCap art={art} name={name} on={on} turn={on => toggle(keys, on !== inverted)} /> : <span class="cap" />
}
function PictureCap({ art, name, on, turn }: { art: string, name: string, on: boolean, turn: (on: boolean) => void }) {
  return <button class={`cap picture${on ? ' on' : ''}`} role="switch" aria-checked={on} aria-label={name} title={name} style={{ backgroundImage: `url(art/desk/${art}.png)` }} onClick={() => turn(!on)} />
}

/** Two buttons in one: the cap switches the effect on and off, the arrow opens its settings. */
function EffectKey({ label, name, on, showing, turn, open }: { label: string, name: string, on: boolean, showing: boolean, turn: (on: boolean) => void, open: () => void }) {
  return <div class="effect-key">
    <button class={`cap${on ? ' on' : ''}`} role="switch" aria-checked={on} aria-label={name} title={`Turn the ${name[0]!.toLowerCase() + name.slice(1)} ${on ? 'off' : 'on'}`} onClick={() => turn(!on)}>
      <span style={{ fontSize: label.length < 3 ? 14 : label.length < 6 ? 10 : 8.4 }}>{label}</span>
    </button>
    <button class={`opens${showing ? ' showing' : ''}`} aria-label={`${name} settings`} title="Show its settings" onClick={open}><span><Chevron size={7.5} weight={2.6} /></span></button>
  </div>
}

const margin = 30 // half a cap, so it never leaves the frame
/** The pedal's levels are linear in dB: every recorded one fits this, from -8 to 6.5 dB. The bottom is silence. */
const position = (db: number) => (db + 43) / 55
const faderHeight = 219, masterHeight = 255

/** A level control bound to one or more linked pedal outputs. The cap follows the mouse. */
function Fader({ label, keys, dark }: { label: string, keys: string[], dark: boolean }) {
  const h = label === 'Output' ? masterHeight : faderHeight, travel = h - 2 * margin, y = (v: number) => margin + travel * (1 - v)
  return <Scale.Consumer>{k => <FaderBody {...{ label, keys, dark, h, travel, y, k }} />}</Scale.Consumer>
}
function FaderBody({ label, keys, dark, h, travel, y, k }: { label: string, keys: string[], dark: boolean, h: number, travel: number, y: (v: number) => number, k: number }) {
  const drag = useDrag(keys, (value, _, dy, fine) => { const v = value + dy / (travel * k) * (fine ? 0.15 : 1); return { keep: v, send: v } })
  const c = control(keys[0]!)
  if (!c) return <div class="fader" />
  const reading = c.normalized < 0.001 ? '−∞' : shown(c)
  return <div class="fader">
    <div class="fader-face" style={{ height: h }} title="Drag up or down. Hold Shift for fine control." {...slider(label, keys, c.normalized, reading)} {...drag}>
      <Canvas width={70} height={h} deps={[document.fonts.status]} draw={g => {
        g.textAlign = 'right'; g.textBaseline = 'middle'; g.fillStyle = ink
        for (const db of [12, 6, 0, -6, -12, -20, -30, -43]) {
          const at = y(position(db)), zero = db === 0
          g.globalAlpha = zero ? 1 : 0.7
          g.fillRect(27, at - (zero ? 1 : 0.5), 11, zero ? 2 : 1)
          g.globalAlpha = 1
          g.font = `${zero ? 900 : 700} ${db === -43 ? 12 : 9.5}px 'Nunito Variable'`
          g.fillText(db === -43 ? '∞' : String(Math.abs(db)), 23, at + 0.5)
        }
        const slot = (grow: number, d: number, style: string) => { g.beginPath(); g.roundRect(41 - grow + d, margin - 5 - grow + d, 6 + 2 * grow, travel + 10 + 2 * grow, 3 + grow); g.fillStyle = style; g.fill() }
        slot(1, 0.8, 'rgb(255 255 255 / 0.75)'); slot(0.8, 0, 'rgb(0 0 0 / 0.45)'); slot(0, 0, '#090909')
      }} />
      <img src="art/desk/fader.png" alt="" draggable={false} style={{ top: y(c.normalized) - 29.5 }} />
    </div>
    <Reading name={label} keys={keys} text={reading} style={{ opacity: dark ? 0.5 : 1 }} />
  </div>
}
