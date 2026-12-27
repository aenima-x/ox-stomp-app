import { access } from 'node:fs/promises'
import { SerialPort } from 'serialport'
import type { Port } from './client.ts'
import { FrameSplitter } from './cobs.ts'
import { OxError } from './errors.ts'

/** Name of the pedal's serial port, or undefined when it is not plugged in. */
export async function findPort(): Promise<string | undefined> {
  const pedal = (await SerialPort.list()).find(p => parseInt(p.vendorId ?? '', 16) === 0x2b5a && parseInt(p.productId ?? '', 16) === 0x0038)
  return pedal?.path.replace('/dev/tty.', '/dev/cu.') // macOS lists the name that is for incoming calls
}

export class NodePort implements Port {
  private readonly port: SerialPort
  private readonly splitter = new FrameSplitter()
  private wake?: ReturnType<typeof setInterval>
  private watch?: ReturnType<typeof setInterval>

  private constructor(port: SerialPort) { this.port = port }

  /**
   * In plain Node on macOS the module isn't told of new data until something else wakes the program, so a timer does.
   * Inside Electron it works without it.
   * `waking` forces that on or off, to test it.
   */
  static async open(path: string, waking = process.platform === 'darwin'): Promise<NodePort> {
    const port = new SerialPort({ path, baudRate: 115200, highWaterMark: 65536, autoOpen: false })
    await new Promise<void>((resolve, reject) => port.open(e => e ? reject(new OxError('cannotOpen', e.message)) : resolve()))
    const self = new NodePort(port)
    port.on('error', () => {}) // unplugging also closes the port, which is what counts
    if (waking) self.wake = setInterval(() => {}, 5)
    // On Linux the module doesn't notice the unplugging: it goes on reading nothing, as fast as it can.
    if (process.platform !== 'win32') self.watch = setInterval(() => { access(path).catch(() => self.close()) }, 500)
    return self
  }

  start(frame: (bytes: Uint8Array) => void, ended: () => void) {
    this.port.on('close', () => { this.stopTimers(); ended() })
    this.port.on('data', (bytes: Buffer) => { for (const f of this.splitter.push(bytes)) frame(f) })
  }

  write(bytes: Uint8Array): Promise<void> {
    return new Promise((resolve, reject) => this.port.write(Buffer.from(bytes), e => e ? reject(e) : resolve()))
  }

  private stopTimers() { clearInterval(this.wake); clearInterval(this.watch) }

  async close(): Promise<void> {
    this.stopTimers()
    if (this.port.isOpen) await new Promise<void>(resolve => this.port.close(() => resolve()))
  }
}
