const { app, BrowserWindow, Tray, Menu, nativeImage, ipcMain, screen, shell } = require('electron')
const path = require('node:path')
const fs = require('node:fs')
const os = require('node:os')
const { execFile } = require('node:child_process')

const DEFAULT_CONFIG = {
  connectionMode: 'local',
  opencodeUrl: '',
  opencodePassword: '',
  tokenHubUrl: '',
  petVisible: true,
  alwaysOnTop: true,
  pos: null,
  skinMode: 'auto',
  skinId: 'deepseek',
  scale: 1,
}

const BASE_W = 360
const BASE_H = 300
const SCALE_MIN = 0.6
const SCALE_MAX = 1.8
const SKIN_SWITCH_DEBOUNCE = 1200

const SKINS = {
  deepseek: { label: '蓝毛小女仆', modelLabel: 'DeepSeek' },
  claude: { label: '花花娘', modelLabel: 'Claude' },
  gpt: { label: '白龙娘', modelLabel: 'GPT' },
  gemini: { label: '猫娘', modelLabel: 'Gemini' },
}

// 状态机参数（沿用 fish-pet 的节奏）
const T = {
  TICK: 250,
  STABLE: 1200,
  HOLD_WORKING: 2500,
  TAIL_THINKING: 3000,
  RESULT_MAX: 4000,
  DWELL: 4000,
  FORCE_AFTER: 3000,
  ATOMIC: 4500,
  DEDUP: 2000,
}

const TOOL_NAMES = {
  shell: '跑命令',
  bash: '跑命令',
  execute: '跑代码',
  terminal: '跑命令',
  command: '跑命令',
  pty: '跑命令',
  shell_command: '跑命令',
  read: '读文件',
  read_file: '读文件',
  view: '看文件',
  cat: '读文件',
  open: '打开文件',
  edit: '改文件',
  write: '写文件',
  apply_patch: '改文件',
  patch: '改文件',
  multiedit: '改文件',
  replace: '改文件',
  edit_file: '改文件',
  write_file: '写文件',
  grep: '搜代码',
  glob: '找文件',
  list: '列目录',
  ls: '列目录',
  webfetch: '读网页',
  websearch: '搜网页',
  web_search: '搜网页',
  search: '搜索',
  find: '查找',
  browser: '开浏览器',
  browse: '开浏览器',
  fetch: '抓网页',
  task: '派任务',
  subagent: '派任务',
  todowrite: '记待办',
  todo: '记待办',
  plan: '做计划',
  skill: '用技能',
  question: '等你回答',
  ask: '等你回答',
  ask_user: '等你回答',
  gear: '干活',
}
const EXTERNAL_TOOL_LABEL = '外部工具'

let config = { ...DEFAULT_CONFIG }
let tray = null
let trayMenu = null
let petWin = null
let menubarWin = null
let menubarHideTimer = null
let settingsWin = null
let effectiveSkinId = 'deepseek'
let pendingSkin = null
let pendingSkinSince = 0
let lastSettingsKey = ''
let tickTimer = null
let syncTimer = null
let metaTimer = null
let dragTimer = null
let dragStartCursor = null
let dragStartWin = null
let quitting = false

// ---------- 运行状态 ----------
const sessionsMeta = new Map() // sid -> { title, model, agent }
const running = new Set()
const awaitingSessions = new Set()
const awaitingInfo = new Map() // sid -> { kind, label, detail, at }
const sig = new Map() // sid -> { openTools: [{ id, name }], lastDelta, lastToolEnd, lastToolName }
const toolStats = new Map() // sid -> [{ id, name, at }]
const doneDedup = new Map()

let sseAbortController = null
let sseConnected = false
let syncedOnce = false
let connectErrors = 0
let offlineError = null
let lastSyncOk = 0
let lastAnyActivity = 0

let curTier = null
let cand = null
let candSince = 0
let pending = null
let clipStart = 0
let atomic = null // { kind: 'success' | 'error', start, sid }
let lastActiveSid = null
let lastActiveTitle = ''
let lastActiveModel = ''
let moodSince = Date.now()
let currentMood = 'connecting'
let latestState = {
  mood: 'connecting',
  count: 0,
  title: '',
  model: '',
  tool: null,
  sessions: [],
  since: moodSince,
  error: null,
}
let lastMenuKey = ''
let lastPublishKey = ''
let lastPublishAt = 0

const MOOD_LABEL = {
  working: '干活中',
  thinking: '思考中',
  result: '整理中',
  waiting: '等你',
  success: '完成',
  error: '出错',
  idle: '空闲',
  offline: '离线',
  connecting: '连接中',
}

function configFile() {
  return path.join(app.getPath('userData'), 'config.json')
}

function migrateLegacyConfig() {
  try {
    const target = configFile()
    if (fs.existsSync(target)) return
    const legacy = path.join(app.getPath('appData'), 'OpenCodePet', 'config.json')
    if (fs.existsSync(legacy)) {
      fs.mkdirSync(path.dirname(target), { recursive: true })
      fs.copyFileSync(legacy, target)
    }
  } catch {}
}

function logError(message) {
  try {
    fs.appendFileSync(path.join(app.getPath('userData'), 'error.log'), `[${new Date().toISOString()}] ${message}\n`)
  } catch {}
}

function normalizeConfig() {
  if (config.connectionMode !== 'custom') config.connectionMode = 'local'
  config.opencodeUrl = typeof config.opencodeUrl === 'string' ? config.opencodeUrl.trim() : ''
  config.opencodePassword = typeof config.opencodePassword === 'string' ? config.opencodePassword : ''
  config.tokenHubUrl = typeof config.tokenHubUrl === 'string' ? config.tokenHubUrl.trim() : ''
  if (config.skinMode !== 'fixed') config.skinMode = 'auto'
  if (!SKINS[config.skinId]) config.skinId = 'deepseek'
  const s = Number(config.scale)
  config.scale = Number.isFinite(s) ? Math.min(SCALE_MAX, Math.max(SCALE_MIN, s)) : 1
}

function loadConfig() {
  migrateLegacyConfig()
  let migrated = false
  try {
    const saved = JSON.parse(fs.readFileSync(configFile(), 'utf8'))
    config = { ...DEFAULT_CONFIG, ...saved }
    // 旧版本没有 connectionMode：填过远程地址/密码的当自定义，否则用本地服务
    if (!saved.connectionMode) {
      config.connectionMode = (saved.opencodeUrl || saved.opencodePassword) ? 'custom' : 'local'
      migrated = true
    }
    delete config.apiUrl
  } catch {
    config = { ...DEFAULT_CONFIG }
  }
  normalizeConfig()
  effectiveSkinId = config.skinMode === 'fixed' ? config.skinId : 'deepseek'
  if (migrated) saveConfig()
}

