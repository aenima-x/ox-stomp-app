export type Failure = 'cannotOpen' | 'disconnected' | 'timeout' | 'pedal' | 'forbidden' | 'unexpected'

/** Errors the pedal gives now and then for a command that is fine. */
export const passing = new Set(['device.database_error'])

export class OxError extends Error {
  readonly kind: Failure
  readonly detail: string
  constructor(kind: Failure, detail = '') {
    super(describe(kind, detail))
    this.name = 'OxError'
    this.kind = kind
    this.detail = detail
  }
}

function describe(kind: Failure, d: string): string {
  switch (kind) {
    case 'cannotOpen': return /permission denied/i.test(d)
      ? `This user may not open the pedal's port (${d}). Add yourself to the group it belongs to, usually with “sudo usermod -aG dialout $USER”, and log in again.`
      : `Couldn't open the pedal's port (${d}). If another app is using the pedal, such as UA Connect, quit it and try again.`
    case 'disconnected': return 'The pedal was disconnected.'
    case 'timeout': return `The pedal didn't respond (${d}).`
    case 'pedal': return passing.has(d) ? `The pedal couldn't store the last change, even after several tries (${d}). The window shows what it has now.` : `The pedal rejected the command: ${d}.`
    case 'forbidden': return `Command blocked for safety: ${d}.`
    case 'unexpected': return `Unexpected response: ${d}.`
  }
}
