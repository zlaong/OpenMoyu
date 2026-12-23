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



# 鲸鱼（DeepSeek）动作映射方案：核心状态 + 空闲彩蛋分类
WHALE_CORE_ROLES = {
    '站着晃神打瞌睡': ('待机', '核心'),
    '拼拼图': ('思考', '核心'),
    '工作加班': ('干活·默认', '核心'),
    '写毛笔字': ('干活·写东西', '核心'),
    '换装侦探服思考': ('干活·搜资料（截取 4.2–11.2 秒）', '核心'),
    '收拾书桌 v2': ('整理', '核心'),
    '图书管理员嘘': ('等待', '核心'),
    '放礼花筒': ('完成', '核心'),
    '无语扶额': ('出错', '核心'),
    '沙发打瞌睡': ('睡觉循环', '核心'),
    '得意炫耀转圈': ('点击·开心跃动', '点击'),
    '摇铃铛报喜': ('点击·元气挥手', '点击'),
    '害羞捂脸偷看': ('点击·害羞惊讶', '点击'),
    '生气鼓腮跺脚': ('点击·傲娇生气', '点击'),
    '狂喜原地跳': ('点击·挠痒咯咯笑', '点击'),
    '惊讶下巴掉': ('点击扩展·惊讶', '点击扩展'),
    '心疼捂胸口': ('点击扩展·心疼', '点击扩展'),
    '感动抹泪': ('点击扩展·感动', '点击扩展'),
    '尴尬抠手指': ('点击扩展·尴尬', '点击扩展'),
    '紧张搓手抖': ('点击扩展·紧张', '点击扩展'),
}
WHALE_RANDOM_CATEGORIES = {
    '空闲彩蛋·日常小动作': [
        '刷牙', '洗脸', '敷面膜', '滴眼药水', '涂口红', '扎马尾', '剪刘海', '剪指甲',
        '系围裙', '掏耳朵', '换装浴袍', '鞋带松了', '袜子破洞', '袖口太长', '衣服标签刺痒',
        '被阳光晃眼', '被风吹跑帽子', '被雨淋', '踩到香蕉皮', '风扇前啊啊叫', '熬夜刷手机',
        '打嗝不停', '打滚-原地', '观星指认', '脚麻了', '踮脚换灯泡',
    ],
    '空闲彩蛋·才艺运动': [
        '中国功夫', '举哑铃弯举', '交响乐指挥', '单脚闭眼平衡', '压腿拉伸', '原地划桨',
        '原地打羽毛球', '平板支撑', '开合跳', '弹尤克里里', '弹钢琴', '打乒乓球', '打太极拳',
        '打快板', '打电话汇报', '打雪仗', '抖空竹', '拉小提琴', '拍手鼓', '指挥合唱',
        '摇沙锤', '敲木琴', '敲木鱼祈福', '敲锣打鼓拜年', '深蹲举杠铃 v2', '滑雪', '潜水比手势',
        '瑜伽树式', '甩拉面', '绸带舞', '耍流星锤', '舞狮', '跳绳-减肥', '跳芭蕾', '跳街舞',
        '踢毽子', '踢踏舞', '蹦迪-戴墨镜', '转呼啦圈', '踩高跷', '钓鱼', '举荧光棒应援',
        '变戏法撒纸钱', '魔术师变出花', '厨师抛饼',
    ],
    '空闲彩蛋·吃什么': [
        '举杯敬酒', '举糖葫芦', '冰箱翻吃的', '切蛋糕', '剥橘子', '包饺子', '挤番茄酱',
        '掰巧克力', '撒盐调味', '擀饺子皮', '手冲咖啡', '手摇磨咖啡', '烤饼干', '煮泡面',
        '舔冰淇淋球', '雪克杯摇奶茶',
    ],
    '空闲彩蛋·日常家务': [
        '叠衣服 v2', '吸尘器吸地', '拧干湿抹布', '擦窗户 v2', '收纳行李箱', '整理鞋柜',
        '洗碗 v2', '熨衣服', '织毛衣', '缝扣子', '铺床单 v2', '梳理鲸鱼尾巴',
    ],
    '空闲彩蛋·手工创意': [
        '捏面人', '搭帐篷', '搭积木', '摄影师打光', '摘花送镜头', '撒花瓣', '放飞纸飞机',
        '折纸飞机', '折纸鹤', '水彩作画', '画家调色', '点许愿灯', '点许愿灯 v2', '点许愿灯 v3',
        '花艺师包花', '蛋糕裱花', '陶艺拉坯', '钉钉子挂画', '木匠锯木头', '转魔方',
    ],
    '空闲彩蛋·节日民俗': [
        '堆雪人', '拆礼物', '放风筝', '挂彩旗', '挂灯笼', '骑木马', '贴春联',
    ],
    '空闲彩蛋·职业角色': [
        '保安举金属探测仪', '侧身举相机拍别人', '医生听诊', '护士量血压', '量体温',
        '理发师剪发', '消防员持水枪', '宇航员行走', '警察开罚单', '服务生托盘', '检票打孔',
        '递包裹', '递药和水',
    ],
    '空闲彩蛋·互动整活': [
        '逗狗', '逗猫', '逗蝴蝶', '看恐怖片捂眼', '打主机游戏', '点许愿灯', '放风筝', '吹泡泡',
        '吹泡泡糖', '吹长笛', '唱歌-清唱',
    ],
}
WHALE_SKIP = {'视频', '叠衣服', '挤酱汁'}