function localServiceFileCandidates() {
  const home = os.homedir()
  return [
    path.join(home, '.local', 'state', 'opencode', 'service.json'),
    path.join(home, '.config', 'opencode', 'service.json'),
  ]
}

/** 自动检测本机 OpenCode 后台服务（service.json 由 OpenCode 自己维护） */
function localServiceInfo() {
  for (const file of localServiceFileCandidates()) {
    try {
      const data = JSON.parse(fs.readFileSync(file, 'utf8'))
      if (data && typeof data.password === 'string') {
        const url = typeof data.url === 'string' && data.url ? data.url : 'http://127.0.0.1:4096'
        return { url: url.replace(/\/+$/, ''), password: data.password }
      }
    } catch {}
  }
  return null
}

/** 解析当前生效的 OpenCode 服务地址与密码 */
function currentServer() {
  if (config.connectionMode === 'local') {
    const local = localServiceInfo()
    if (!local) throw new Error('未检测到本地 OpenCode 服务，请确认 OpenCode 正在运行，或在设置里填写自定义地址')
    return local
  }
  const url = (config.opencodeUrl || '').trim().replace(/\/+$/, '')
  if (!url) throw new Error('还没有填写 OpenCode 服务地址')
  if (!/^https?:\/\//i.test(url)) throw new Error('服务地址需要以 http:// 或 https:// 开头')
  return { url, password: config.opencodePassword || '' }
}

function restartConnection() {
  if (sseAbortController) {
    try { sseAbortController.abort() } catch {}
    sseAbortController = null
  }
  sseConnected = false
  connectErrors = 0
  offlineError = null
  syncedOnce = false
  running.clear()
  awaitingSessions.clear()
  awaitingInfo.clear()
  sig.clear()
  toolStats.clear()
  doneDedup.clear()
  curTier = null
  cand = null
  candSince = 0
  pending = null
  atomic = null
  currentMood = 'connecting'
  moodSince = Date.now()
  lastActiveSid = null
  lastActiveTitle = ''
  lastActiveModel = ''
  publishState(true)
  void syncSessionsMeta()
  void syncActive(true)
}

function saveConfig() {
  try {
    fs.mkdirSync(path.dirname(configFile()), { recursive: true })
    fs.writeFileSync(configFile(), JSON.stringify(config, null, 2))
  } catch {}
}

function shortTitle(title, max = 26) {
  const t = String(title || '').replace(/\s+/g, ' ').trim()
  return t.length > max ? `${t.slice(0, max)}…` : t
}

function fmtDuration(ms) {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 60) return `${s} 秒`
  const m = Math.floor(s / 60)
  if (m < 60) return `${m} 分钟`
  return `${Math.floor(m / 60)} 小时 ${m % 60} 分钟`
}

const normTool = (name) => String(name || '').trim().toLowerCase()
function toolLabel(name) {
  const k = normTool(name)
  if (TOOL_NAMES[k]) return TOOL_NAMES[k]
  if (!k || k === 'tool') return '干活'
  return EXTERNAL_TOOL_LABEL
}
function shortText(value, max = 36) {
  const t = String(value ?? '').replace(/\s+/g, ' ').trim()
  return t.length > max ? `${t.slice(0, max)}…` : t
}
/** OpenCode 的 execute（代码模式）会通过 tools.xxx 调用 MCP/外部工具，按真正被调用的工具归类 */
function effectiveToolName(name, input) {
  if (normTool(name) !== 'execute' || !input || typeof input !== 'object') return name
  const code = typeof input.code === 'string' ? input.code : ''
  if (!code) return name
  const re = /tools\s*(?:\[\s*["']([^"']+)["']\s*\]|\.([A-Za-z_$][\w$]*))/g
  const match = re.exec(code)
  const target = match && (match[1] || match[2])
  return target ? normTool(target) : name
}

const PERMISSION_ACTIONS = {
  shell: '跑命令',
  bash: '跑命令',
  execute: '执行',
  edit: '改文件',
  write: '写文件',
  apply_patch: '改文件',
  read: '读文件',
  webfetch: '读网页',
  websearch: '搜网页',
  external_directory: '访问外部目录',
}
function permissionWaitInfo(data) {
  const action = String(data?.action || '').trim()
  const actionLabel = PERMISSION_ACTIONS[action.toLowerCase()] || action || '确认操作'
  const resources = Array.isArray(data?.resources)
    ? data.resources.filter((r) => typeof r === 'string' && r.trim()).slice(0, 2).map((r) => shortText(r, 32))
    : []
  const detail = [actionLabel, ...resources, data?.message ? shortText(data.message, 40) : ''].filter(Boolean).join(' · ')
  return { kind: 'permission', label: `等你确认：${actionLabel}`, detail }
}
function formWaitInfo(form) {
  const rawTitle = String(form?.title || '').trim()
  const title = shortText(rawTitle || '回答提问', 12)
  const fields = Array.isArray(form?.fields) ? form.fields : []
  const fieldLabels = fields.map((f) => f && (f.title || f.label || f.key)).filter(Boolean).slice(0, 3)
  const detail = [shortText(rawTitle, 60), fieldLabels.length ? `需填写：${fieldLabels.join('、')}` : ''].filter(Boolean).join(' · ')
  return { kind: 'form', label: `等你回答：${title}`, detail }
}
function setAwaiting(sid, info, now = Date.now()) {
  if (!sid) return
  // 重新插入保证 Map 末尾是最近一条等待
  awaitingInfo.delete(sid)
  awaitingSessions.add(sid)
  awaitingInfo.set(sid, { ...info, at: now })
}
function clearAwaiting(sid) {
  if (!sid) return
  awaitingSessions.delete(sid)
  awaitingInfo.delete(sid)
}
function latestWaitInfo() {
  let best = null
  for (const sid of awaitingSessions) {
    const info = awaitingInfo.get(sid)
    if (info && (!best || (info.at || 0) >= (best.at || 0))) best = info
  }
  if (best) return best
  return awaitingSessions.size ? { label: '等你确认…', detail: '' } : null
}

function toolLine() {
  const now = Date.now()
  let bestSid = null
  let latest = -Infinity
  for (const [sid, list] of toolStats) {
    const last = list.length ? list[list.length - 1].at : -Infinity
    if (last > latest) {
      latest = last
      bestSid = sid
    }
  }
  if (!bestSid || now - latest > 90_000) return null
  const list = (toolStats.get(bestSid) || []).filter((e) => now - e.at <= 90_000)
  if (!list.length) return null
  const counts = new Map()
  for (const e of list) counts.set(e.name, (counts.get(e.name) || 0) + 1)
  return [...counts.entries()]
    .slice(0, 3)
    .map(([name, count]) => {
      const label = toolLabel(name)
      return count > 1 ? `${label}×${count}` : label
    })
    .join('、')
}

