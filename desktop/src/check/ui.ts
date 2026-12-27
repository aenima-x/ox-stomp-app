import type { BrowserWindow, KeyboardInputEvent } from 'electron'
import { writeFile } from 'node:fs/promises'
import { join } from 'node:path'
import { indexOf, isOn } from '../app/controls.ts'
import { sleep, type Model } from '../app/model.ts'

/** Uses the page as a person would, with mouse events, and compares with the model. Controls are found by their accessible name. */
export async function checkPage(window: BrowserWindow, model: Model, folder: string, mayTouch: boolean): Promise<boolean> {
  const web = window.webContents, s = () => model.state, at = (key: string) => s().controls[key]?.normalized ?? -1
  let ok = true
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
  await picture('cab')
  if (!mayTouch) return ok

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

  const other = s().banks[1]!.presets[1]!
  await run(`document.querySelectorAll('.banks section')[1].querySelectorAll('button')[1].click()`); await sleep(300)
  check(`loads ${other.title}`, s().currentPreset === other.id && await run<string>(`document.querySelector('h1').textContent`) === other.title)
  await run(`(() => { const i = document.querySelector('input'); i.value = 'TWIN'; i.dispatchEvent(new Event('input', { bubbles: true })) })()`); await sleep(100)
  check('search', await run<boolean>(`(() => { const t = [...document.querySelectorAll('.preset')].map(e => e.title); return t.length > 0 && t.length < 60 && t.every(x => /twin/i.test(x)) })()`))
  await run(`(() => { const i = document.querySelector('input'); i.value = ''; i.dispatchEvent(new Event('input', { bubbles: true })) })()`)
  await click('Hide the presets'); await picture('no-presets'); await click('Show the presets')

  // Nothing may be cut off, whatever the size of the window.
  for (const [w, h] of [[1100, 792], [1366, 700], [1920, 1040], [900, 560]] as const) {
    window.setContentSize(w, h); await sleep(500)
    await picture(`window-${w}`)
    const cut = await run<string[]>(`[...document.querySelectorAll('button, [role=slider], select, .tape')].filter(e => !e.closest('.banks')).filter(e => { const r = e.getBoundingClientRect(); return r.width && (r.left < -1 || r.top < -1 || r.right > innerWidth + 1 || r.bottom > innerHeight + 1) }).map(e => e.ariaLabel || e.textContent)`)
    const scrolls = await run<boolean>(`(() => { const e = document.querySelector('.editor'); return e.scrollHeight > e.clientHeight + 1 || e.scrollWidth > e.clientWidth + 1 })()`)
    check(`everything fits in ${w} x ${h}, at ${Math.round(web.getZoomFactor() * 100)} % ${cut}`, !cut.length && !scrolls)
  }
  check('no warnings', !model.notices.length)
  return ok
}
