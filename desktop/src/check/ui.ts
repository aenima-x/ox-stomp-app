import { dialog, type BrowserWindow, type KeyboardInputEvent } from 'electron'
import { existsSync, mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { basename, join } from 'node:path'
import { freeName, indexOf, isOn, muteKeys, userBank } from '../app/controls.ts'
import { bandNames, bands, freqAt, freqPosition, gainAt, gainPosition, graph, type Band } from '../app/eq.ts'
import { readingAt, scaleKey } from '../app/typed.ts'
import { compressorSwitch, panA, panB, sleep, timeA, timeB, type Model } from '../app/model.ts'
import { agrees } from '../app/file.ts'
import { newSound } from '../app/new.ts'
import type { Updates } from '../updates.ts'
import { cabs, micNotes, roomNotes } from '../page/gear.ts'

/** Uses the page as a person would, with mouse events, and compares with the model. Controls are found by their accessible name. */
export async function checkPage(window: BrowserWindow, model: Model, updates: Updates, folder: string, part?: string): Promise<boolean> {
  const web = window.webContents, s = () => model.state, at = (key: string) => s().controls[key]?.normalized ?? -1
  let ok = true
  const parts: Record<string, () => Promise<void>> = { console: console_, eq: equalizer, rack, presets, assign, sizes }
  const open = async (tab: string) => { await run(`[...document.querySelectorAll('[role=tab]')].find(e => e.textContent === ${JSON.stringify(tab)}).click()`); await sleep(150) }
  const check = (what: string, good: boolean) => { console.log((good ? 'OK   ' : 'FAIL ') + what); ok &&= good }
  const run = <T>(code: string) => web.executeJavaScript(code) as Promise<T>
  // The first capture of a hidden window can be an old frame, but it makes it draw a new one.
  const picture = async (name: string) => { await sleep(250); await web.capturePage(undefined, { stayHidden: true }); await sleep(100); await writeFile(join(folder, name + '.png'), (await web.capturePage(undefined, { stayHidden: true })).toPNG()) }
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

  // Typing a value: Return sets it, Escape doesn't, and what isn't a value stays there.
  const stroke = (key: string) => { for (const type of ['keyDown', 'char', 'keyUp'] as const) web.sendInputEvent({ type, keyCode: key }) } // without its char, the page drops the next one
  const write = async (name: string, text: string, key: 'Return' | 'Escape' | '') => {
    await click(name + ' value'); for (const c of text) web.sendInputEvent({ type: 'char', keyCode: c })
    await sleep(60); if (key) stroke(key)
    await sleep(150)
  }
  const reads = (key: string) => readingAt(scaleKey(key, k => s().controls[k]), at(key))!, open_ = () => run<boolean>(`!!document.querySelector('.reading input')`)

  for (let i = 0; i < 200 && s().status !== 'connected'; i++) await sleep(50)
  check(`connected, ${Object.keys(s().controls).length} controls`, s().status === 'connected')
  await sleep(700) // fonts and pictures
  if (s().status !== 'connected') { console.log(`page: ${s().status} ${s().problem}`); await picture('waiting'); return false }
  check(`the page shows “${s().currentPresetName}”`, await run<string>(`document.querySelector('h1').textContent`) === s().currentPresetName)
  if (part) await parts[part]!()
  else for (const tab of ['Cab & Mics', 'EQ', 'Compressor', 'Delay', 'Reverb', 'Assign']) { await open(tab); await picture('look-' + tab.split(' ')[0]!.toLowerCase()) }
  check('no warnings', !model.notices.length)
  return ok

  async function console_() {
  await picture('cab')

  // The notice of a new version: its cross hides it, and turning the check off too. Nothing is asked to GitHub here.
  const notice = () => run<string | null>(`document.querySelector('.update')?.textContent.trim() ?? null`), before = await notice()
  updates.offer('99.10.0'); await sleep(100); const offered = await notice(); await picture('update'); await click('Dismiss the update'); const hidden = await notice(); updates.offer('99.10.0'); await sleep(100)
  check(`a new version is announced, until it’s dismissed: ${offered}`, before === null && offered === 'Version 99.10.0 available' && hidden === null && await notice() === null)
  const choose = (title: string) => run(`[...document.querySelectorAll('.menu button')].find(e => e.textContent.endsWith(${JSON.stringify(title)})).click()`)
  updates.offer('99.11.0'); await click('Preset actions'); await choose('Check for Updates Automatically'); await sleep(150); const off = !updates.state.automatic && await notice() === null
  await click('Preset actions'); await choose('Check for Updates Automatically'); await sleep(150); check('the check for updates turns off and on', off && updates.state.automatic)

  const cab = s().cab, mics = s().mics
  await click('Next cabinet'); check('next cabinet', s().cab === (cab + 1) % 22)
  await click('Previous cabinet'); check('previous cabinet', s().cab === cab)
  // The cards about the cabinet and the microphones: a click shows each, and another one or Escape hides it.
  const card = () => run<string | null>(`document.querySelector('.note:popover-open b')?.textContent ?? null`), option = (key: string) => s().controls[key]!.options[indexOf(s().controls[key])]!
  for (const [name, original] of [['cabinet', cabs[option('AUX 1/effect_0/cab')]!.original], ['mic 1', micNotes[option('AUX 1/effect_0/mic')]!.original], ['mic 2', micNotes[option('AUX 2/effect_0/mic')]!.original], ['room mic', roomNotes[indexOf(s().controls['AUX 3/effect_0/room_mic'])]!.original]] as const) {
    const about = name === 'cabinet' ? 'About the cabinet' : `About ${name}`, told = [await card()]
    await click(about); told.push(await card()); await picture('about-' + name.replace(' ', '-'))
    await click(about); told.push(await card()); await click(about); stroke('Escape'); await sleep(100); told.push(await card())
    check(`about the ${name}: ${told[1]}`, told[1] === original && [0, 2, 3].every(i => told[i] === null))
  }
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
  const lit = (name: string) => run<string>(`document.querySelector('[aria-label="${name}"]').getAttribute('aria-checked')`), mutes = () => muteKeys.map(k => isOn(s().controls[k]) ? 1 : 0).join('')
  const mutes0 = mutes()
  await click('Room solo'); check('solo mutes the others', mutes() === '1100' && await lit('Room solo') === 'true' && await lit('Mic 1 mute') === 'false')
  await picture('solo'); check('the others go dark', await run<number>(`document.querySelectorAll('.portrait.muted').length`) === 2)
  await click('Mic 1 solo'); check('two in solo', mutes() === '0100')
  await click('Mic 1 mute'); check('muting a channel in solo takes it out', mutes() === '1100' && await lit('Mic 1 solo') === 'false' && await lit('Mic 1 mute') === 'true')
  await click('Mic 1 mute'); await click('Room solo'); check('without a solo, the mutes are as before', mutes() === mutes0 && await lit('Room solo') === 'false')
  await write('Mic 1 volume', '-6.5', 'Return'); check('a volume typed', Math.abs(reads('AUX 1/out/gain') + 6.5) < 1e-3 && !await open_())
  await write('Mic 1 volume', '3', 'Escape'); check('Escape leaves it as it was', Math.abs(reads('AUX 1/out/gain') + 6.5) < 1e-3 && !await open_())
  await write('Mic 1 volume', 'loud', 'Return'); await picture('typing'); check('what is not a value stays to be corrected', Math.abs(reads('AUX 1/out/gain') + 6.5) < 1e-3 && await open_())
  await write('Room balance', '30 L', 'Return'); check('a balance typed, on both sides', ['AUX 3/', 'AUX 4/'].every(p => Math.abs(reads(p + 'effect_0/room_balance') + 30) < 1e-3) && !await open_())
  await write('Room volume', '-12', ''); await click('Mic 1 low cut'); check('a click elsewhere sets it', ['AUX 3/', 'AUX 4/'].every(p => Math.abs(reads(p + 'out/gain') + 12) < 1e-3) && !await open_()); await click('Mic 1 low cut')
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
    for (const tab of ['Cab & Mics', 'EQ', 'Compressor', 'Delay', 'Reverb', 'Assign', 'Assign, four rigs']) {
      if (tab.includes('four')) { model.setFootswitchMode(2); await sleep(150) } else await open(tab)
      if (tab.includes('four') && w === 1100) await picture('assign-four')
      if (w === 1920 || (w === 900 && tab === 'Delay')) await picture(`window-${w}-${tab.split(' ')[0]!.toLowerCase()}`)
      const cut = await run<string[]>(`[...document.querySelectorAll('button, [role=slider], select, .tape, .print, .reading, .knob-label')].filter(e => !e.closest('.banks')).filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.left < -1 || r.top < -1 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1) }).map(e => e.ariaLabel || e.textContent)`)
      const scrolls = await run<boolean>(`(() => { const e = document.querySelector('.editor'); return e.scrollHeight > e.clientHeight + 1 || e.scrollWidth > e.clientWidth + 1 })()`)
      // Lettering and buttons may not run into each other either.
      const mixed = await run<string[]>(`(() => { const all = [...document.querySelectorAll('.editor :is(.knob-label, .print, .reading, .rack-button, .lamp-key, .key, .glass, .screw, .slot, .side canvas, .side p, .mode-detail, .mode-note, h2, h3)')].map(e => { const r = document.createRange(); r.selectNodeContents(e); const b = e.matches('button, canvas, .glass, .screw, .slot') ? e.getBoundingClientRect() : r.getBoundingClientRect(); return { e, b } }); const out = []; for (let i = 0; i < all.length; i++) for (let j = i + 1; j < all.length; j++) { const a = all[i].b, c = all[j].b; if (Math.min(a.right, c.right) - Math.max(a.left, c.left) > 0.5 && Math.min(a.bottom, c.bottom) - Math.max(a.top, c.top) > 2 && !all[i].e.contains(all[j].e)) out.push((all[i].e.textContent || all[i].e.className) + ' / ' + (all[j].e.textContent || all[j].e.className)) } return out })()`)
      check(`${tab} fits in ${w} x ${h}, at ${Math.round(web.getZoomFactor() * 100)} % ${cut} ${mixed}`, !cut.length && !scrolls && !mixed.length)
      if (tab.includes('four')) model.setFootswitchMode(5)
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
    // Typed values: with a unit, against the linked time, and nothing to type while the rate is off.
    await open('Delay')
    const feedback = 'MASTER/effect_2/recirc' // the mode is still CHORUS here
    await write('TIME A', '20', 'Return'); await write('FEEDBACK', '40 %', 'Return'); check(`typed in CHORUS: ${reads(timeA)} ms, ${reads(feedback)} %`, Math.abs(at(timeA) - 0.16) < 1e-4 && Math.abs(at(feedback) - 0.7) < 1e-4)
    await click('Mode FLANGER'); await write('TIME A', '45', 'Return'); check(`typed in FLANGER: ${reads(timeA)} ms`, at(timeA) === 1)
    await click('Mode DUAL DELAY'); await write('TIME A', '1.5 s', 'Return'); check('a time typed, and the linked one', Math.abs(reads(timeA) - 1500) < 0.1 && Math.abs(at(timeA) - at(timeB)) < 1e-6)
    await click('TIME A value'); await picture('typing-delay'); stroke('Escape'); await sleep(100)
    check('no depth to type with the rate off', at('MASTER/effect_2/rate') > 0 || !await run<boolean>(`!!document.querySelector('[aria-label="MOD DEPTH value"]')`))
    await open('EQ'); await write('Mid frequency', '3.5k', 'Return'); check('a frequency typed', Object.keys(s().controls).some(k => k.endsWith('mf_freq') && Math.abs(readingAt(k, at(k))! - 3500) < 1))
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
    // Turned off, its displays show nothing, so that it doesn't look as if it were on.
    const power = 'MASTER/effect_2/power', lit = () => run<string>(`[...document.querySelectorAll('.glass canvas')].map(c => Math.max(...c.getContext('2d').getImageData(0, 0, c.width, c.height).data.filter((_, i) => i % 4 === 3))).join()`)
    const words = () => run<string>(`[...document.querySelectorAll('.digits .unit, .digits .words')].map(e => e.textContent).join('')`)
    if (at(power) < 1) await click('Delay')
    const light = await lit(), said = await words(); await click('Delay')
    const dark = (await lit()).split(',').map(Number), silent = await words(); await picture('delay-off')
    check(`displays: lit ${light} “${said}”, off ${dark} “${silent}”`, light.split(',').every(v => Number(v) > 200) && said !== '' && dark.length === 3 && dark.every(v => v < 60) && silent === '')
    check('turned off, they keep their size', Math.abs(await width() - was) < 1)
    await click('Delay')
  }

  // What the question on screen says, or null. Buttons are clicked where they are, by their text.
  async function question() { return run<string | null>(`document.querySelector('dialog[open] h2')?.textContent ?? null`) }
  async function press(text: string, within = 'body') {
    const p = await run<[number, number] | null>(`(() => { const e = [...document.querySelectorAll(${JSON.stringify(within + ' button')})].find(e => e.textContent.replace('✓', '') === ${JSON.stringify(text)}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2] })()`)
    if (!p) { check(`there is a button “${text}” in ${within}`, false); return }
    const at = p.map(v => Math.round(v * web.getZoomFactor())) as [number, number]
    await mouse('mouseMove', at); await mouse('mouseDown', at); await mouse('mouseUp', at); await sleep(120)
  }
  async function key(keyCode: string, modifiers: KeyboardInputEvent['modifiers'] = []) { for (const type of ['keyDown', ...keyCode === 'Return' ? ['char'] : [], 'keyUp'] as ('keyDown' | 'char' | 'keyUp')[]) web.sendInputEvent({ type, keyCode, modifiers }); await sleep(120) }
  async function type(text: string) { await run(`document.querySelector('dialog input').select()`); await web.insertText(text); await sleep(80) }
  async function saved() { await sleep(100); for (let i = 0; i < 100 && s().saving; i++) await sleep(50); await sleep(100) }
  async function menuOf(title: string) {
    const p = await run<[number, number] | null>(`(() => { const e = [...document.querySelectorAll('.banks section')].filter(e => e.querySelector('h3').textContent !== 'RIG Knob').flatMap(e => [...e.querySelectorAll('.preset')]).find(e => e.title === ${JSON.stringify(title)}); if (!e) return null; e.scrollIntoView({ block: 'center' }); const r = e.getBoundingClientRect(); return [r.x + 40, r.y + r.height / 2] })()`)
    if (!p) { check(`“${title}” is in the list`, false); return }
    const [x, y] = p.map(v => Math.round(v * web.getZoomFactor())) as [number, number]
    for (const type of ['mouseDown', 'mouseUp'] as const) web.sendInputEvent({ type, x, y, button: 'right', clickCount: 1 })
    await sleep(150)
  }

  async function presets() {
    web.focus()
    const command = process.platform === 'darwin' ? 'meta' : 'control', mine = () => s().banks.find(b => b.id === userBank)!.presets, titles = () => mine().map(p => p.title), first = s().currentPresetName, before = titles().length
    await press('Save As…'); check('Save As asks for a name', await question() === 'Save as New Preset')
    check('with a free name to start from', await run<string>(`document.querySelector('dialog input').value`) === first + ' 2')
    await type(first); await picture('save-as-taken')
    check('a taken name is refused', await run<boolean>(`document.querySelector('dialog [type=submit]').disabled && /already has/.test(document.querySelector('.problem').textContent)`))
    await key('Return'); check('and Return doesn’t get around it', await question() !== null && titles().length === before)
    await key('Escape'); check('Escape leaves without saving', await question() === null && titles().length === before)
    await key('S', [command, 'shift']); check('the shortcut of Save As', await question() === 'Save as New Preset')
    await type('Mouse Test'); await key('Return'); await saved()
    check('Return saves it, and it becomes the active one', await question() === null && titles().includes('Mouse Test') && s().currentPresetName === 'Mouse Test' && !s().edited)
    check('the page shows it', await run<string>(`document.querySelector('h1').textContent`) === 'Mouse Test')

    await drag('Mic 1 pan', 0, 19); check('a change lights Save', s().edited && await run<boolean>(`document.querySelector('.save.lit').textContent === 'Save'`)); await picture('edited')
    await key('S', [command]); check('the shortcut of Save asks before replacing', await question() === 'Replace “Mouse Test”?'); await picture('replace')
    await key('Return'); check('Return alone doesn’t replace', s().edited && await question() === null)
    await press('Save'); await press('Replace', 'dialog'); await saved(); check('Replace saves it', !s().edited && titles().length === before + 1)

    await menuOf('Mouse Test'); await picture('menu'); await press('Rename…', '.menu'); check('Rename asks, with its name', await run<string>(`document.querySelector('dialog input').value`) === 'Mouse Test')
    await type('Renamed Test'); await press('Rename', 'dialog'); await saved(); check('Rename', titles().includes('Renamed Test') && !titles().includes('Mouse Test'))
    const id = mine().find(p => p.title === 'Renamed Test')!.id, position = (s().rigPosition + 1) % 6, was = s().rigKnob[position]!
    await click('Preset actions'); await press(`${position + 1} · ${was.title}`, '.menu'); await saved(); check('assigned from the menu, without asking', s().rigKnob[position]!.id === id)
    await click('Preset actions'); check('on the knob, it can’t be deleted', await run<boolean>(`document.querySelector('.menu .danger').disabled`)); await picture('menu-knob')
    await key('Escape'); check('Escape closes the menu', await run<boolean>(`!document.querySelector('.menu')`))
    await menuOf(was.title); await press(`${position + 1} · Renamed Test`, '.menu'); await saved(); check('the position is given back', s().rigKnob[position]!.id === was.id)
    await menuOf('Renamed Test'); await press('Delete…', '.menu'); check('Delete asks', await question() === 'Delete “Renamed Test”?')
    await press('Cancel', 'dialog'); check('Cancel keeps it', titles().includes('Renamed Test'))
    await menuOf('Renamed Test'); await press('Delete…', '.menu'); await press('Delete', 'dialog'); await saved(); check('Delete', !titles().includes('Renamed Test') && titles().length === before)
    // Files, with the system's dialogs answered from here.
    const folder = mkdtempSync(join(tmpdir(), 'oxstomp-')), path = join(folder, 'Mine.oxstomp'), asked: string[] = [], gain = 'AUX 1/out/gain'
    dialog.showSaveDialog = (async (_: unknown, o: Electron.SaveDialogOptions) => { asked.push(basename(o.defaultPath!)); return { canceled: false, filePath: path } }) as unknown as typeof dialog.showSaveDialog
    dialog.showOpenDialog = (async () => { asked.push('open'); return { canceled: false, filePaths: [path] } }) as unknown as typeof dialog.showOpenDialog
    const level = at(gain), title = s().currentPresetName; await click('Preset actions'); await picture('menu-files'); await press('Export to File…', '.menu')
    for (let i = 0; i < 60 && !existsSync(path); i++) await sleep(50)
    check(`exported, as ${asked}`, existsSync(path) && asked.join() === title + '.oxstomp' && JSON.parse(readFileSync(path, 'utf8')).controls[gain][0] === level)
    await drag('Mic 1 pan', 0, 19); await drag('Mic 1 volume', 0, 38); check('a change to lose', s().edited && at(gain) !== level)
    await click('Preset actions'); await press('Import from File…', '.menu'); check('importing over changes asks first', await question() === 'Import a preset?' && asked.length === 1); await picture('import')
    await press('Choose File…', 'dialog'); await sleep(200); await saved()
    check('imported', at(gain) === level && s().edited && s().imported === title && !s().notice && /imported, not saved yet/.test(await run<string>(`document.querySelector('.title p').textContent`))); await picture('imported')
    await press('Save As…'); check('its name is the one suggested', await run<string>(`document.querySelector('dialog input').value`) === freeName(s().banks, title)); await key('Escape')
    // A new preset, asked for over changes, and kept with Save As.
    const cab = s().cab; await click('Preset actions'); await picture('menu-new'); await press('New Preset', '.menu'); check('a new preset over changes asks first', await question() === 'Start a new preset?' && s().imported === title); await picture('new-question')
    await press('Start', 'dialog'); await sleep(200); await saved()
    const neutral = newSound(s().controls), header = () => run<string>(`document.querySelector('.title').innerText.replace(/\\s+/g, ' ')`), texts = () => run<string>(`[...document.querySelectorAll('.save-bar .save')].map(b => b.textContent).join()`)
    check(`new preset, ${Object.keys(neutral).length} values`, Object.keys(neutral).length === 260 && Object.keys(neutral).every(k => agrees(s().controls[k]!, neutral[k]!)) && s().cab === cab && s().isNew && s().edited && !s().notice)
    check('the header says so', await header() === 'New Preset Not saved yet' && !/^Save,/.test(await texts())); await picture('new')
    await click('Preset actions'); check('its menu has nothing about the last preset', await run<boolean>(`document.querySelectorAll('.menu button').length === 5`)); await key('Escape')
    await key('S', [command]); check('saving it asks for a name', await question() === 'Save as New Preset' && await run<string>(`document.querySelector('dialog input').value`) === freeName(s().banks, 'New Preset')); await key('Escape')
    await key('N', [command]); check('the shortcut of New Preset', await question() === 'Start a new preset?'); await key('Return'); check('Return alone doesn’t start it', await question() === null && s().isNew)
    rmSync(folder, { recursive: true })
    const factory = s().banks.at(-1)!.presets.find(p => !p.isUser)!
    await menuOf(factory.title); check('a factory preset can only be assigned', await run<boolean>(`!!document.querySelector('.menu') && ![...document.querySelectorAll('.menu button')].some(e => /Rename|Delete/.test(e.textContent))`)); await key('Escape')
  }

  async function assign() {
    web.focus()
    // The menus are the system's, so the choice is made for them.
    const pick = async (label: string, value: string) => { await run(`(() => { const e = document.querySelector('select[aria-label=${JSON.stringify(label)}]'); e.value = ${JSON.stringify(value)}; e.dispatchEvent(new Event('change', { bubbles: true })) })()`); await sleep(120) }
    const shows = (label: string) => run<string>(`document.querySelector('select[aria-label=${JSON.stringify(label)}]').value`)
    await open('Assign'); await picture('assign')
    check('each position shows its preset', (await Promise.all(s().rigKnob.map(async (p, i) => await shows(`RIG knob position ${i + 1}`) === p.id))).every(Boolean))
    check('rigs A and B show their position', await shows('Rig A') === String(s().rigSlots[0]) && await shows('Rig B') === String(s().rigSlots[1]))
    const here = s().rigPosition, was = s().rigKnob[here]!.id, other = s().banks.at(-1)!.presets.find(p => !s().rigKnob.some(k => k.id === p.id))!.id, label = `RIG knob position ${here + 1}`
    await pick('Rig B', '4'); check('Rig B', s().rigSlots[1] === 4)
    await press('Delay | Reverb'); check('footswitch mode, without unsaved changes', s().footswitchMode === 1 && await question() === null); await picture('assign-delay-reverb')
    await drag('Mic 1 pan', 0, 19)
    await press('A / B | C / D'); check('with them, it asks', await question() === 'Change the footswitches to A / B | C / D?' && s().footswitchMode === 1); await picture('mode-question')
    await press('Cancel', 'dialog'); check('Cancel leaves the mode as it was', s().footswitchMode === 1 && s().edited)
    await pick(label, other); check('assigning over them asks too', /^Assign “/.test(await question() ?? '') && s().rigKnob[here]!.id === was)
    await key('Escape'); check('and leaving puts the old preset back in the menu', await shows(label) === was && s().rigKnob[here]!.id === was)
    await pick(label, other); await press('Assign', 'dialog'); await saved(); check('Assign', s().rigKnob[here]!.id === other && await shows(label) === other)
    await pick(label, was); await saved(); check('and back, without asking', s().rigKnob[here]!.id === was)
    await press('A / B | C / D'); check('four rigs', s().footswitchMode === 2 && await run<number>(`document.querySelectorAll('.rig-slots select').length`) === 4)
  }
}
