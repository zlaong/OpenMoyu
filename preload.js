const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('petAPI', {
  getState: () => ipcRenderer.invoke('pet:get-state'),
  onState: (callback) => {
    const listener = (_event, state) => callback(state)
    ipcRenderer.on('pet:state', listener)
    return () => ipcRenderer.removeListener('pet:state', listener)
  },
  setIgnoreMouse: (ignore) => ipcRenderer.send('pet:set-ignore-mouse', ignore),
  openOpencode: () => ipcRenderer.send('pet:open-opencode'),
  dragStart: () => ipcRenderer.send('pet:drag-start'),
  dragEnd: () => ipcRenderer.send('pet:drag-end'),
  onHibernation: (callback) => {
    const listener = (_event, payload) => callback(payload)
    ipcRenderer.on('pet:hibernation', listener)
    return () => ipcRenderer.removeListener('pet:hibernation', listener)
  },
})

contextBridge.exposeInMainWorld('menubarAPI', {
  getState: () => ipcRenderer.invoke('menubar:get-state'),
  action: (name) => ipcRenderer.send('menubar:action', name),
  command: (name, payload) => ipcRenderer.invoke('menubar:command', name, payload),
  resize: (height) => ipcRenderer.send('menubar:resize', height),
  onState: (callback) => {
    const listener = (_event, state) => callback(state)
    ipcRenderer.on('menubar:state', listener)
    return () => ipcRenderer.removeListener('menubar:state', listener)
  },
})

contextBridge.exposeInMainWorld('settingsAPI', {
  get: () => ipcRenderer.invoke('settings:get'),
  update: (patch) => ipcRenderer.invoke('settings:update', patch),
  testConnection: (patch) => ipcRenderer.invoke('settings:test-connection', patch),
  onState: (callback) => {
    const listener = (_event, state) => callback(state)
    ipcRenderer.on('settings:state', listener)
    return () => ipcRenderer.removeListener('settings:state', listener)
  },
  close: () => ipcRenderer.send('settings:close'),
})
