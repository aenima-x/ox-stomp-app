// Everything this app is ever allowed to change. Firmware, registration, reboot, preset folders and imports are
// deliberately unreachable. Presets are only written through OxClient's own calls, which refuse factory presets.
// The Mac app has the same list, in Sources/OxKit/OxClient.swift: change both.

/** `mixer` is the pedal's internal audio engine. It is only read. */
export const Service = { panel: 4715, engine: 4718, mixer: 4740, system: 4792 } as const
export type Service = keyof typeof Service

export const presets = '/presets/devices/ox-stomp'
export const presetLoad = presets + '/load'
const presetWrites = new Set(['save', 'save_as', 'rename', 'delete'].map(c => `${presets}/${c}`))

const panel = '/panel/emperor_state/'
const panelProperties = new Set(['bypassed', 'current_cab_selection', 'current_mic1_selection', 'current_mic2_selection', 'current_rig_index', 'right_footswitch_mode'])
const rigUIDs = new Set([1, 2, 3, 4, 5, 6].map(n => `rig_uid_${n}`)), rigSlots = new Set(['A', 'B', 'C', 'D'].map(s => `rig_${s}_index`))

export function allowsSet(service: Service, path: string): boolean {
  switch (service) {
    case 'panel': {
      const name = path.slice(panel.length)
      return path.startsWith(panel) && (panelProperties.has(name) || rigUIDs.has(name) || rigSlots.has(name))
    }
    case 'engine': return path.startsWith('/devices/') && path.includes('/controls/') && path.endsWith('/normalized_value')
    default: return false
  }
}

/** The pedal stores any rig assignment without checking it, so it's checked here. */
export function allowsValue(path: string, value: unknown): boolean {
  const name = path.slice(path.lastIndexOf('/') + 1)
  if (rigUIDs.has(name)) return typeof value === 'string' && /^[0-9a-f]{32}$/.test(value)
  if (rigSlots.has(name)) return Number.isInteger(value) && (value as number) >= 0 && (value as number) <= 5
  if (name === 'normalized_value') return Number.isFinite(value) // JSON would turn anything else into null
  return value !== undefined
}

export function allowsPost(service: Service, path: string): boolean { return service === 'engine' && (path === presetLoad || presetWrites.has(path)) }

/** The name is also a file name on the pedal. */
export function isSafePresetName(name: string): boolean {
  return name !== '' && new TextEncoder().encode(name).length <= 200 && !name.startsWith('.') && !/[\/\\\u0000-\u001f\u007f]/.test(name)
}
