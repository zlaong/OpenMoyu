#!/usr/bin/env python3
"""生成 assets/dsh/browse.html：本地浏览所有高清动作素材（缩略图 + 弹窗播放）。

用法： python3 tools/build-dsh-browser.py [--no-thumbs] [--jobs 6]
输出： assets/dsh/browse.html 与 assets/dsh/_thumbs/<folder>/<name>.png
"""
import html
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DSH = os.path.join(ROOT, 'assets', 'dsh')
THUMBS = os.path.join(DSH, '_thumbs')

FOLDERS = [
    ('claude', 'Claude'),
    ('deepseek', 'DeepSeek'),
    ('gemini', 'Gemini'),
    ('glm', 'GLM'),
    ('gpt', 'GPT'),
    ('grok', 'Grok'),
    ('kimi', 'Kimi'),
    ('qwen', 'Qwen'),
    ('claude_clean', 'Claude 清洗版'),
    ('deepseek_core_clean', 'DeepSeek 核心清洗版'),
]


def make_thumb(folder, name):
    src = os.path.join(DSH, folder, name + '.webm')
    out_dir = os.path.join(THUMBS, folder)
    out = os.path.join(out_dir, name + '.png')
    if os.path.exists(out) and os.path.getsize(out) > 500:
        return True
    os.makedirs(out_dir, exist_ok=True)
    for t in ('1.0', '0.0'):
        r = subprocess.run(
            ['ffmpeg', '-y', '-v', 'error', '-ss', t, '-c:v', 'libvpx-vp9', '-i', src,
             '-vframes', '1', '-vf', 'scale=260:-1:flags=lanczos', '-pix_fmt', 'rgba', out],
            capture_output=True)
        if r.returncode == 0 and os.path.exists(out) and os.path.getsize(out) > 500:
            return True
    if os.path.exists(out):
        try:
            os.remove(out)
        except OSError:
            pass
    return False


