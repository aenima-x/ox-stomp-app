import { contextBridge, ipcRenderer, webFrame } from 'electron'
import type { Bridge } from './bridge.ts'

const bridge: Bridge = {
  call: (action, ...args) => ipcRenderer.send('call', action, args),
  file: what => ipcRenderer.send('file', what),
  listen(heard) { ipcRenderer.on('patch', (_, p) => heard(p)); ipcRenderer.send('listen') },
  update: what => ipcRenderer.send('update', what),
  listenUpdates(heard) { ipcRenderer.on('updates', (_, s) => heard(s)); ipcRenderer.send('listen-updates') },
  zoom: factor => webFrame.setZoomFactor(Math.min(Math.max(factor, 0.5), 1)),
}
contextBridge.exposeInMainWorld('ox', bridge)