function latestToolName() {
  const now = Date.now()
  let best = null
  for (const [, list] of toolStats) {
    const last = list.length ? list[list.length - 1] : null
    if (!last || now - last.at > 90_000) continue
    if (!best || last.at > best.at) best = last
  }
  return best ? best.name : null
}

function ensureSig(sid) {
  if (!sig.has(sid)) sig.set(sid, { toolOpen: 0, lastDelta: 0, lastToolEnd: 0, openTools: [], lastToolName: null })
  return sig.get(sid)
}

function metaFor(sid) {
  const m = sessionsMeta.get(sid)
  if (m) return m
  return { title: '未命名会话', model: '', agent: '', parentID: '' }
}

function isChildSession(sid) {
  return Boolean(sessionsMeta.get(sid)?.parentID)
}

function rememberActive(sid) {
  if (!sid || isChildSession(sid) || sid === lastActiveSid) return
  lastActiveSid = sid
  const meta = metaFor(sid)
  lastActiveTitle = meta.title
  lastActiveModel = meta.model
}

function activeSessionList() {
  const all = [...running]
    .map((sid) => {
      const s = sig.get(sid)
      const m = metaFor(sid)
      return { sid, title: m.title, model: m.model, agent: m.agent, parentID: m.parentID || '', at: Math.max(s?.lastDelta || 0, s?.lastToolEnd || 0) }
    })
    .sort((a, b) => b.at - a.at)
  // 子代理会话挂在父会话下，不算作独立对话
  const top = all.filter((s) => !s.parentID)
  return top.length ? top : all
}

function skinForModel(model) {
  const m = String(model || '').toLowerCase()
  if (!m) return null
  if (/claude|anthropic|sonnet|opus|haiku/.test(m)) return 'claude'
  if (/gemini|google/.test(m)) return 'gemini'
  if (/gpt|openai|codex|chatgpt/.test(m) || /(^|[-_/])o[134]($|[-_])/.test(m)) return 'gpt'
  if (/deepseek|dsh/.test(m)) return 'deepseek'
  return null
}

function activeModelsFor(actives) {
  const out = []
  for (const s of actives) {
    const mapped = skinForModel(s.model)
    const skinId = mapped || effectiveSkinId
    let entry = out.find((x) => x.skinId === skinId)
    if (!entry) {
      const def = SKINS[skinId] || SKINS.deepseek
      entry = { skinId, label: def.label, modelLabel: def.modelLabel, model: s.model || '', count: 0 }
      out.push(entry)
    }
    entry.count += 1
    if (!entry.model && s.model) entry.model = s.model
  }
  return out
}

function updateEffectiveSkin(now) {
  let target
  if (config.skinMode === 'fixed') {
    target = SKINS[config.skinId] ? config.skinId : 'deepseek'
    if (target !== effectiveSkinId) {
      effectiveSkinId = target
      pendingSkin = null
      pendingSkinSince = 0
    }
    return
  }
  const actives = activeSessionList()
  const top = actives[0]
  target = (top && skinForModel(top.model)) || null
  if (!target) target = effectiveSkinId
  if (!SKINS[target]) target = 'deepseek'
  if (target === effectiveSkinId) {
    pendingSkin = null
    return
  }
  if (pendingSkin !== target) {
    pendingSkin = target
    pendingSkinSince = now
    return
  }
  if (now - pendingSkinSince >= SKIN_SWITCH_DEBOUNCE) {
    effectiveSkinId = target
    pendingSkin = null
    pendingSkinSince = 0
  }
}

function derivedTier(sid, now) {
  const s = sig.get(sid)
  if (!s) return null
  if (s.toolOpen > 0 || now - s.lastToolEnd < T.HOLD_WORKING) return 'working'
  if (now - s.lastDelta < T.TAIL_THINKING) return 'thinking'
  if (now - s.lastToolEnd < T.RESULT_MAX) return 'result'
  return null
}

function computeTarget(now) {
  if (awaitingSessions.size) return 'waiting'
  let best = null
  for (const sid of running) {
    const d = derivedTier(sid, now)
    if (d === 'working') return 'working'
    if (d === 'thinking') best = 'thinking'
    else if (d === 'result' && best !== 'thinking') best = 'result'
  }
  if (best) return best
  if (running.size) {
    return 'thinking'
  }
  return null
}

function onCompletion(sid, ok, now) {
  if (now - (doneDedup.get(sid) ?? -1e9) < T.DEDUP) return
  doneDedup.set(sid, now)
  const meta = metaFor(sid)
  if (!isChildSession(sid) && (sid === lastActiveSid || running.size === 0)) {
    lastActiveTitle = meta.title
    lastActiveModel = meta.model
  }
  if (running.size === 0 && !atomic) {
    atomic = { kind: ok ? 'success' : 'error', start: now, sid }
    curTier = null
    cand = null
    pending = null
    clipStart = now
  }
}

function buildState(now) {
  updateEffectiveSkin(now)
  const offline = connectErrors >= 2 && !sseConnected
  let mood = 'connecting'
  if (offline) mood = 'offline'
  else if (atomic) mood = atomic.kind
  else if (curTier) mood = curTier
  else if (syncedOnce) mood = 'idle'

  if (mood !== currentMood) {
    const busyMoods = ['working', 'thinking', 'result', 'waiting']
    const wasBusy = busyMoods.includes(currentMood)
    const isBusy = busyMoods.includes(mood)
    currentMood = mood
    // 同一次连续运行里切换阶段（干活↔思考↔整理↔等待）不重置计时，真正进入新一轮才重新开始
    if (isBusy && !wasBusy) moodSince = now
  }

  const actives = activeSessionList()
  const activeModels = activeModelsFor(actives)
  const top = actives.find((s) => s.sid === lastActiveSid) || actives[0]
  const title = top?.title || lastActiveTitle || ''
  const model = top?.model || lastActiveModel || ''
  const tool = mood === 'working' ? toolLine() : null
  const toolKey = mood === 'working' ? latestToolName() : null
  // 干活中图标区：只取当前确实在执行工具的会话；思考中的会话不出图标
  const tasks = mood === 'working' ? actives.reduce((acc, s) => {
    const sg = sig.get(s.sid)
    if (!sg) return acc
    const working = sg.toolOpen > 0 || (sg.lastToolEnd > 0 && now - sg.lastToolEnd < T.HOLD_WORKING)
    if (!working) return acc
    const open = sg.openTools && sg.openTools.length ? sg.openTools[sg.openTools.length - 1] : null
    const key = (open && open.name) || sg.lastToolName
    if (!key) return acc
    const count = open ? sg.openTools.filter((t) => t.name === key).length : 1
    acc.push({ toolKey: key, toolCount: Math.max(1, count), title: s.title || '未命名会话' })
    return acc
  }, []) : []

  const wait = mood === 'waiting' ? latestWaitInfo() : null
  return {
    mood,
    count: actives.length,
    title,
    model,
    tool,
    toolKey,
    tasks,
    waitLabel: wait?.label || '',
    waitDetail: wait?.detail || '',
    sessions: actives.slice(0, 4).map((s) => ({ title: s.title, model: s.model, agent: s.agent })),
    activeModels,
    skinId: effectiveSkinId,
    skinMode: config.skinMode,
    scale: config.scale,
    since: moodSince,
    updatedAt: now,
    error: offline ? offlineError || '连接失败' : null,
  }
}

