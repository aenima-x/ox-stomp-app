// The sound a new preset starts from: faders at 0 dB, everything centred, and the equalizers and effects flat and off.
// The same as in the Mac app (NewPreset.swift): change both. `src/check/files.json` has the whole list, for both apps' checks.

/** Its name until it's saved. */
export const newName = 'New Preset'

const zero = 43 / 55 // where a fader reads 0 dB
const band = (id: string, freq: number, q: number, shelf: number) => ({ [id + '_enable']: 1, [id + '_freq']: freq, [id + '_gain']: 0.5, [id + '_q']: q, [id + '_shelf_enable']: shelf, [id + (id === 'lf' ? '_shelf_type' : '_shelftype')]: 0 })
/** Off, and flat if it's turned on. The bands are at 120 Hz, 400 Hz, 1 kHz, 4 kHz and 7 kHz. */
const equalizer = {
  a_b_select: 0, type: 0, master_enable: 0, master_level: 0.5, lc_enable: 0, lc_freq: 0, lc_type: 0, hc_enable: 0, hc_freq: 1, hc_type: 0,
  ...band('lf', 0.5981, 0, 1), ...band('lmf', 0.8646, 0.5, 0), ...band('mf', 0.5624, 0.5, 0), ...band('hmf', 0.4996, 0.5, 0), ...band('hf', 0.5441, 0, 1),
}
const microphone = { effect_0: { axis: 1, hp: 0 }, effect_1: equalizer, out: { gain: zero, mute: 0, pan: 0.5 } }
const room = { effect_0: { room_balance: 0.5, room_damp: 0, room_hp: 0 }, effect_1: equalizer, out: { gain: zero, mute: 0 } } // its two sides keep their own pans
const channels: Record<string, Record<string, Record<string, number>>> = {
  'AUX 1': microphone, 'AUX 2': microphone, 'AUX 3': room, 'AUX 4': room,
  MASTER: {
    effect_0: equalizer,
    effect_1: { meter: 0, input: 0.652, output: 0.497, ratio: 0, attack: 0.3, release: 1 }, // the meter switch is its power
    effect_2: { power: 0, mode: 0, sync: 0, link: 1, delay_a: 0.14, delay_b: 0.14, recirc: 0.65, mix: 0.75, level: 0.5, hi_pass: 0, lo_pass: 1, pan_link: 1, pan_a: 0, pan_b: 1, rate: 0, depth: 0, lfo: 0.6, mute_a: 0, mute_b: 0, wet_solo: 0 },
    effect_3: { power: 0, plate_a_b_c: 0.5, reverb_time: 0.37, pre_delay: 0, mix: 0.5, bass: 0.5, treble: 0.5, width: 1, balance: 0.5, mod_rate: 0, mod_depth: 0, input_filter: 0, wet_solo: 0 },
    out: { gain: zero },
  },
}

/** What a new preset changes, of what this pedal has. The cabinet, the microphones, the speaker and the rest stay as they are. */
export const newSound = (here: Record<string, unknown>): Record<string, number> => Object.fromEntries(
  Object.entries(channels).flatMap(([c, slots]) => Object.entries(slots).flatMap(([s, controls]) => Object.entries(controls).map(([k, v]) => [`${c}/${s}/${k}`, v] as const))).filter(([k]) => Object.hasOwn(here, k)))