def build_html(data):
    template = r'''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>DSH 动作素材浏览器</title>
<style>
  :root { --bg:#12141c; --panel:#1a1e2b; --line:#2a3044; --ink:#eef2ff; --muted:#98a3c4; --accent:#7ee8ff; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: ui-sans-serif, -apple-system, "PingFang SC", sans-serif; background:var(--bg); color:var(--ink); }
  header { position: sticky; top:0; z-index:20; background:rgba(18,20,28,.94); backdrop-filter: blur(12px); border-bottom:1px solid var(--line); padding:14px 20px 10px; }
  .top { display:flex; align-items:center; gap:14px; flex-wrap:wrap; }
  h1 { margin:0; font-size:18px; letter-spacing:.5px; }
  .count { color:var(--muted); font-size:12px; }
  .search { margin-left:auto; display:flex; align-items:center; gap:8px; background:var(--panel); border:1px solid var(--line); border-radius:10px; padding:7px 11px; min-width:240px; }
  .search input { background:transparent; border:0; outline:0; color:var(--ink); font-size:13px; width:100%; }
  .search input::placeholder { color:#667094; }
  .search svg { width:14px; height:14px; color:var(--muted); flex:none; }
  .tabs { display:flex; gap:7px; overflow-x:auto; padding-top:10px; scrollbar-width:thin; }
  .tab { flex:none; border:1px solid var(--line); background:var(--panel); color:var(--muted); border-radius:999px; padding:5px 11px; font-size:12px; cursor:pointer; white-space:nowrap; }
  .tab b { font-weight:600; opacity:.75; margin-left:4px; }
  .tab.active { border-color:var(--accent); color:#0e1a22; background:var(--accent); font-weight:700; }
  .tab.active b { opacity:.65; }
  main { padding:16px 20px 60px; }
  .grid { display:grid; grid-template-columns:repeat(auto-fill, minmax(168px, 1fr)); gap:14px; }
  .card { background:var(--panel); border:1px solid var(--line); border-radius:12px; overflow:hidden; cursor:pointer; transition:transform .15s ease, border-color .15s ease; }
  .card:hover { transform:translateY(-2px); border-color:#4a597e; }
  .thumb { aspect-ratio:16/10; display:flex; align-items:center; justify-content:center; overflow:hidden;
    background-color:#171b26;
    background-image: linear-gradient(45deg,#202638 25%,transparent 25%), linear-gradient(-45deg,#202638 25%,transparent 25%), linear-gradient(45deg,transparent 75%,#202638 75%), linear-gradient(-45deg,transparent 75%,#202638 75%);
    background-size:16px 16px; background-position:0 0,0 8px,8px -8px,-8px 0; }
  .thumb img { max-width:92%; max-height:92%; object-fit:contain; filter:drop-shadow(0 2px 6px rgba(0,0,0,.5)); }
  .meta { padding:8px 10px 9px; }
  .name { font-size:12.5px; font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .badge { display:inline-block; margin-top:4px; font-size:10px; color:var(--muted); background:#23293b; border-radius:5px; padding:1px 6px; }
  .empty { color:var(--muted); text-align:center; padding:70px 0; font-size:14px; }
  .overlay { position:fixed; inset:0; z-index:50; display:none; flex-direction:column; background:rgba(5,7,12,.92); }
  .overlay.open { display:flex; }
  .modal-top { display:flex; align-items:center; gap:12px; padding:12px 20px; border-bottom:1px solid rgba(255,255,255,.1); }
  .modal-title { font-size:15px; font-weight:700; }
  .modal-sub { color:var(--muted); font-size:12px; }
  .modal-actions { margin-left:auto; display:flex; gap:8px; align-items:center; }
  .btn { border:1px solid #39435e; background:#1b2131; color:#dfe7ff; border-radius:8px; padding:6px 11px; font-size:12px; cursor:pointer; }
  .btn:hover { border-color:var(--accent); color:#fff; }
  .btn.active { background:var(--accent); color:#0d1820; border-color:var(--accent); font-weight:700; }
  .stage { flex:1; display:flex; align-items:center; justify-content:center; overflow:hidden; position:relative; }
  .stage.dark { background:#12141c; }
  .stage.light { background:#f2f4fa; }
  .stage.checker { background-color:#1a1f2c;
    background-image:linear-gradient(45deg,#252c40 25%,transparent 25%),linear-gradient(-45deg,#252c40 25%,transparent 25%),linear-gradient(45deg,transparent 75%,#252c40 75%),linear-gradient(-45deg,transparent 75%,#252c40 75%);
    background-size:24px 24px; background-position:0 0,0 12px,12px -12px,-12px 0; }
  .stage video { max-width:92vw; max-height:calc(100vh - 120px); width:auto; height:auto; }
  .nav { position:absolute; top:50%; transform:translateY(-50%); width:40px; height:60px; border-radius:10px; border:1px solid rgba(255,255,255,.18); background:rgba(15,18,28,.68); color:#fff; font-size:22px; cursor:pointer; display:flex; align-items:center; justify-content:center; user-select:none; }
  .nav:hover { background:rgba(35,42,60,.9); }
  .nav.prev { left:16px; } .nav.next { right:16px; }
</style>
</head>
<body>
<header>
  <div class="top">
    <h1>DSH 动作素材浏览器</h1>
    <span class="count" id="count"></span>
    <label class="search">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>
      <input id="q" placeholder="搜索动作名 / 文件夹，如：思考、睡觉、打太极…" autocomplete="off" />
    </label>
  </div>
  <div class="tabs" id="tabs"></div>
</header>
<main>
  <div class="grid" id="grid"></div>
  <div class="empty" id="empty" style="display:none">没有匹配的动作</div>
</main>
<div class="overlay" id="overlay">
  <div class="modal-top">
    <div>
      <div class="modal-title" id="mTitle"></div>
      <div class="modal-sub" id="mSub"></div>
    </div>
    <div class="modal-actions">
      <button class="btn" data-bg="dark">深色底</button>
      <button class="btn" data-bg="light">浅色底</button>
      <button class="btn active" data-bg="checker">棋盘格</button>
      <button class="btn" id="mClose">关闭 (Esc)</button>
    </div>
  </div>
  <div class="stage checker" id="stage">
    <button class="nav prev" id="mPrev">‹</button>
    <video id="video" controls autoplay loop playsinline></video>
    <button class="nav next" id="mNext">›</button>
  </div>
</div>
<script>
const DATA = __DATA__;
const FOLDERS = __FOLDERS__;
const grid = document.getElementById('grid');
const tabsEl = document.getElementById('tabs');
const countEl = document.getElementById('count');
const qEl = document.getElementById('q');
const emptyEl = document.getElementById('empty');
const overlay = document.getElementById('overlay');
const video = document.getElementById('video');
const stage = document.getElementById('stage');
const mTitle = document.getElementById('mTitle');
const mSub = document.getElementById('mSub');
let activeFolder = '__all__';
let filtered = DATA;
let currentIndex = -1;

const folderCounts = {};
for (const it of DATA) folderCounts[it.folder] = (folderCounts[it.folder] || 0) + 1;

function renderTabs() {
  const tabs = [{ id:'__all__', label:'全部', count: DATA.length }, ...FOLDERS.map(f => ({ id:f.id, label:f.label, count: folderCounts[f.id] || 0 }))];
  tabsEl.innerHTML = tabs.map(t => `<button class="tab ${t.id===activeFolder?'active':''}" data-folder="${t.id}">${esc(t.label)}<b>${t.count}</b></button>`).join('');
  tabsEl.querySelectorAll('.tab').forEach(el => el.addEventListener('click', () => {
    activeFolder = el.dataset.folder;
    renderTabs();
    applyFilter();
  }));
}

function esc(s) { return String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }

function applyFilter() {
  const q = qEl.value.trim().toLowerCase();
  filtered = DATA.filter(it => {
    if (activeFolder !== '__all__' && it.folder !== activeFolder) return false;
    if (!q) return true;
    return (it.name + ' ' + it.folder + ' ' + it.label).toLowerCase().includes(q);
  });
  countEl.textContent = `共 ${filtered.length} / ${DATA.length} 个动作`;
  grid.innerHTML = filtered.map((it, i) => `
    <div class="card" data-idx="${i}">
      <div class="thumb"><img loading="lazy" src="${esc(it.thumb)}" alt="${esc(it.name)}" onerror="this.style.display='none'"></div>
      <div class="meta">
        <div class="name" title="${esc(it.name)}">${esc(it.name)}</div>
        <span class="badge">${esc(it.label)}</span>
      </div>
    </div>`).join('');
  emptyEl.style.display = filtered.length ? 'none' : 'block';
  grid.querySelectorAll('.card').forEach(card => card.addEventListener('click', () => openModal(Number(card.dataset.idx))));
}

function openModal(idx) {
  if (idx < 0 || idx >= filtered.length) return;
  currentIndex = idx;
  const it = filtered[idx];
  mTitle.textContent = it.name;
  mSub.textContent = `${it.label} · ${it.path}`;
  video.src = it.path;
  video.play().catch(()=>{});
  overlay.classList.add('open');
  document.body.style.overflow = 'hidden';
}
function closeModal() {
  overlay.classList.remove('open');
  video.pause();
  video.removeAttribute('src');
  video.load();
  document.body.style.overflow = '';
  currentIndex = -1;
}
document.getElementById('mClose').addEventListener('click', closeModal);
document.getElementById('mPrev').addEventListener('click', e => { e.stopPropagation(); openModal((currentIndex - 1 + filtered.length) % filtered.length); });
document.getElementById('mNext').addEventListener('click', e => { e.stopPropagation(); openModal((currentIndex + 1) % filtered.length); });
overlay.addEventListener('click', e => { if (e.target === overlay) closeModal(); });
document.querySelectorAll('[data-bg]').forEach(btn => btn.addEventListener('click', () => {
  document.querySelectorAll('[data-bg]').forEach(b => b.classList.remove('active'));
  btn.classList.add('active');
  stage.className = 'stage ' + btn.dataset.bg;
}));
document.addEventListener('keydown', e => {
  if (!overlay.classList.contains('open')) return;
  if (e.key === 'Escape') closeModal();
  else if (e.key === 'ArrowLeft') openModal((currentIndex - 1 + filtered.length) % filtered.length);
  else if (e.key === 'ArrowRight') openModal((currentIndex + 1) % filtered.length);
});
qEl.addEventListener('input', applyFilter);
renderTabs();
applyFilter();
</script>
</body>
</html>'''
    data_json = json.dumps(data, ensure_ascii=False)
    folders_json = json.dumps([{'id': f, 'label': l} for f, l in FOLDERS], ensure_ascii=False)
    return template.replace('__DATA__', data_json).replace('__FOLDERS__', folders_json)