function publishState(force = false) {
  const now = Date.now()
  const state = buildState(now)
  latestState = state
  const key = JSON.stringify({ ...state, updatedAt: 0, since: state.since, now: 0 })
  if (force || key !== lastPublishKey || now - lastPublishAt > 1000) {
    lastPublishKey = key
    lastPublishAt = now
    if (petWin && !petWin.isDestroyed()) {
      petWin.webContents.send('pet:state', { ...state, now })
    }
    refreshTray()
    notifySettingsWindow()
  }
}

function menubarPayload() {
  const s = latestState
  const skin = SKINS[effectiveSkinId] || SKINS.deepseek
  return {
    ...s,
    now: Date.now(),
    petVisible: Boolean(config.petVisible),
    alwaysOnTop: Boolean(config.alwaysOnTop),
    loginAtStartup: Boolean(app.getLoginItemSettings().openAtLogin),
    tokenHubUrl: config.tokenHubUrl || '',
    skinId: effectiveSkinId,
    skinLabel: skin.label,
    skinMode: config.skinMode,
  }
}

function sendMenubarState() {
  if (!menubarWin || menubarWin.isDestroyed()) return
  menubarWin.webContents.send('menubar:state', menubarPayload())
}

function settingsPayload() {
  const s = latestState
  const local = localServiceInfo()
  return {
    connectionMode: config.connectionMode,
    customUrl: config.opencodeUrl,
    customPassword: config.opencodePassword,
    tokenHubUrl: config.tokenHubUrl || '',
    localAvailable: Boolean(local),
    localUrl: local ? local.url : '',
    skinMode: config.skinMode,
    skinId: config.skinId,
    effectiveSkinId,
    scale: config.scale,
    skins: Object.entries(SKINS).map(([id, def]) => ({ id, ...def })),
    activeModels: s.activeModels || [],
    mood: s.mood || 'connecting',
    model: s.model || '',
    tool: s.tool || null,
  }
}

function notifySettingsWindow() {
  if (!settingsWin || settingsWin.isDestroyed()) return
  if (settingsWin.webContents.isLoading()) return
  const p = settingsPayload()
  const key = JSON.stringify(p)
  if (key === lastSettingsKey) return
  lastSettingsKey = key
  settingsWin.webContents.send('settings:state', p)
}

function refreshTray() {
  if (!tray) return
  const s = latestState
  const mood = s.mood || 'connecting'
  const label = MOOD_LABEL[mood] || mood
  tray.setTitle(` ${label}`)
  const detail = s.title ? ` · ${shortTitle(s.title, 40)}` : ''
  tray.setToolTip(`OpenMoyu · ${label}${detail}${s.tool ? ` · ${s.tool}` : ''}`)
  sendMenubarState()

  const loginAtStartup = Boolean(app.getLoginItemSettings().openAtLogin)
  const skinLabel = (SKINS[effectiveSkinId] || SKINS.deepseek).label
  const activeModels = s.activeModels || []
  const modelsLine = activeModels.map((m) => m.modelLabel || m.label).join('、')
  const menuKey = [mood, s.title, s.model, s.tool, s.count, s.error, config.petVisible, config.alwaysOnTop, loginAtStartup, effectiveSkinId, config.skinMode, modelsLine, config.tokenHubUrl].join('|')
  if (menuKey === lastMenuKey) return
  lastMenuKey = menuKey

  const header = [`OpenMoyu · ${label}`]
  if (s.title) header.push(`会话：${shortTitle(s.title, 30)}`)
  if (s.model) header.push(`模型：${s.model}`)
  if (s.tool) header.push(`在做什么：${shortTitle(s.tool, 30)}`)
  header.push(`形象：${skinLabel}（${config.skinMode === 'auto' ? '自动' : '固定'}）`)
  if (modelsLine) header.push(`活跃模型：${shortTitle(modelsLine, 30)}`)
  if (['working', 'thinking', 'result', 'waiting'].includes(mood)) {
    header.push(`已持续 ${fmtDuration(Date.now() - (s.since || Date.now()))}${s.count > 1 ? ` · 同时 ${s.count} 个会话` : ''}`)
  } else if (mood === 'offline' && s.error) {
    header.push(`原因：${shortTitle(s.error, 30)}`)
  }

  trayMenu = Menu.buildFromTemplate([
    ...header.map((labelText) => ({ label: labelText, enabled: false })),
    { type: 'separator' },
    { label: '设置…', click: () => openSettingsWindow() },
    {
      label: config.petVisible ? '隐藏桌面宠物' : '显示桌面宠物',
      click: () => setPetVisible(!config.petVisible),
    },
    {
      label: '窗口置顶',
      type: 'checkbox',
      checked: config.alwaysOnTop,
      click: (item) => setAlwaysOnTop(item.checked),
    },
    { label: '回到默认位置（右下角）', click: () => resetPetPosition() },
    { type: 'separator' },
    ...(config.tokenHubUrl ? [{ label: '打开 Token Hub 看板', click: () => shell.openExternal(config.tokenHubUrl) }] : []),
    {
      label: '开机自动启动',
      type: 'checkbox',
      checked: loginAtStartup,
      click: (item) => setLoginAtStartup(item.checked),
    },
    { label: '立即刷新状态', click: () => void syncActive(true) },
    { type: 'separator' },
    { label: '退出 OpenMoyu', role: 'quit' },
  ])
}

function setPetVisible(visible) {
  config.petVisible = visible
  saveConfig()
  if (!petWin || petWin.isDestroyed()) return
  if (visible) petWin.showInactive()
  else petWin.hide()
  lastMenuKey = ''
  refreshTray()
}

function setAlwaysOnTop(enabled) {
  config.alwaysOnTop = enabled
  saveConfig()
  if (petWin && !petWin.isDestroyed()) {
    if (enabled) petWin.setAlwaysOnTop(true, 'floating')
    else petWin.setAlwaysOnTop(false)
  }
  lastMenuKey = ''
  refreshTray()
}

function setLoginAtStartup(enabled) {
  app.setLoginItemSettings({ openAtLogin: enabled, openAsHidden: true })
  lastMenuKey = ''
  refreshTray()
}

function petDims(scale = config.scale) {
  return {
    w: Math.max(1, Math.round(BASE_W * scale)),
    h: Math.max(1, Math.round(BASE_H * scale)),
  }
}

