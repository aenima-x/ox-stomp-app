import { isOn } from '../app/controls.ts'
import { useSize } from './canvas.tsx'
import { cabName, cabs, micArt } from './gear.ts'
import { Knob } from './knob.tsx'
import { Chooser, Info, InfoMark, Panel, aboutLine } from './parts.tsx'
import { call, control, pedal } from './store.ts'

export function CabPage() {
  const ids = control('AUX 1/effect_0/cab')?.options ?? [], id = ids[pedal!.cab] ?? '', gear = cabs[id], speaker = (name: string) => ['SLOT 1', 'SLOT 2'].map(s => `${s}/effect_0/${name}`)
  const mics = ([0, 1] as const).map(i => {
    const p = `AUX ${i + 1}/`, axis = control(p + 'effect_0/axis')
    return { art: micArt[pedal!.mics[i]], offAxis: !!axis && !isOn(axis), muted: isOn(control(p + 'out/mute')) }
  })
  return <div class="page">
    <Panel title="Cabinet" trailing={<div class="cab-choice">
      {gear && <Info id="about-cab" name="About the cabinet" note={gear} look="info"><InfoMark size={16} /></Info>}
      <Chooser label="cabinet" options={ids.map(cabName)} index={pedal!.cab} choose={i => call('setCab', i)} help={gear && aboutLine(gear)} />
    </div>}>
      <CabinetScene cab={id} mics={mics} rug={isOn(control('AUX 3/effect_0/room_damp'))} />
    </Panel>
    <Panel title="Speaker" width={102}>
      <div class="speaker">
        <Knob label="Thermal" keys={speaker('thermal')} size={44} name="Thermal compression" />
        <Knob label="Cone cry" keys={speaker('cone_cry_master_sensitivity')} size={44} />
      </div>
    </Panel>
  </div>
}

interface Mic { art?: string, offAxis: boolean, muted: boolean }
const aspect = 1536 / 760

/** The selected cabinet in the studio, with both mics in front of it. Every layer is a full picture of the same shot, so they are simply stacked. */
export function CabinetScene({ cab, mics = [], rug = false }: { cab: string, mics?: Mic[], rug?: boolean }) {
  const [ref, size] = useSize<HTMLDivElement>()
  // Up to 14% may be cut off the top, where no cabinet reaches. A wider frame continues the room mirrored on both sides, fading to dark.
  const height = Math.min(Math.max(size.height, size.width / aspect), size.height / 0.86), width = height * aspect, left = (size.width - width) / 2
  const layer = (name: string, style: preact.CSSProperties = {}) => <img src={`art/gear/${name}.png`} alt="" draggable={false} style={{ width, height, left, bottom: 0, ...style }} />
  const beside = size.width ? Math.max(0, left / size.width) * 100 : 0, edge = `rgb(0 0 0 / ${beside > 0 ? 0.85 : 0.35})`
  return <div class="scene" ref={ref} role="img" aria-label={`Cabinet: ${cabName(cab)}${rug ? ', on a rug' : ''}`}>
    {size.width > 0 && <>
      {beside > 0 && [-1, 1].map(s => <img key={s} src="art/gear/studio.png" alt="" style={{ width, height, left: left + s * (width - 0.5), bottom: 0, transform: 'scaleX(-1)' }} />)}
      {layer('studio')}
      {layer('rug', { opacity: rug ? 1 : 0, transition: 'opacity 0.25s ease-in-out' })}
      {cabs[cab] && layer(`cab_${cab}`, { maskImage: 'linear-gradient(90deg, #000 80%, transparent 98%)' }) /* its shadow reaches the picture's edge */}
      {mics.map((m, i) => m.art && <img key={`mic${i}`} src={`art/gear/set${i + 1}_${m.art}${m.offAxis && m.art !== 'direct' ? '_off' : ''}.png`} alt="" class={m.muted ? 'muted' : ''} style={{ width, height, left, bottom: 0, display: m.art === 'direct' ? 'none' : undefined }} />)}
      <div class="vignette" style={{ background: `linear-gradient(90deg, ${edge}, transparent ${beside + 8}%, transparent ${92 - beside}%, ${edge})` }} />
      {mics.map((m, i) => <b key={`tag${i}`} class={`tag${m.muted ? ' muted' : ''}`} style={{ left: left + (i === 0 ? 0.155 : 0.385) * width }}>{m.art === 'direct' ? `${i + 1} DI` : i + 1}</b>)}
    </>}
  </div>
}
