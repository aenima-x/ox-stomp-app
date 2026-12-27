import { contextBridge, ipcRenderer, webFrame } from 'electron'
import type { Bridge } from './bridge.ts'

const bridge: Bridge = {
  call: (action, ...args) => ipcRenderer.send('call', action, args),
  listen(heard) { ipcRenderer.on('patch', (_, p) => heard(p)); ipcRenderer.send('listen') },
  zoom: factor => webFrame.setZoomFactor(Math.min(Math.max(factor, 0.5), 1)),
}
contextBridge.exposeInMainWorld('ox', bridge)
