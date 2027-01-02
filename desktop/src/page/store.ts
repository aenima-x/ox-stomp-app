import type { Control } from '../app/controls.ts'
import type { State } from '../app/model.ts'
import type { UpdateState } from '../app/updates.ts'
import type { OpenMenu, Prompt } from './saving.tsx'
import { patched, type Action, type Bridge } from '../bridge.ts'

declare global { interface Window { ox: Bridge } }

export const tabs = { cab: 'Cab & Mics', eq: 'EQ', comp: 'Compressor', delay: 'Delay', reverb: 'Reverb', pedal: 'Assign' } as const
export type Tab = keyof typeof tabs
/** The equalizers, in the mixer's order. The room is two linked channels. */
export const equalizers = {
  mic1: { title: 'Mic 1', prefixes: ['AUX 1/effect_1/'] }, mic2: { title: 'Mic 2', prefixes: ['AUX 2/effect_1/'] },
  room: { title: 'Room', prefixes: ['AUX 3/effect_1/', 'AUX 4/effect_1/'] }, master: { title: 'Master', prefixes: ['MASTER/effect_0/'] },
}
export type EQTarget = keyof typeof equalizers

/** What belongs to the window and not to the pedal. */
interface Look { tab: Tab, eqTarget: EQTarget, search: string, showsPresets: boolean, prompt?: Prompt, menu?: OpenMenu }

/** The pedal, as the main process tells it. Undefined until the first message. */
export let pedal: State | undefined
export let look: Look = { tab: 'cab', eqTarget: 'master', search: '', showsPresets: localStorage.getItem('showsPresets') !== 'no' }

/** About newer versions of this app. */
export let updates: UpdateState = { current: '', automatic: true }

let changed = () => {}
export function start(draw: () => void) {
  changed = draw
  window.ox.listenUpdates(s => { updates = s; changed() })
  window.ox.listen(p => { 
    pedal = patched(pedal, p)
    if (pedal.status !== 'connected') look = { ...look, prompt: undefined, menu: undefined } // the question may no longer make sense
    changed()
  })
}
export function show(patch: Partial<Look>) {
  look = { ...look, ...patch }
  if ('showsPresets' in patch) localStorage.setItem('showsPresets', look.showsPresets ? 'yes' : 'no')
  changed()
}
export const call = (action: Action, ...args: unknown[]) => window.ox.call(action, ...args)
export const control = (key: string): Control | undefined => pedal?.controls[key]