def whale_roles_for(name):
    roles = []
    if name in WHALE_SKIP:
        return [('暂不接入（异常长片）', '跳过')]
    if name in WHALE_CORE_ROLES:
        label, kind = WHALE_CORE_ROLES[name]
        roles.append((label, kind))
    for cat, names in WHALE_RANDOM_CATEGORIES.items():
        if name in names:
            roles.append((cat, '彩蛋'))
    if not roles:
        roles.append(('空闲彩蛋·其他', '彩蛋'))
    return roles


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
  .badge { display:inline-block; margin-top:4px; margin-right:4px; font-size:10px; color:var(--muted); background:#23293b; border-radius:5px; padding:1px 6px; }
  .badge.core { color:#0e1a22; background:var(--accent); font-weight:700; }
  .badge.click { color:#1d2410; background:#ffd76a; font-weight:600; }
  .badge.click2 { color:#2a1b0a; background:#ffb76b; }
  .badge.skip { color:#ffb4c0; background:#3a2230; }
  .plan-summary { margin:0 0 14px; background:var(--panel); border:1px solid var(--line); border-radius:12px; padding:10px 14px; font-size:12px; color:var(--muted); }
  .plan-summary summary { cursor:pointer; color:var(--ink); font-weight:700; font-size:13px; }
  .plan-grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(220px,1fr)); gap:8px 16px; margin-top:10px; }
  .plan-item b { color:var(--accent); font-weight:700; }
  .plan-item span { color:#dfe7ff; }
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
  <details class="plan-summary" id="planSummary" open>
    <summary>鲸鱼（DeepSeek）状态映射方案：核心状态 + 空闲彩蛋分类（点开/收起）</summary>
    <div class="plan-grid" id="planGrid"></div>
  </details>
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
const PLAN = __PLAN__;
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
  const tabs = [{ id:'__all__', label:'全部', count: DATA.length }, { id:'__whale__', label:'鲸鱼彩蛋方案', count: (folderCounts['deepseek']||0) }, ...FOLDERS.map(f => ({ id:f.id, label:f.label, count: folderCounts[f.id] || 0 }))];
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
    if (activeFolder === '__whale__') { if (it.folder !== 'deepseek') return false; }
    else if (activeFolder !== '__all__' && it.folder !== activeFolder) return false;
    if (!q) return true;
    const roleText = (it.roles || []).map(r => r.label + ' ' + r.kind).join(' ');
    return (it.name + ' ' + it.folder + ' ' + it.label + ' ' + roleText).toLowerCase().includes(q);
  });
  countEl.textContent = `共 ${filtered.length} / ${DATA.length} 个动作`;
  grid.innerHTML = filtered.map((it, i) => `
    <div class="card" data-idx="${i}">
      <div class="thumb"><img loading="lazy" src="${esc(it.thumb)}" alt="${esc(it.name)}" onerror="this.style.display='none'"></div>
      <div class="meta">
        <div class="name" title="${esc(it.name)}">${esc(it.name)}</div>
        <span class="badge">${esc(it.label)}</span>
        ${(it.roles||[]).map(r => `<span class="badge ${r.kind==='核心'?'core':r.kind==='点击'?'click':r.kind==='点击扩展'?'click2':r.kind==='跳过'?'skip':''}">${esc(r.label)}</span>`).join('')}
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
function renderPlan() {
  const el = document.getElementById('planGrid');
  if (!el) return;
  el.innerHTML = PLAN.map(sec => `<div class="plan-item"><b>${esc(sec.title)}</b>：<span>${esc(sec.items.join('、'))}</span></div>`).join('');
}
qEl.addEventListener('input', applyFilter);
renderPlan();
renderTabs();
applyFilter();
</script>
</body>
</html>'''
    data_json = json.dumps(data, ensure_ascii=False)
    folders_json = json.dumps([{'id': f, 'label': l} for f, l in FOLDERS], ensure_ascii=False)
    plan = []
    for state, label in [
        ('待机', '站着晃神打瞌睡'),
        ('思考', '拼拼图'),
        ('干活·默认', '工作加班'),
        ('干活·写东西', '写毛笔字'),
        ('干活·搜资料', '换装侦探服思考（截 4.2–11.2s）'),
        ('整理', '收拾书桌 v2'),
        ('等待', '图书管理员嘘'),
        ('完成', '放礼花筒'),
        ('出错', '无语扶额'),
        ('睡觉循环', '沙发打瞌睡'),
        ('点击回应（5）', '得意炫耀转圈 / 摇铃铛报喜 / 害羞捂脸偷看 / 生气鼓腮跺脚 / 狂喜原地跳'),
        ('点击扩展候选', '惊讶下巴掉 / 心疼捂胸口 / 感动抹泪 / 尴尬抠手指 / 紧张搓手抖'),
        ('拖拽', '暂无高清新版，继续用旧素材「被鼠标拖拽悬空反馈」'),
    ]:
        plan.append({'title': state, 'items': [label]})
    for cat, names in WHALE_RANDOM_CATEGORIES.items():
        plan.append({'title': cat, 'items': [' / '.join(names)]})
    plan_json = json.dumps(plan, ensure_ascii=False)
    out = template.replace('__DATA__', data_json).replace('__FOLDERS__', folders_json).replace('__PLAN__', plan_json)
    return out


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
            rec = {
                'folder': folder, 'label': label, 'name': name,
                'path': f'{folder}/{name}.webm',
                'thumb': f'_thumbs/{folder}/{name}.png',
            }
            if folder == 'deepseek':
                rec['roles'] = [{'label': l, 'kind': k} for l, k in whale_roles_for(name)]
            items.append(rec)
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