def main():
    args = sys.argv[1:]
    no_thumbs = '--no-thumbs' in args
    jobs = 6
    if '--jobs' in args:
        jobs = max(1, int(args[args.index('--jobs') + 1]))
    items = []
    tasks = []
    labels = dict(FOLDERS)
    for folder, label in FOLDERS:
        d = os.path.join(DSH, folder)
        if not os.path.isdir(d):
            continue
        names = sorted(f[:-5] for f in os.listdir(d) if f.endswith('.webm'))
        for name in names:
            items.append({
                'folder': folder, 'label': label, 'name': name,
                'path': f'{folder}/{name}.webm',
                'thumb': f'_thumbs/{folder}/{name}.png',
            })
            tasks.append((folder, name))
    if not no_thumbs:
        done = 0
        fails = 0
        with ThreadPoolExecutor(max_workers=jobs) as ex:
            futs = {ex.submit(make_thumb, f, n): (f, n) for f, n in tasks}
            for fut in as_completed(futs):
                ok = fut.result()
                done += 1
                if not ok:
                    fails += 1
                if done % 100 == 0 or done == len(tasks):
                    print(f'thumbs {done}/{len(tasks)} fails={fails}', flush=True)
    out_path = os.path.join(DSH, 'browse.html')
    with open(out_path, 'w', encoding='utf-8') as f:
        f.write(build_html(items))
    print(f'wrote {out_path} items={len(items)}')


if __name__ == '__main__':
    main()