function clampPetPos(x, y, w, h) {
  const { workArea } = screen.getPrimaryDisplay()
  return {
    x: Math.min(Math.max(Math.round(x), workArea.x), workArea.x + workArea.width - w),
    y: Math.min(Math.max(Math.round(y), workArea.y), workArea.y + workArea.height - h),
  }
}

function defaultPosition() {
  const { workArea } = screen.getPrimaryDisplay()
  const { w, h } = petDims()
  return {
    x: Math.round(workArea.x + workArea.width - w - 28),
    y: Math.round(workArea.y + workArea.height - h - 24),
  }
}

function applyPetPosition(pos) {
  if (!petWin || petWin.isDestroyed()) return
  const { w, h } = petDims()
  if (pos && Number.isFinite(pos.x) && Number.isFinite(pos.y)) {
    const p = clampPetPos(pos.x, pos.y, w, h)
    petWin.setPosition(p.x, p.y)
  } else {
    const p = defaultPosition()
    petWin.setPosition(p.x, p.y)
  }
}

function resetPetPosition() {
  config.pos = null
  saveConfig()
  applyPetPosition(null)
}

function resizePetForScale() {
  if (!petWin || petWin.isDestroyed()) return
  const old = petWin.getBounds()
  const { w, h } = petDims()
  // 以右下角为锚点缩放，避免拖动条改变大小时角色乱跳
  const x = Math.round(old.x + old.width - w)
  const y = Math.round(old.y + old.height - h)
  petWin.setResizable(true)
  petWin.setSize(w, h)
  petWin.setResizable(false)
  petWin.setPosition(x, y)
  config.pos = { x, y }
  saveConfig()
}

function openSettingsWindow() {
  if (settingsWin && !settingsWin.isDestroyed()) {
    settingsWin.show()
    settingsWin.focus()
    return
  }
  settingsWin = new BrowserWindow({
    width: 430,
    height: 760,
    resizable: false,
    maximizable: false,
    minimizable: false,
    title: 'OpenMoyu · 设置',
    backgroundColor: '#101827',
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
    },
  })
  settingsWin.setMenuBarVisibility(false)
  settingsWin.loadFile(path.join(__dirname, 'renderer', 'settings.html'))
  settingsWin.once('ready-to-show', () => {
    settingsWin.show()
    settingsWin.focus()
    if (app.focus) app.focus({ steal: true })
    lastSettingsKey = ''
    notifySettingsWindow()
    if (process.env.PET_DEBUG_CAPTURE === '1') {
      setTimeout(() => {
        if (!settingsWin || settingsWin.isDestroyed()) return
        settingsWin.webContents.capturePage().then((img) => {
          fs.writeFileSync('/tmp/settings-capture.png', img.toPNG())
        }).catch((err) => logError(`settings capturePage ${err}`))
      }, 1500)
    }
  })
  settingsWin.on('closed', () => {
    settingsWin = null
  })
}

function createPetWindow() {
  const { w: W, h: H } = petDims()
  const raw = config.pos || defaultPosition()
  const pos = clampPetPos(raw.x, raw.y, W, H)
  petWin = new BrowserWindow({
    width: W,
    height: H,
    x: pos.x,
    y: pos.y,
    transparent: true,
    frame: false,
    resizable: false,
    movable: true,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    skipTaskbar: true,
    hasShadow: false,
    backgroundColor: '#00000000',
    show: false,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
    },
  })
  petWin.setAlwaysOnTop(config.alwaysOnTop, 'floating')
  petWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true, skipTransformProcessType: true })
  petWin.setIgnoreMouseEvents(true, { forward: true })
  petWin.webContents.on('render-process-gone', (_e, details) => logError(`render-process-gone ${JSON.stringify(details)}`))
  petWin.webContents.on('console-message', (event) => {
    if (event?.level === 'error' || event?.level === 3) logError(`renderer error: ${event?.message || ''}`)
  })
  petWin.loadFile(path.join(__dirname, 'renderer', 'pet.html'))
  if (process.env.PET_DEBUG_CAPTURE === '1') {
    setTimeout(() => {
      if (!petWin || petWin.isDestroyed()) return
      petWin.webContents.capturePage().then((img) => {
        fs.writeFileSync('/tmp/pet-capture.png', img.toPNG())
      }).catch((err) => logError(`capturePage ${err}`))
    }, 5000)
  }

  petWin.once('ready-to-show', () => {
    if (config.petVisible) petWin.showInactive()
    publishState(true)
  })

  let saveTimer = null
  petWin.on('move', () => {
    if (!petWin || petWin.isDestroyed()) return
    const [x, y] = petWin.getPosition()
    config.pos = { x, y }
    clearTimeout(saveTimer)
    saveTimer = setTimeout(saveConfig, 300)
  })

  petWin.on('closed', () => {
    petWin = null
  })
}

// ---------- OpenCode 连接 ----------
function authHeader(password) {
  return `Basic ${Buffer.from(`opencode:${password || ''}`).toString('base64')}`
}

async function ocGet(path, timeoutMs = 4000) {
  const server = currentServer()
  const ac = new AbortController()
  const timer = setTimeout(() => ac.abort(), timeoutMs)
  try {
    const res = await fetch(`${server.url}${path}`, {
      signal: ac.signal,
      cache: 'no-store',
      headers: { accept: 'application/json', authorization: authHeader(server.password) },
    })
    if (!res.ok) throw new Error(`HTTP ${res.status}`)
    return await res.json()
  } finally {
    clearTimeout(timer)
  }
}

async function syncSessionsMeta() {
  try {
    const res = await ocGet('/api/session?limit=40')
    const list = Array.isArray(res?.data) ? res.data : []
    sessionsMeta.clear()
    for (const s of list) {
      if (!s?.id) continue
      sessionsMeta.set(s.id, {
        title: s.title || '未命名会话',
        model: s.model?.id || '',
        agent: s.agent || '',
        parentID: typeof s.parentID === 'string' ? s.parentID : '',
      })
    }
    markOk()
  } catch {
    /* 元数据失败不单独判定离线 */
  }
}

async function syncActive(force = false) {
  try {
    const res = await ocGet('/api/session/active', 2500)
    markOk()
    const activeIds = new Set(Object.keys(res?.data ?? {}))
    const now = Date.now()
    for (const sid of activeIds) {
      running.add(sid)
      ensureSig(sid)
    }
    for (const sid of [...running]) {
      if (!activeIds.has(sid)) {
        running.delete(sid)
        clearAwaiting(sid)
        onCompletion(sid, true, now)
      }
    }
    // 轮询兜底：权限请求 / 表单提问挂起时，说明会话在等用户确认
    const waiting = new Map()
    try {
      const p = await ocGet('/api/permission/request', 2000)
      for (const item of p?.data ?? []) {
        if (item?.sessionID) waiting.set(item.sessionID, permissionWaitInfo(item))
      }
    } catch {}
    for (const sid of activeIds) {
      try {
        const f = await ocGet(`/api/session/${encodeURIComponent(sid)}/form`, 2000)
        if (Array.isArray(f?.data)) {
          for (const form of f.data) {
            const fsid = typeof form?.sessionID === 'string' && form.sessionID ? form.sessionID : sid
            waiting.set(fsid, formWaitInfo(form))
          }
        }
      } catch {}
    }
    awaitingSessions.clear()
    awaitingInfo.clear()
    for (const [sid, info] of waiting) setAwaiting(sid, info, now)
    lastSyncOk = now
    syncedOnce = true
    if (force) publishState(true)
  } catch (err) {
    if (!sseConnected) markError(err)
  }
}

