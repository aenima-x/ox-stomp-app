// Metal and wood, computed once from noise, and given to the style sheet as pictures.

function hash(x: number, y: number): number {
  let h = Math.imul(x, 374761393) + Math.imul(y, 668265263) + 1274126177 | 0
  h = Math.imul(h ^ h >>> 13, 1274126177)
  return ((h ^ h >>> 16) & 0xffff) / 65535
}
function noise(x: number, y: number): number {
  const i = Math.floor(x), j = Math.floor(y), u = x - i, v = y - j, a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
  return (hash(i, j) * (1 - a) + hash(i + 1, j) * a) * (1 - b) + (hash(i, j + 1) * (1 - a) + hash(i + 1, j + 1) * a) * b
}

async function picture(name: string, w: number, h: number, pixel: (x: number, y: number) => [number, number, number, number]) {
  const canvas = new OffscreenCanvas(w, h), c = canvas.getContext('2d')!, image = c.createImageData(w, h)
  for (let y = 0, o = 0; y < h; y++) for (let x = 0; x < w; x++) for (const v of pixel(x, y)) image.data[o++] = v * 255
  c.putImageData(image, 0, 0)
  document.documentElement.style.setProperty(name, `url(${URL.createObjectURL(await canvas.convertToBlob())})`)
}

/** Fine streaks to lay over any metal colour. */
void picture('--brushed', 1880, 300, (x, y) => {
  const v = 0.6 * noise(x * 0.9, y * 0.012) + 0.4 * noise(x * 0.35 + 90, y * 0.006) - 0.5
  return v > 0 ? [1, 1, 1, v * 0.31] : [0, 0, 0, -v * 0.2356]
})
void picture('--across', 640, 640, (x, y) => {
  const v = 0.6 * noise(y * 0.9, x * 0.012) + 0.4 * noise(y * 0.35 + 90, x * 0.006) - 0.5
  return v > 0 ? [1, 1, 1, v * 0.275] : [0, 0, 0, -v * 0.209]
})
void picture('--wood', 96, 900, (x, y) => {
  const bend = 5 * noise(x * 0.02, y * 0.006)
  let grain = 0
  for (let n = 0, amp = 0.5, f = 1; n < 5; n++, amp *= 0.5, f *= 2.05) grain += amp * noise((x + bend * 6) * 0.075 * f, y * 0.0042 * f + 40)
  const dark = Math.min(Math.max((grain - 0.4) * 3.4, 0), 1), fine = 0.05 * (noise(x * 0.8, y * 0.03) - 0.5)
  return [0.53 - 0.36 * dark + fine, 0.275 - 0.205 * dark + fine, 0.145 - 0.115 * dark + fine, 1]
})
