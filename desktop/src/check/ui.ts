import type { BrowserWindow, KeyboardInputEvent } from 'electron'
import { writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { indexOf, isOn } from '../app/controls.ts'
import { bandNames, bands, freqAt, freqPosition, gainAt, gainPosition, graph, type Band } from '../app/eq.ts'
import { compressorSwitch, panA, panB, sleep, timeA, timeB, type Model } from '../app/model.ts'

/** Uses the page as a person would, with mouse events, and compares with the model. Controls are found by their accessible name. */
export async function checkPage(window: BrowserWindow, model: Model, folder: string, part?: string): Promise<boolean> {
  const web = window.webContents, s = () => model.state, at = (key: string) => s().controls[key]?.normalized ?? -1
  let ok = true
  const parts: Record<string, () => Promise<void>> = { console: console_, eq: equalizer, rack, sizes }
  const open = async (tab: string) => { await run(`[...document.querySelectorAll('[role=tab]')].find(e => e.textContent === ${JSON.stringify(tab)}).click()`); await sleep(150) }
  const check = (what: string, good: boolean) => { console.log((good ? 'OK   ' : 'FAIL ') + what); ok &&= good }
  const run = <T>(code: string) => web.executeJavaScript(code) as Promise<T>
  const picture = async (name: string) => { await sleep(350); await writeFile(join(folder, name + '.png'), (await web.capturePage(undefined, { stayHidden: true })).toPNG()) }
  const place = async (name: string, selector = '*') => {
    const p = await run<[number, number] | null>(`(() => { const e = [...document.querySelectorAll('${selector}[aria-label]')].find(e => e.ariaLabel === ${JSON.stringify(name)}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })()`)
    if (!p) check(`there is a “${name}”`, false)
    const z = web.getZoomFactor()
    return p?.map(v => Math.round(v * z)) as [number, number] | undefined
  }
  const mouse = async (type: 'mouseDown' | 'mouseUp' | 'mouseMove', [x, y]: [number, number], modifiers: KeyboardInputEvent['modifiers'] = []) => { web.sendInputEvent({ type, x, y, button: 'left', clickCount: 1, modifiers }); await sleep(12) }
  const click = async (name: string) => { const p = await place(name); if (p) { await mouse('mouseMove', p); await mouse('mouseDown', p); await mouse('mouseUp', p); await sleep(150) } }
  const drag = async (name: string, dx: number, dy: number, modifiers: KeyboardInputEvent['modifiers'] = []) => {
    const p = await place(name)
    if (!p) return
    await mouse('mouseDown', p)
    for (let i = 1; i <= 10; i++) await mouse('mouseMove', [Math.round(p[0] + dx * i / 10), Math.round(p[1] + dy * i / 10)], ['leftbuttondown', ...modifiers])
    await mouse('mouseUp', [p[0] + dx, p[1] + dy]); await sleep(150)
  }

  for (let i = 0; i < 200 && s().status !== 'connected'; i++) await sleep(50)
  check(`connected, ${Object.keys(s().controls).length} controls`, s().status === 'connected')
  await sleep(700) // fonts and pictures
  check(`the page shows “${s().currentPresetName}”`, await run<string>(`document.querySelector('h1').textContent`) === s().currentPresetName)
  if (part) await parts[part]!()
  else for (const tab of ['Cab & Mics', 'EQ', 'Compressor', 'Delay', 'Reverb']) { await open(tab); await picture('look-' + tab.split(' ')[0]!.toLowerCase()) }
  check('no warnings', !model.notices.length)
  return ok

  async function console_() {
  await picture('cab')

  const cab = s().cab, mics = s().mics
  await click('Next cabinet'); check('next cabinet', s().cab === (cab + 1) % 22)
  await click('Previous cabinet'); check('previous cabinet', s().cab === cab)
  await click('Next mic 1'); check('next mic 1', s().mics[0] === (mics[0] + 1) % 7 && s().mics[1] === mics[1])
  await click('Previous mic 1')
  const room = 'effect_0/room_mic', roomWas = indexOf(s().controls['AUX 3/' + room])
  await click('Next room mic'); check('room mic, on both channels', ['AUX 3/', 'AUX 4/'].every(p => indexOf(s().controls[p + room]) === (roomWas + 1) % 6))
  await click('Previous room mic')

  for (const [name, keys] of [['Mic 1 off axis', ['AUX 1/effect_0/axis']], ['Mic 2 low cut', ['AUX 2/effect_0/hp']], ['Room damping', ['AUX 3/effect_0/room_damp', 'AUX 4/effect_0/room_damp']], ['Mic 2 mute', ['AUX 2/out/mute']], ['Room mute', ['AUX 3/out/mute', 'AUX 4/out/mute']],
    ['Room equalizer', ['AUX 3/effect_1/master_enable', 'AUX 4/effect_1/master_enable']], ['Delay', ['MASTER/effect_2/power']], ['Reverb', ['MASTER/effect_3/power']]] as const) {
    const was = keys.map(k => isOn(s().controls[k]))
    await click(name)
    const turned = keys.every(k => isOn(s().controls[k]) === !was[0])
    if (name === 'Mic 2 mute') await picture('muted')
    await click(name)
    check(`${name}, on and off`, turned && keys.every((k, i) => isOn(s().controls[k]) === was[i]))
  }
  const comp = model.compressorOn
  await click('Compressor'); check('compressor', model.compressorOn !== comp); await click('Compressor')
  await click('Pedal active'); check('bypass', s().bypassed); await picture('bypass'); await click('Pedal active'); check('active again', !s().bypassed)

  const fader = 'AUX 1/out/gain', height = await run<number>(`document.querySelector('[aria-label="Mic 1 volume"]').getBoundingClientRect().height`), k = height / 219
  let was = at(fader)
  await drag('Mic 1 volume', 0, 40); check(`fader follows the mouse (${was.toFixed(3)} -> ${at(fader).toFixed(3)})`, Math.abs(was - 40 / (159 * k) - at(fader)) < 0.005)
  was = at(fader)
  await drag('Mic 1 volume', 0, -40, ['shift']); check('Shift gives fine steps', Math.abs(was + 0.15 * 40 / (159 * k) - at(fader)) < 0.005)
  await drag('Mic 1 volume', 0, 600); check('fader stops at the bottom', at(fader) === 0)
  await picture('silent')
  was = at('AUX 1/out/pan')
  await drag('Mic 1 pan', 0, -38); check('pan turns', Math.abs(Math.min(was + 0.2, 1) - at('AUX 1/out/pan')) < 0.02)
  was = at('SLOT 1/effect_0/thermal')
  await drag('Thermal compression', 19, 0); check('thermal on both speakers', Math.abs(was + 0.1 - at('SLOT 1/effect_0/thermal')) < 0.01 && at('SLOT 2/effect_0/thermal') === at('SLOT 1/effect_0/thermal'))

  }

  async function sizes() {
  const other = s().banks[1]!.presets[1]!
  await run(`document.querySelectorAll('.banks section')[1].querySelectorAll('button')[1].click()`); await sleep(300)
  check(`loads ${other.title}`, s().currentPreset === other.id && await run<string>(`document.querySelector('h1').textContent`) === other.title)
  await run(`(() => { const i = document.querySelector('input'); i.value = 'TWIN'; i.dispatchEvent(new Event('input', { bubbles: true })) })()`); await sleep(100)
  check('search', await run<boolean>(`(() => { const t = [...document.querySelectorAll('.preset')].map(e => e.title); return t.length > 0 && t.length < 60 && t.every(x => /twin/i.test(x)) })()`))
  await run(`(() => { const i = document.querySelector('input'); i.value = ''; i.dispatchEvent(new Event('input', { bubbles: true })) })()`)
  await click('Hide the presets'); await picture('no-presets'); await click('Show the presets')

  // Nothing may be cut off, on any page, whatever the size of the window.
  for (const [w, h] of [[1100, 792], [1366, 700], [1920, 1040], [900, 560]] as const) {
    window.setContentSize(w, h); await sleep(300)
    const wanted = Math.min(1, w / 1100, h / 806)
    for (let i = 0; i < 40 && Math.abs(web.getZoomFactor() - wanted) > 0.01; i++) await sleep(50)
    await sleep(150)
    for (const tab of ['Cab & Mics', 'EQ', 'Compressor', 'Delay', 'Reverb']) {
      await open(tab)
      if (w === 1920 || (w === 900 && tab === 'Delay')) await picture(`window-${w}-${tab.split(' ')[0]!.toLowerCase()}`)
      const cut = await run<string[]>(`[...document.querySelectorAll('button, [role=slider], select, .tape, .print, .reading, .knob-label')].filter(e => !e.closest('.banks')).filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.left < -1 || r.top < -1 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1) }).map(e => e.ariaLabel || e.textContent)`)
      const scrolls = await run<boolean>(`(() => { const e = document.querySelector('.editor'); return e.scrollHeight > e.clientHeight + 1 || e.scrollWidth > e.clientWidth + 1 })()`)
      // Lettering and buttons may not run into each other either.
      const mixed = await run<string[]>(`(() => { const all = [...document.querySelectorAll('.editor :is(.knob-label, .print, .reading, .rack-button, .lamp-key, .key, .glass, .screw, h2, h3)')].map(e => { const r = document.createRange(); r.selectNodeContents(e); const b = e.matches('button, .glass, .screw') ? e.getBoundingClientRect() : r.getBoundingClientRect(); return { e, b } }); const out = []; for (let i = 0; i < all.length; i++) for (let j = i + 1; j < all.length; j++) { const a = all[i].b, c = all[j].b; if (Math.min(a.right, c.right) - Math.max(a.left, c.left) > 0.5 && Math.min(a.bottom, c.bottom) - Math.max(a.top, c.top) > 2 && !all[i].e.contains(all[j].e)) out.push((all[i].e.textContent || all[i].e.className) + ' / ' + (all[j].e.textContent || all[j].e.className)) } return out })()`)
      check(`${tab} fits in ${w} x ${h}, at ${Math.round(web.getZoomFactor() * 100)} % ${cut} ${mixed}`, !cut.length && !scrolls && !mixed.length)
    }
  }
  }

  /** Drags every point of the graph: frequency, gain and Q must follow the mouse. */
  async function equalizer() {
    for (const [name, prefixes] of [['Mic 1', ['AUX 1/effect_1/']], ['Room', ['AUX 3/effect_1/', 'AUX 4/effect_1/']]] as const) {
      await click(`${name} equalizer settings`)
      const box = await run<number[]>(`(() => { const r = document.querySelector('.graph').getBoundingClientRect(); return [r.x, r.y, r.width, r.height] })()`), z = web.getZoomFactor(), [left, top, width, height] = box as [number, number, number, number]
      const read = (b: Band, what: string, side = 0) => at(`${prefixes[side]}${b}_${what}`), on = (b: Band) => read(b, 'enable') > 0.5
      const spot = (b: Band): [number, number] => [(left + graph.x(freqAt(b, read(b, 'freq')), width)) * z, (top + graph.y(gainAt(read(b, 'gain')), height)) * z].map(Math.round) as [number, number]
      for (const b of name === 'Room' ? ['mf'] as Band[] : bandNames) {
        const [x, y] = spot(b), f0 = read(b, 'freq'), g0 = read(b, 'gain'), q0 = read(b, 'q')
        await mouse('mouseMove', [x, y]); await mouse('mouseDown', [x, y])
        for (let i = 1; i <= 6; i++) await mouse('mouseMove', [x + 5 * i, y - 4 * i], ['leftbuttondown'])
        web.sendInputEvent({ type: 'mouseWheel', x: x + 30, y: y - 24, deltaX: 0, deltaY: 41, hasPreciseScrollingDeltas: true }); await sleep(120)
        if (b === 'mf') await picture(`graph-${name === 'Room' ? 'room' : 'mic1'}`)
        await mouse('mouseUp', [x + 30, y - 24]); await sleep(80)
        const wantF = freqPosition(b, freqAt(b, f0) * 10 ** (90 / z / width)), wantG = gainPosition(gainAt(g0) + 24 / z / (height / 2 - 6) * 21)
        const linked = prefixes.every((_, i) => ['freq', 'gain', 'q'].every(w => read(b, w, i) === read(b, w)))
        check(`${name}, ${bands[b].title} follows the mouse (${freqAt(b, f0).toFixed(0)} -> ${freqAt(b, read(b, 'freq')).toFixed(0)} Hz, ${gainAt(g0).toFixed(1)} -> ${gainAt(read(b, 'gain')).toFixed(1)} dB, Q ${q0.toFixed(2)} -> ${read(b, 'q').toFixed(2)})`,
          Math.abs(read(b, 'freq') - wantF) < 0.01 && Math.abs(read(b, 'gain') - wantG) < 0.01 && (read(b, 'q') > q0 || q0 === 1) && linked && on(b))
      }
    }
    await click('Equalizer: Mic 1')
    const p = 'AUX 1/effect_1/', spot = async () => { const r = await run<number[]>(`(() => { const r = document.querySelector('.graph').getBoundingClientRect(); return [r.x, r.y, r.width, r.height] })()`); return [Math.round(r[0]! + graph.x(freqAt('mf', at(p + 'mf_freq')), r[2]!)), Math.round(r[1]! + graph.y(gainAt(at(p + 'mf_gain')), r[3]!))] as [number, number] }
    const [x, y] = await spot(), was = at(p + 'mf_enable'), freq = at(p + 'mf_freq')
    for (const clickCount of [1, 2]) for (const type of ['mouseDown', 'mouseUp'] as const) { web.sendInputEvent({ type, x, y, button: 'left', clickCount }); await sleep(20) }
    await sleep(100)
    check('a double click turns the band off, without moving it', at(p + 'mf_enable') === 1 - was && at(p + 'mf_freq') === freq)
    const q = at(p + 'mf_q')
    web.sendInputEvent({ type: 'mouseWheel', x, y, deltaX: 0, deltaY: -120, wheelTicksX: 0, wheelTicksY: -1 }); await sleep(120)
    check(`a notch of the wheel lowers its Q a little (${q.toFixed(3)} -> ${at(p + 'mf_q').toFixed(3)})`, at(p + 'mf_q') < q && at(p + 'mf_q') > q - 0.1)
    await picture('graph-off')

    await click('Equalizer: Master')
    for (const [name, key] of [['Master EQ', 'master_enable'], ['High Mid', 'hmf_enable'], ['Low cut', 'lc_enable'], ['High cut', 'hc_enable']] as const) { const k = 'MASTER/effect_0/' + key, was = at(k); await click(name); check(`${name} switch`, at(k) === 1 - was) }
    const cutWas = at('MASTER/effect_0/lc_freq'); await drag('Low cut frequency', 0, -38); check('low cut frequency', Math.abs(at('MASTER/effect_0/lc_freq') - cutWas - 0.2) < 0.01)
    await picture('eq-master')
  }

  async function rack() {
    for (const [tab, knob, key, choice, chosen, power, on] of [
      ['Compressor', 'INPUT', 'MASTER/effect_1/input', 'Ratio 12:1', 'MASTER/effect_1/ratio', 'Compressor', compressorSwitch],
      ['Delay', 'FEEDBACK', 'MASTER/effect_2/recirc', 'Mode CHORUS', 'MASTER/effect_2/mode', 'Delay', 'MASTER/effect_2/power'],
      ['Reverb', 'MIX', 'MASTER/effect_3/mix', 'Plate C', 'MASTER/effect_3/plate_a_b_c', 'Reverb', 'MASTER/effect_3/power']] as const) {
      await open(tab); await picture('rack-' + tab.toLowerCase())
      check(`${tab}: only what is on is lit`, await run<boolean>(`[...document.querySelectorAll('.rack [aria-checked]')].every(e => { const [r, g] = getComputedStyle(e.querySelector('.lamp')).backgroundColor.match(/\\d+/g).map(Number); return (r > 200 && g < 100) === (e.ariaChecked === 'true') })`))
      const a = at(key), c = at(chosen), e = isOn({ ...s().controls[on]!, normalized: Math.ceil(at(on)) })
      await drag(knob, 0, -19); check(`${tab}: ${knob} turns (${a.toFixed(3)} -> ${at(key).toFixed(3)})`, Math.abs(at(key) - a - 0.1) < 0.01)
      await click(choice); check(`${tab}: ${choice}`, at(chosen) !== c && s().controls[chosen]!.options[indexOf(s().controls[chosen])] === choice.split(' ')[1])
      await click(power); check(`${tab}: power`, (at(on) > 0) === !e)
      await picture('rack-' + tab.toLowerCase() + '-changed')
    }
    // The delay's pans: linked, moving B moves A the other way; apart, A stays. Its times are linked too.
    await open('Delay')
    const pans = () => [at(panA), at(panB)] as const, p0 = pans()
    await drag('PAN B', 0, 38); const p1 = pans(); await click('Link Pan A and Pan B'); await drag('PAN B', 0, 38); const p2 = pans()
    check(`linked pans: ${p0} -> ${p1}, apart -> ${p2}`, p1[1] < p0[1] && Math.abs(p1[0] + p1[1] - 1) < 1e-6 && p2[1] < p1[1] && p2[0] === p1[0])
    const t0 = at(timeA); await drag('TIME B', 0, -19); check('linked times', Math.abs(at(timeB) - t0 - 0.1) < 0.01 && Math.abs(at(timeA) - at(timeB)) < 1e-6)
    await click('LFO Triangle TRI 90'); check('LFO: triangle 90 is position 4', indexOf(s().controls['MASTER/effect_2/lfo']) === 4)
    // Times as the pedal writes them from one second up, and notes: only the page is told, to see how they look.
    const pretend = async (a: string, b: string, name: string) => { web.send('patch', { state: {}, controls: { [timeA]: { ...s().controls[timeA], text: a }, [timeB]: { ...s().controls[timeB], text: b } }, fresh: false }); await picture(name) }
    const width = () => run<number>(`document.querySelector('.digits').getBoundingClientRect().width`), was = await width()
    await pretend('1.16 s', '620 ms', 'seconds'); check('the displays keep their size', Math.abs(await width() - was) < 1)
    await pretend('1/8 D', '74.3 ms', 'notes')
  }
}