async function syncActiveLoop() {
  if (quitting) return
  await syncActive()
  syncTimer = setTimeout(() => void syncActiveLoop(), 5000)
}

async function metaLoop() {
  if (quitting) return
  await syncSessionsMeta()
  metaTimer = setTimeout(() => void metaLoop(), 20_000)
}

function markOk() {
  connectErrors = 0
  offlineError = null
}

function markError(err) {
  connectErrors += 1
  offlineError = err?.name === 'AbortError' ? '请求超时' : err?.message || '连接失败'
  if (connectErrors >= 2 && !sseConnected) {
    running.clear()
    awaitingSessions.clear()
    awaitingInfo.clear()
    sig.clear()
    toolStats.clear()
    curTier = null
    cand = null
    pending = null
    atomic = null
    syncedOnce = false
    publishState(true)
  }
}

const WORK_TYPES = new Set([
  'session.reasoning.delta',
  'session.text.delta',
  'session.reasoning.started',
  'session.step.started',
  'session.tool.input.started',
  'session.tool.called',
  'session.tool.success',
  'session.tool.failed',
  'session.execution.started',
  'session.execution.succeeded',
  'session.execution.failed',
  'session.execution.interrupted',
])

function handleEvent(event) {
  if (!event || !event.type) return
  if (event.type === 'server.connected') {
    sseConnected = true
    markOk()
    void syncActive(true)
    return
  }
  const data = event.data || {}
  const now = Date.now()
  if (event.type === 'permission.asked') {
    const sid = data.sessionID
    if (sid) {
      setAwaiting(sid, permissionWaitInfo(data), now)
      running.add(sid)
      ensureSig(sid)
      lastAnyActivity = now
      rememberActive(sid)
      publishState(true)
    }
    return
  }
  if (event.type === 'form.created') {
    const form = data.form && typeof data.form === 'object' ? data.form : {}
    const sid = form.sessionID || data.sessionID
    if (sid) {
      setAwaiting(sid, formWaitInfo(form), now)
      running.add(sid)
      ensureSig(sid)
      lastAnyActivity = now
      rememberActive(sid)
      publishState(true)
    }
    return
  }
  if (event.type === 'permission.replied' || event.type === 'form.replied' || event.type === 'form.cancelled') {
    if (data.sessionID) {
      clearAwaiting(data.sessionID)
      publishState(true)
    }
    return
  }
  if (!WORK_TYPES.has(event.type)) return
  const sid = data.sessionID
  if (!sid) return
  if (event.type === 'session.execution.started') {
    running.add(sid)
    ensureSig(sid)
    lastAnyActivity = now
    rememberActive(sid)
    return
  }
  if (event.type === 'session.execution.succeeded' || event.type === 'session.execution.failed') {
    const ok = event.type === 'session.execution.succeeded'
    const wasActive = running.has(sid) || sig.has(sid)
    running.delete(sid)
    clearAwaiting(sid)
    if (wasActive) {
      if (!isChildSession(sid)) {
        lastActiveSid = sid
        const meta = metaFor(sid)
        lastActiveTitle = meta.title
        lastActiveModel = meta.model
      }
      onCompletion(sid, ok, now)
    }
    return
  }
  if (event.type === 'session.execution.interrupted') {
    running.delete(sid)
    clearAwaiting(sid)
    sig.delete(sid)
    toolStats.delete(sid)
    return
  }

  running.add(sid)
  const s = ensureSig(sid)
  lastAnyActivity = now
  rememberActive(sid)
  switch (event.type) {
    case 'session.reasoning.started':
    case 'session.step.started':
    case 'session.reasoning.delta':
    case 'session.text.delta':
      s.lastDelta = now
      break
    case 'session.tool.input.started': {
      const name = typeof data.name === 'string' && data.name ? data.name : 'tool'
      const id = typeof data.id === 'string' && data.id ? data.id : `anon-${now}-${s.openTools.length}`
      s.openTools.push({ id, name })
      s.toolOpen = s.openTools.length
      s.lastToolName = name
      const list = toolStats.get(sid) || []
      list.push({ id, name, at: now })
      toolStats.set(sid, list.slice(-30))
      break
    }
    case 'session.tool.called': {
      const id = typeof data.id === 'string' ? data.id : ''
      const idx = id ? s.openTools.findIndex((t) => t.id === id) : -1
      if (idx >= 0) {
        const tool = s.openTools[idx]
        const target = effectiveToolName(tool.name, data.input)
        if (target !== tool.name) {
          tool.name = target
          if (idx === s.openTools.length - 1) s.lastToolName = target
          const list = toolStats.get(sid)
          if (list) {
            const entry = [...list].reverse().find((e) => e.id === id)
            if (entry) entry.name = target
          }
        }
      }
      break
    }
    case 'session.tool.success':
    case 'session.tool.failed': {
      const id = typeof data.id === 'string' ? data.id : ''
      let removed = null
      let idx = id ? s.openTools.findIndex((t) => t.id === id) : -1
      if (idx >= 0) removed = s.openTools.splice(idx, 1)[0]
      else if (s.openTools.length) removed = s.openTools.pop()
      if (removed) s.lastToolName = removed.name
      s.toolOpen = s.openTools.length
      s.lastToolEnd = now
      break
    }
  }
  publishState()
}

