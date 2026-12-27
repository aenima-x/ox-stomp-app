import { createContext, type RefObject } from 'preact'
import { useContext, useLayoutEffect, useRef, useState } from 'preact/hooks'

/** How much larger than its design size something is drawn. The console sets it; its CSS `zoom` does the rest. */
export const Scale = createContext(1)

/** A canvas as sharp as the screen allows, drawn again only when `deps` change. */
export function Canvas({ width, height, draw, deps }: { width: number, height: number, draw: (c: CanvasRenderingContext2D, sharp: number) => void, deps: unknown[] }) {
  const ref = useRef<HTMLCanvasElement>(null), sharp = useContext(Scale) * devicePixelRatio
  useLayoutEffect(() => {
    const canvas = ref.current!, c = canvas.getContext('2d')!
    canvas.width = Math.round(width * sharp); canvas.height = Math.round(height * sharp)
    c.scale(canvas.width / width, canvas.height / height)
    draw(c, sharp)
  }, [width, height, sharp, ...deps])
  return <canvas ref={ref} style={{ width, height, display: 'block' }} />
}

/** The size of an element, kept up to date. */
export function useSize<T extends HTMLElement>(): [RefObject<T>, { width: number, height: number }] {
  const ref = useRef<T>(null), [size, setSize] = useState({ width: 0, height: 0 })
  useLayoutEffect(() => {
    const read = () => { const { clientWidth: width, clientHeight: height } = ref.current!; setSize(s => s.width === width && s.height === height ? s : { width, height }) }
    const watch = new ResizeObserver(read)
    watch.observe(ref.current!)
    read()
    return () => watch.disconnect()
  }, [])
  return [ref, size]
}
