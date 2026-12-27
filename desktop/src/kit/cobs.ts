// COBS framing with a CRC-7 per 253-byte block, as used on the pedal's serial port.

const table = Uint8Array.from({ length: 256 }, (_, i) => {
  let c = i
  if (c & 0x80) c ^= 0x89
  for (let n = 0; n < 7; n++) {
    c <<= 1
    if (c & 0x80) c ^= 0x89
  }
  return c & 0x7f
})

function crc7(bytes: Uint8Array): number {
  let c = 0
  for (const b of bytes) c = table[(b ^ (c << 1)) & 0xff]!
  return c
}

/** Returns a complete frame, including both zero delimiters. */
export function encode(payload: Uint8Array): Uint8Array<ArrayBuffer> {
  const out = [0]
  let start = 0
  do {
    const chunk = payload.subarray(start, start + 253)
    let mark = out.push(1) - 1 // the length of each run of non-zero bytes goes in front of it
    for (const b of [...chunk, crc7(chunk) + 1]) {
      if (b === 0) mark = out.push(1) - 1
      else { out.push(b); out[mark]!++ }
    }
    start += 253
  } while (start < payload.length)
  out.push(0)
  return Uint8Array.from(out)
}

/** Decodes the bytes between two delimiters. Throws if they are damaged. */
export function decode(frame: Uint8Array): Uint8Array {
  const out = new Uint8Array(frame.length)
  let size = 0
  for (let start = 0; start < frame.length; start += 255) {
    const block = frame.subarray(start, start + 255), first = size
    let i = 0
    while (i < block.length) {
      const next = i + block[i]!
      if (next <= i || next > block.length) throw new Error('framing')
      out.set(block.subarray(i + 1, next), size)
      size += next - i - 1
      i = next
      if (i < block.length) out[size++] = 0
    }
    if (size === first) throw new Error('crc')
    size--
    if (out[size] !== crc7(out.subarray(first, size)) + 1) throw new Error('crc')
  }
  return out.slice(0, size)
}

/** Cuts the incoming bytes at the zero delimiters, however they were split on the way. */
export class FrameSplitter {
  private pending: Uint8Array[] = []

  push(bytes: Uint8Array): Uint8Array[] {
    const frames: Uint8Array[] = []
    let start = 0
    while (true) {
      const end = bytes.indexOf(0, start)
      if (end < 0) break
      const frame = join([...this.pending, bytes.subarray(start, end)])
      this.pending = []
      if (frame.length) frames.push(frame)
      start = end + 1
    }
    if (start < bytes.length) this.pending.push(new Uint8Array(bytes.subarray(start))) // a copy: the reader may reuse its buffer
    return frames
  }
}

function join(parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0))
  let at = 0
  for (const p of parts) { out.set(p, at); at += p.length }
  return out
}