async function startEventStream() {
  let backoff = 800
  while (!quitting) {
    const ac = new AbortController()
    sseAbortController = ac
    let intentionalAbort = false
    try {
      const server = currentServer()
      const res = await fetch(`${server.url}/api/event`, {
        headers: { accept: 'text/event-stream', authorization: authHeader(server.password) },
        signal: ac.signal,
      })
      if (!res.ok || !res.body) throw new Error(`HTTP ${res.status}`)
      sseConnected = true
      backoff = 800
      markOk()
      void syncActive(true)
      const reader = res.body.getReader()
      const decoder = new TextDecoder()
      let buffer = ''
      while (!quitting) {
        const { value, done } = await reader.read()
        if (done) break
        buffer += decoder.decode(value, { stream: true }).replace(/\r\n/g, '\n')
        let idx
        while ((idx = buffer.indexOf('\n\n')) >= 0) {
          const block = buffer.slice(0, idx)
          buffer = buffer.slice(idx + 2)
          const payload = block
            .split('\n')
            .filter((line) => line.startsWith('data:'))
            .map((line) => line.slice(5).trim())
            .join('\n')
          if (!payload) continue
          try {
            handleEvent(JSON.parse(payload))
          } catch {
            /* ignore malformed frames / heartbeats */
          }
        }
      }
    } catch (err) {
      if (quitting) return
      if (ac.signal.aborted) {
        intentionalAbort = true
      } else if (!sseConnected) {
        markError(err)
      }
    } finally {
      if (sseAbortController === ac) sseAbortController = null
      sseConnected = false
    }
    if (quitting) return
    if (intentionalAbort) {
      backoff = 100
      continue
    }
    await new Promise((r) => setTimeout(r, backoff))
    backoff = Math.min(5000, Math.round(backoff * 1.5))
  }
}

function tick() {
  if (quitting) return
  const now = Date.now()
  for (const sid of [...sig.keys()]) if (!running.has(sid)) sig.delete(sid)
  for (const [sid, list] of toolStats) {
    const kept = list.filter((e) => now - e.at <= 90_000)
    if (kept.length) toolStats.set(sid, kept)
    else toolStats.delete(sid)
  }
  for (const [sid, at] of doneDedup) if (now - at > 60_000) doneDedup.delete(sid)

  if (atomic) {
    if (now - atomic.start < T.ATOMIC) {
      publishState()
      return
    }
    atomic = null
    curTier = null
    cand = null
    candSince = 0
    pending = null
    clipStart = now
    publishState(true)
    return
  }

  const target = computeTarget(now)
  if (target !== cand) {
    cand = target
    candSince = now
    pending = null
  }
  if (cand === null) {
    if (curTier !== null) {
      curTier = null
      publishState(true)
    } else {
      publishState()
    }
    return
  }
  if (now - candSince >= T.STABLE) pending = cand
  if (!pending || pending === curTier) {
    publishState()
    return
  }
  if (curTier === null) {
    curTier = pending
    pending = null
    clipStart = now
    publishState(true)
    return
  }
  // 开始跑工具时优先立刻切到“干活中”，不用等满 DWELL
  if (pending === 'working' || pending === 'waiting') {
    curTier = pending
    pending = null
    clipStart = now
    publishState(true)
    return
  }
  if (now - clipStart < T.DWELL) return
  if (now - candSince - T.STABLE >= T.FORCE_AFTER) {
    curTier = pending
    pending = null
    clipStart = now
    publishState(true)
  }
}

function positionMenubarPanel() {
  if (!tray || !menubarWin || menubarWin.isDestroyed()) return
  const b = tray.getBounds()
  const [winW, winH] = menubarWin.getSize()
  const display = screen.getDisplayNearestPoint({ x: b.x, y: b.y })
  const wa = display.workArea
  let x = Math.round(b.x + b.width / 2 - winW / 2)
  let y = Math.round(b.y + b.height - 6)
  x = Math.max(wa.x + 6, Math.min(x, wa.x + wa.width - winW - 6))
  y = Math.max(wa.y + 4, Math.min(y, wa.y + wa.height - winH - 6))
  menubarWin.setPosition(x, y, false)
}

function showMenubarPanel() {
  if (!menubarWin || menubarWin.isDestroyed()) return
  if (menubarHideTimer) {
    clearTimeout(menubarHideTimer)
    menubarHideTimer = null
  }
  positionMenubarPanel()
  sendMenubarState()
  menubarWin.show()
  menubarWin.focus()
}

function hideMenubarPanel() {
  if (menubarHideTimer) {
    clearTimeout(menubarHideTimer)
    menubarHideTimer = null
  }
  if (menubarWin && !menubarWin.isDestroyed() && menubarWin.isVisible()) menubarWin.hide()
}

function toggleMenubarPanel() {
  if (!menubarWin || menubarWin.isDestroyed()) return
  if (menubarWin.isVisible()) hideMenubarPanel()
  else showMenubarPanel()
}

function createMenubarWindow() {
  menubarWin = new BrowserWindow({
    width: 392,
    height: 580,
    frame: false,
    transparent: true,
    resizable: false,
    movable: false,
    minimizable: false,
    maximizable: false,
    fullscreenable: false,
    skipTaskbar: true,
    show: false,
    hasShadow: false,
    alwaysOnTop: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
    },
  })
  menubarWin.setAlwaysOnTop(true, 'pop-up-menu')
  menubarWin.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true })
  menubarWin.loadFile(path.join(__dirname, 'renderer', 'menubar.html'))
  menubarWin.on('blur', () => {
    if (!menubarWin || menubarWin.isDestroyed() || !menubarWin.isVisible()) return
    if (menubarHideTimer) clearTimeout(menubarHideTimer)
    menubarHideTimer = setTimeout(() => {
      menubarHideTimer = null
      if (menubarWin && !menubarWin.isDestroyed() && menubarWin.isVisible() && !menubarWin.isFocused()) menubarWin.hide()
    }, 140)
  })
  menubarWin.on('closed', () => { menubarWin = null })
}

function createTray() {
  const iconPath = path.join(__dirname, 'assets', 'trayTemplate.png')
  const icon = nativeImage.createFromPath(iconPath)
  if (!icon.isEmpty()) icon.setTemplateImage(true)
  tray = new Tray(icon)
  tray.on('click', () => toggleMenubarPanel())
  tray.on('right-click', () => {
    hideMenubarPanel()
    if (trayMenu) tray.popUpContextMenu(trayMenu)
  })
  refreshTray()
}

function openOpencodeApp() {
  execFile('/usr/bin/open', ['-a', '/Applications/OpenCode.app'], (err) => {
    if (err) {
      shell.openPath('/Applications/OpenCode.app').catch((e) => logError(`open OpenCode failed: ${e}`))
    }
  })
}

ipcMain.handle('menubar:get-state', () => menubarPayload())

ipcMain.on('menubar:action', (_event, action) => {
  if (action === 'open-opencode') {
    openOpencodeApp()
    hideMenubarPanel()
  } else if (action === 'settings') {
    hideMenubarPanel()
    openSettingsWindow()
  } else if (action === 'toggle-pet') {
    setPetVisible(!config.petVisible)
  } else if (action === 'toggle-top') {
    setAlwaysOnTop(!config.alwaysOnTop)
  } else if (action === 'toggle-login') {
    setLoginAtStartup(!app.getLoginItemSettings().openAtLogin)
  } else if (action === 'reset-position') {
    resetPetPosition()
  } else if (action === 'refresh') {
    void syncActive(true)
    void syncSessionsMeta()
  } else if (action === 'token-hub') {
    if (config.tokenHubUrl) shell.openExternal(config.tokenHubUrl)
    hideMenubarPanel()
  } else if (action === 'quit') {
    app.quit()
  } else if (action === 'close') {
    hideMenubarPanel()
  }
})

