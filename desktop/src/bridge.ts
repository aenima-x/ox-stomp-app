// What the page and the main process say to each other. The page can ask for these actions and nothing else.
import type { Control } from './app/controls.ts'
import type { State } from './app/model.ts'
import type { UpdateAction, UpdateState } from './app/updates.ts'

type Kind = 'keys' | 'number' | 'text' | 'flag'
/** The model's methods the page may call, and what each one takes. */
export const actions = {
  set: ['keys', 'number'], choose: ['keys', 'number'], setEditing: ['keys', 'flag'], setCompressor: ['flag'], setBypass: ['flag'], setMute: ['keys', 'flag'], setSolo: ['keys', 'flag'],
  setCab: ['number'], setMic: ['number', 'number'], setRigSlot: ['number', 'number'], setFootswitchMode: ['number'], dismissNotice: [],
  newPreset: [], load: ['text'], saveAs: ['text'], replace: ['text'], rename: ['text', 'text'], delete: ['text'], assign: ['text', 'number'],
} as const satisfies Record<string, readonly Kind[]>
export type Action = keyof typeof actions

const fits: Record<Kind, (v: unknown) => boolean> = {
  keys: v => Array.isArray(v) && v.length < 20 && v.every(k => typeof k === 'string'), number: Number.isFinite, text: v => typeof v === 'string', flag: v => typeof v === 'boolean',
}
export function isAllowed(name: unknown, args: unknown): name is Action {
  if (typeof name !== 'string' || !Object.hasOwn(actions, name) || !Array.isArray(args)) return false
  const wanted: readonly Kind[] = actions[name as Action]
  return args.length === wanted.length && wanted.every((kind, i) => fits[kind](args[i]))
}

/** Only what changed since the last one. Controls are sent one by one, or all of them the first time. */
export interface Patch { state: Partial<Omit<State, 'controls'>>, controls: Record<string, Control>, fresh: boolean }

export function difference(old: State | undefined, now: State): Patch {
  const state: Record<string, unknown> = {}, controls: Record<string, Control> = {}
  for (const k of Object.keys(now) as (keyof State)[]) if (k !== 'controls' && old?.[k] !== now[k]) state[k] = now[k]
  const fresh = !old || Object.keys(old.controls).some(k => !(k in now.controls))
  if (old?.controls !== now.controls) for (const [k, c] of Object.entries(now.controls)) if (fresh || old!.controls[k] !== c) controls[k] = c
  return { state, controls, fresh }
}

export function patched(old: State | undefined, p: Patch): State {
  return { ...old, ...p.state, controls: p.fresh ? p.controls : { ...old?.controls, ...p.controls } } as State
}

export interface Bridge {
  call(action: Action, ...args: unknown[]): void
  /** Asks where, with the system's own dialog, and exports the current sound or imports one. */
  file(what: 'import' | 'export'): void
  /** Starts the patches; the first one is complete. */
  listen(heard: (p: Patch) => void): void
  /** About newer versions of the app: looks for one and answers with a dialog, opens the download page, hides the notice, or turns the daily check on or off. */
  update(what: UpdateAction): void
  listenUpdates(heard: (s: UpdateState) => void): void
  /** Makes everything smaller where the window is too small for it. */
  zoom(factor: number): void
}