ipcMain.handle('pet:get-state', () => ({ ...latestState, now: Date.now() }))

ipcMain.handle('settings:get', () => settingsPayload())

ipcMain.handle('settings:update', (_event, patch) => {
  let scaleChanged = false
  let skinConfigChanged = false
  let connectionChanged = false
  if (patch && typeof patch === 'object') {
    if (patch.connectionMode === 'local' || patch.connectionMode === 'custom') {
      if (config.connectionMode !== patch.connectionMode) {
        config.connectionMode = patch.connectionMode
        connectionChanged = true
      }
    }
    if (typeof patch.opencodeUrl === 'string') {
      const next = patch.opencodeUrl.trim()
      if (config.opencodeUrl !== next) {
        config.opencodeUrl = next
        connectionChanged = true
      }
    }
    if (typeof patch.opencodePassword === 'string') {
      if (config.opencodePassword !== patch.opencodePassword) {
        config.opencodePassword = patch.opencodePassword
        connectionChanged = true
      }
    }
    if (typeof patch.tokenHubUrl === 'string') {
      const next = patch.tokenHubUrl.trim()
      if (config.tokenHubUrl !== next) config.tokenHubUrl = next
    }
    if (patch.skinMode === 'auto' || patch.skinMode === 'fixed') {
      if (config.skinMode !== patch.skinMode) {
        config.skinMode = patch.skinMode
        skinConfigChanged = true
      }
    }
    if (typeof patch.skinId === 'string' && SKINS[patch.skinId] && config.skinId !== patch.skinId) {
      config.skinId = patch.skinId
      skinConfigChanged = true
    }
    if (typeof patch.scale === 'number' && Number.isFinite(patch.scale)) {
      const next = Math.min(SCALE_MAX, Math.max(SCALE_MIN, patch.scale))
      if (Math.abs(next - config.scale) > 1e-4) {
        config.scale = next
        scaleChanged = true
      }
    }
  }
  saveConfig()
  if (skinConfigChanged) {
    pendingSkin = null
    pendingSkinSince = 0
    updateEffectiveSkin(Date.now())
  }
  if (scaleChanged) resizePetForScale()
  if (connectionChanged) restartConnection()
  publishState(true)
  return settingsPayload()
})

ipcMain.handle('settings:test-connection', async (_event, patch) => {
  let mode = config.connectionMode
  let url = config.opencodeUrl
  let password = config.opencodePassword
  if (patch && typeof patch === 'object') {
    if (patch.connectionMode === 'local' || patch.connectionMode === 'custom') mode = patch.connectionMode
    if (typeof patch.opencodeUrl === 'string') url = patch.opencodeUrl.trim()
    if (typeof patch.opencodePassword === 'string') password = patch.opencodePassword
  }
  try {
    let server
    if (mode === 'local') {
      const local = localServiceInfo()
      if (!local) return { ok: false, message: '未检测到本地 OpenCode 服务' }
      server = local
    } else {
      if (!url) return { ok: false, message: '请先填写服务地址' }
      if (!/^https?:\/\//i.test(url)) return { ok: false, message: '地址需要以 http:// 或 https:// 开头' }
      server = { url: url.replace(/\/+$/, ''), password }
    }
    const ac = new AbortController()
    const timer = setTimeout(() => ac.abort(), 4000)
    try {
      const res = await fetch(`${server.url}/api/info`, {
        signal: ac.signal,
        cache: 'no-store',
        headers: { accept: 'application/json', authorization: authHeader(server.password) },
      })
      if (!res.ok) return { ok: false, message: `连接失败：HTTP ${res.status}` }
      const info = await res.json().catch(() => ({}))
      const version = info?.version ? ` v${info.version}` : ''
      return { ok: true, message: `连接成功${version} · ${server.url}` }
    } catch (err) {
      const why = err?.name === 'AbortError' ? '请求超时' : err?.message || '连接失败'
      return { ok: false, message: `连接失败：${why}` }
    } finally {
      clearTimeout(timer)
    }
  } catch (err) {
    return { ok: false, message: err?.message || '连接失败' }
  }
})

ipcMain.on('settings:close', () => {
  if (settingsWin && !settingsWin.isDestroyed()) settingsWin.close()
})

ipcMain.on('pet:set-ignore-mouse', (_event, ignore) => {
  if (petWin && !petWin.isDestroyed()) {
    petWin.setIgnoreMouseEvents(Boolean(ignore), { forward: true })
  }
})

ipcMain.on('pet:open-opencode', () => {
  openOpencodeApp()
})

ipcMain.on('pet:drag-start', () => {
  if (!petWin || petWin.isDestroyed()) return
  dragStartCursor = screen.getCursorScreenPoint()
  const [x, y] = petWin.getPosition()
  dragStartWin = { x, y }
  if (dragTimer) clearInterval(dragTimer)
  dragTimer = setInterval(() => {
    if (!petWin || petWin.isDestroyed() || !dragStartCursor || !dragStartWin) return
    const cur = screen.getCursorScreenPoint()
    petWin.setPosition(
      Math.round(dragStartWin.x + (cur.x - dragStartCursor.x)),
      Math.round(dragStartWin.y + (cur.y - dragStartCursor.y)),
    )
  }, 16)
})

ipcMain.on('pet:drag-end', () => {
  if (dragTimer) clearInterval(dragTimer)
  dragTimer = null
  dragStartCursor = null
  dragStartWin = null
  if (petWin && !petWin.isDestroyed()) {
    const [x, y] = petWin.getPosition()
    config.pos = { x, y }
    saveConfig()
  }
})

process.on('uncaughtException', (err) => logError(`uncaughtException ${err?.stack || err}`))
process.on('unhandledRejection', (err) => logError(`unhandledRejection ${err?.stack || err}`))

app.whenReady().then(() => {
  if (app.dock) app.dock.hide()
  loadConfig()
  createTray()
  createMenubarWindow()
  createPetWindow()
  if (process.env.PET_DEBUG_SETTINGS === '1') setTimeout(() => openSettingsWindow(), 800)
  void syncSessionsMeta()
  void syncActive(true)
  void startEventStream()
  syncTimer = setTimeout(() => void syncActiveLoop(), 5000)
  metaTimer = setTimeout(() => void metaLoop(), 20_000)
  tickTimer = setInterval(tick, T.TICK)
})

app.on('window-all-closed', (event) => {
  event?.preventDefault?.()
})

app.on('before-quit', () => {
  quitting = true
  if (tickTimer) clearInterval(tickTimer)
  if (syncTimer) clearTimeout(syncTimer)
  if (metaTimer) clearTimeout(metaTimer)
  if (dragTimer) clearInterval(dragTimer)
})
