#!/usr/bin/env python3
"""生成 assets/dsh/whale_plan.html：按「状态 → 动作」分组的鲸鱼动作映射预览页。"""
import html
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DSH = os.path.join(ROOT, 'assets', 'dsh')
CLEAN_DIR = os.path.join(DSH, 'deepseek_core_clean')

STATE_ROWS = [
    ('待机', '空闲时循环；进入或每轮循环后从池中随机切换', '核心', ['站着晃神打瞌睡', '织毛衣', '梳理鲸鱼尾巴']),
    ('思考', '模型推理 / 生成中循环；每轮随机切换', '核心', ['拼拼图', '转魔方', '捏面人']),
    ('干活·默认', '跑命令 / 读文件 / 派任务等；每轮随机切换', '核心', ['工作加班', '打电话汇报', '木匠锯木头']),
    ('干活·写东西', '改文件 / 写文件 / 写文档时；每轮随机切换', '核心', ['写毛笔字', '水彩作画', '画家调色', '折纸鹤']),
    ('干活·搜资料', '搜代码 / 查资料 / 开浏览器时；每轮随机切换', '核心', ['换装侦探服思考', '侧身举相机拍别人', '保安举金属探测仪']),
    ('整理', '整理结果阶段；每轮随机切换', '核心', ['收拾书桌 v2', '整理鞋柜', '收纳行李箱', '熨衣服']),
    ('等待', '等你确认 / 回答权限时；每轮随机切换', '核心', ['图书管理员嘘', '服务生托盘', '钓鱼']),
    ('完成', '一轮任务完成庆祝；每轮随机切换', '核心', ['放礼花筒', '撒花瓣', '魔术师变出花']),
    ('出错', '任务失败 / 离线；每轮随机切换', '核心', ['无语扶额', '被雨淋', '踩到香蕉皮', '脚麻了', '打嗝不停']),
    ('睡觉循环', '空闲 90 秒后进入睡眠循环', '核心', ['沙发打瞌睡']),
    ('点击·开心跃动', '点击回应 1', '点击', ['得意炫耀转圈']),
    ('点击·元气挥手', '点击回应 2', '点击', ['摇铃铛报喜']),
    ('点击·害羞惊讶', '点击回应 3', '点击', ['害羞捂脸偷看']),
    ('点击·傲娇生气', '点击回应 4', '点击', ['生气鼓腮跺脚']),
    ('点击·挠痒咯咯笑', '点击回应 5', '点击', ['狂喜原地跳']),
    ('点击·惊讶', '点击回应 6（新增）', '点击', ['惊讶下巴掉']),
    ('点击·心疼', '点击回应 7（新增）', '点击', ['心疼捂胸口']),
    ('点击·感动', '点击回应 8（新增）', '点击', ['感动抹泪']),
    ('点击·尴尬', '点击回应 9（新增）', '点击', ['尴尬抠手指']),
    ('点击·紧张', '点击回应 10（新增）', '点击', ['紧张搓手抖']),
    ('拖拽', '暂无高清新版，继续沿用旧素材', '保留旧版', []),
]

WHALE_RANDOM_CATEGORIES = {
    '空闲彩蛋·日常小动作': [
        '刷牙', '洗脸', '敷面膜', '滴眼药水', '涂口红', '扎马尾', '剪刘海', '剪指甲',
        '系围裙', '掏耳朵', '换装浴袍', '鞋带松了', '袜子破洞', '袖口太长', '衣服标签刺痒',
        '被阳光晃眼', '被风吹跑帽子', '风扇前啊啊叫', '熬夜刷手机', '打滚-原地', '踮脚换灯泡', '观星指认',
    ],
    '空闲彩蛋·才艺运动': [
        '中国功夫', '举哑铃弯举', '交响乐指挥', '单脚闭眼平衡', '压腿拉伸', '原地划桨',
        '原地打羽毛球', '平板支撑', '开合跳', '弹尤克里里', '弹钢琴', '打乒乓球', '打太极拳',
        '打快板', '打雪仗', '抖空竹', '拉小提琴', '拍手鼓', '指挥合唱',
        '摇沙锤', '敲木琴', '敲木鱼祈福', '敲锣打鼓拜年', '深蹲举杠铃 v2', '滑雪', '潜水比手势',
        '瑜伽树式', '甩拉面', '绸带舞', '耍流星锤', '舞狮', '跳绳-减肥', '跳芭蕾', '跳街舞',
        '踢毽子', '踢踏舞', '蹦迪-戴墨镜', '转呼啦圈', '踩高跷', '举荧光棒应援',
        '变戏法撒纸钱', '厨师抛饼',
    ],
    '空闲彩蛋·吃什么': [
        '举杯敬酒', '举糖葫芦', '冰箱翻吃的', '切蛋糕', '剥橘子', '包饺子', '挤番茄酱',
        '掰巧克力', '撒盐调味', '擀饺子皮', '手冲咖啡', '手摇磨咖啡', '烤饼干', '煮泡面',
        '舔冰淇淋球', '雪克杯摇奶茶',
    ],
    '空闲彩蛋·日常家务': [
        '叠衣服 v2', '吸尘器吸地', '拧干湿抹布', '擦窗户 v2', '洗碗 v2', '缝扣子', '铺床单 v2',
    ],
    '空闲彩蛋·手工创意': [
        '搭帐篷', '搭积木', '摄影师打光', '摘花送镜头', '放飞纸飞机', '折纸飞机',
        '点许愿灯', '点许愿灯 v2', '点许愿灯 v3', '花艺师包花', '蛋糕裱花', '陶艺拉坯',
        '钉钉子挂画',
    ],
    '空闲彩蛋·节日民俗': [
        '堆雪人', '拆礼物', '放风筝', '挂彩旗', '挂灯笼', '骑木马', '贴春联',
    ],
    '空闲彩蛋·职业角色': [
        '医生听诊', '护士量血压', '量体温', '理发师剪发', '消防员持水枪', '宇航员行走',
        '警察开罚单', '检票打孔', '递包裹', '递药和水',
    ],
    '空闲彩蛋·互动整活': [
        '逗狗', '逗猫', '逗蝴蝶', '看恐怖片捂眼', '打主机游戏', '吹泡泡',
        '吹泡泡糖', '吹长笛', '唱歌-清唱',
    ],
}


def build():
    clean_names = {f[:-5] for f in os.listdir(CLEAN_DIR) if f.endswith('.webm')} if os.path.isdir(CLEAN_DIR) else set()

    def action_card(name):
        cleaned = name in clean_names
        folder = 'deepseek_core_clean' if cleaned else 'deepseek'
        path = f'{folder}/{name}.webm'
        thumb = f'_thumbs/{folder}/{name}.png'
        badge = '高清已清洗' if cleaned else '原始待清洗'
        cls = 'ok' if cleaned else 'wait'
        return (
            '<div class="action" data-name="' + html.escape(name) + '" data-src="' + html.escape(path) +
            '" data-title="' + html.escape(name) + '">'
            '<div class="media"><video muted loop playsinline preload="none" poster="' + html.escape(thumb) +
            '" data-src="' + html.escape(path) + '"></video><span class="play">▶</span></div>'
            '<div class="cap"><b>' + html.escape(name) + '</b><em class="' + cls + '">' + badge + '</em></div>'
            '</div>'
        )

    rows = []
    for state, note, kind, names in STATE_ROWS:
        kindcls = 'core' if kind == '核心' else ('click' if kind == '点击' else ('extra' if kind == '点击扩展' else 'old'))
        cards = ''.join(action_card(n) for n in names) if names else '<div class="placeholder">旧素材：被鼠标拖拽悬空反馈（不是新版高清素材，暂不替换）</div>'
        rows.append(
            '<section class="state-row"><div class="state-head"><span class="state-tag ' + kindcls + '">' +
            html.escape(kind) + '</span><h2>' + html.escape(state) + '</h2><p>' + html.escape(note) +
            '</p></div><div class="actions">' + cards + '</div></section>'
        )

    cats = []
    for cat, names in WHALE_RANDOM_CATEGORIES.items():
        cards = ''.join(action_card(n) for n in names)
        cats.append('<section class="cat-block"><h2>' + html.escape(cat) + ' <small>' + str(len(names)) +
                    ' 个</small></h2><div class="actions">' + cards + '</div></section>')

    doc = '''<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>鲸鱼动作映射方案预览</title>
<style>
  :root { --bg:#12141c; --panel:#1a1e2b; --line:#2a3044; --ink:#eef2ff; --muted:#98a3c4; --accent:#7ee8ff; }
  * { box-sizing:border-box; }
  body { margin:0; background:var(--bg); color:var(--ink); font-family:ui-sans-serif,-apple-system,"PingFang SC",sans-serif; }
  header { position:sticky; top:0; z-index:20; background:rgba(18,20,28,.94); backdrop-filter:blur(12px); border-bottom:1px solid var(--line); padding:13px 22px; display:flex; align-items:center; gap:14px; flex-wrap:wrap; }
  h1 { margin:0; font-size:18px; }
  .sub { color:var(--muted); font-size:12px; }
  .search { margin-left:auto; background:var(--panel); border:1px solid var(--line); border-radius:10px; padding:7px 11px; display:flex; }
  .search input { background:transparent; border:0; outline:0; color:var(--ink); width:230px; font-size:13px; }
  main { padding:16px 22px 70px; max-width:1400px; margin:0 auto; }
  .tip { color:var(--muted); font-size:12px; margin:0 0 14px; line-height:1.6; }
  .state-row { display:flex; gap:16px; align-items:flex-start; background:var(--panel); border:1px solid var(--line); border-radius:14px; padding:14px 16px; margin-bottom:12px; }
  .state-head { width:210px; flex:none; }
  .state-head h2 { margin:6px 0 6px; font-size:16px; color:#fff; }
  .state-head p { margin:0; font-size:11.5px; color:var(--muted); line-height:1.55; }
  .state-tag { display:inline-block; font-size:10px; border-radius:999px; padding:2px 8px; font-weight:700; }
  .state-tag.core { background:var(--accent); color:#0d1820; }
  .state-tag.click { background:#ffd76a; color:#2a1d00; }
  .state-tag.extra { background:#ffb76b; color:#2a1d00; }
  .state-tag.old { background:#3a3140; color:#d7b6e6; }
  .actions { display:flex; flex-wrap:wrap; gap:10px; flex:1; }
  .action { width:150px; background:#141824; border:1px solid #2b3247; border-radius:10px; overflow:hidden; cursor:pointer; transition:transform .15s,border-color .15s; flex:none; }
  .action:hover { transform:translateY(-2px); border-color:var(--accent); }
  .media { position:relative; aspect-ratio:16/11; display:flex; align-items:center; justify-content:center; overflow:hidden;
    background-color:#171b26;
    background-image:linear-gradient(45deg,#202638 25%,transparent 25%),linear-gradient(-45deg,#202638 25%,transparent 25%),linear-gradient(45deg,transparent 75%,#202638 75%),linear-gradient(-45deg,transparent 75%,#202638 75%);
    background-size:14px 14px; background-position:0 0,0 7px,7px -7px,-7px 0; }
  .media video { max-width:92%; max-height:92%; object-fit:contain; }
  .play { position:absolute; right:6px; bottom:6px; background:rgba(0,0,0,.55); color:#fff; font-size:10px; border-radius:999px; padding:2px 6px; }
  .cap { padding:6px 8px 7px; display:flex; flex-direction:column; gap:3px; }
  .cap b { font-size:12px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .cap em { font-style:normal; font-size:9.5px; width:max-content; border-radius:4px; padding:1px 5px; }
  .cap em.ok { background:#123b34; color:#7df5cf; }
  .cap em.wait { background:#3a3120; color:#ffd76a; }
  .placeholder { color:var(--muted); font-size:12px; padding:24px 10px; border:1px dashed #39435e; border-radius:10px; flex:1; }
  .cat-block { margin-top:22px; }
  .cat-block h2 { font-size:15px; margin:0 0 10px; color:#fff; }
  .cat-block h2 small { color:var(--muted); font-weight:500; font-size:11px; margin-left:6px; }
  .overlay { position:fixed; inset:0; z-index:50; display:none; flex-direction:column; background:rgba(5,7,12,.93); }
  .overlay.open { display:flex; }
  .modal-top { display:flex; align-items:center; gap:12px; padding:12px 20px; border-bottom:1px solid rgba(255,255,255,.1); }
  .modal-title { font-size:15px; font-weight:700; }
  .btn { border:1px solid #39435e; background:#1b2131; color:#dfe7ff; border-radius:8px; padding:6px 11px; font-size:12px; cursor:pointer; }
  .btn:hover, .btn.active { border-color:var(--accent); color:#fff; }
  .btn.active { background:var(--accent); color:#0d1820; font-weight:700; }
  .stage { flex:1; display:flex; align-items:center; justify-content:center; }
  .stage.dark { background:#12141c; } .stage.light { background:#f2f4fa; }
  .stage.checker { background-color:#1a1f2c; background-image:linear-gradient(45deg,#252c40 25%,transparent 25%),linear-gradient(-45deg,#252c40 25%,transparent 25%),linear-gradient(45deg,transparent 75%,#252c40 75%),linear-gradient(-45deg,transparent 75%,#252c40 75%); background-size:24px 24px; background-position:0 0,0 12px,12px -12px,-12px 0; }
  .stage video { max-width:92vw; max-height:calc(100vh - 120px); }
</style>
</head>
<body>
<header>
  <h1>鲸鱼（DeepSeek）动作映射方案</h1>
  <span class="sub">每行是「状态 → 多个候选动作」；悬停卡片或点击卡片即可预览</span>
  <label class="search"><input id="q" placeholder="搜索状态 / 动作名…" autocomplete="off" /></label>
</header>
<main>
  <p class="tip">绿色徽章：核心状态（每个状态 3–5 个候选，进入状态或每轮循环随机切换）；黄色：点击回应（扩到 10 个）；灰色：保留旧版；未清洗的候选卡片显示「原始待清洗」，确认方案后再统一清洗转码。</p>
  <div id="coreRows">__CORE_ROWS__</div>
  <div id="randomCats">__RANDOM_CATS__</div>
</main>
<div class="overlay" id="overlay">
  <div class="modal-top">
    <div class="modal-title" id="mTitle"></div>
    <div style="margin-left:auto;display:flex;gap:8px">
      <button class="btn" data-bg="dark">深色底</button>
      <button class="btn" data-bg="light">浅色底</button>
      <button class="btn active" data-bg="checker">棋盘格</button>
      <button class="btn" id="mClose">关闭 (Esc)</button>
    </div>
  </div>
  <div class="stage checker" id="stage"><video id="modalVideo" controls autoplay loop playsinline></video></div>
</div>
<script>
const overlay=document.getElementById('overlay'), modalVideo=document.getElementById('modalVideo'), stage=document.getElementById('stage');
function openAction(src,title){ document.getElementById('mTitle').textContent=title; modalVideo.src=src; modalVideo.play().catch(()=>{}); overlay.classList.add('open'); document.body.style.overflow='hidden'; }
function closeModal(){ overlay.classList.remove('open'); modalVideo.pause(); modalVideo.removeAttribute('src'); modalVideo.load(); document.body.style.overflow=''; }
document.getElementById('mClose').addEventListener('click',closeModal);
overlay.addEventListener('click',e=>{ if(e.target===overlay) closeModal(); });
document.addEventListener('keydown',e=>{ if(e.key==='Escape') closeModal(); });
document.querySelectorAll('[data-bg]').forEach(b=>b.addEventListener('click',()=>{document.querySelectorAll('[data-bg]').forEach(x=>x.classList.remove('active'));b.classList.add('active');stage.className='stage '+b.dataset.bg;}));
document.querySelectorAll('.action').forEach(card=>{
  const v=card.querySelector('video');
  card.addEventListener('mouseenter',()=>{ if(!v.src){ v.src=v.dataset.src; } v.play().catch(()=>{}); });
  card.addEventListener('mouseleave',()=>{ v.pause(); });
  card.addEventListener('click',()=>{ openAction(card.dataset.src, card.dataset.title); });
});
const q=document.getElementById('q');
q.addEventListener('input',()=>{
  const kw=q.value.trim().toLowerCase();
  document.querySelectorAll('.state-row').forEach(row=>{
    const cards=[...row.querySelectorAll('.action')];
    let hit=0;
    cards.forEach(c=>{ const ok=!kw || (c.dataset.name+' '+row.querySelector('h2').textContent+' '+row.querySelector('p').textContent).toLowerCase().includes(kw); c.style.display=ok?'':'none'; if(ok)hit++; });
    const headHit=!kw || (row.querySelector('.state-head').textContent).toLowerCase().includes(kw);
    row.style.display=(headHit || hit) ? '' : 'none';
    if(headHit && kw && !hit) cards.forEach(c=>c.style.display='');
  });
  document.querySelectorAll('.cat-block').forEach(block=>{
    let any=false;
    block.querySelectorAll('.action').forEach(c=>{ const ok=!kw || (c.dataset.name+' '+block.querySelector('h2').textContent).toLowerCase().includes(kw); c.style.display=ok?'':'none'; if(ok)any=true; });
    block.style.display=any?'':'none';
  });
});
</script>
</body>
</html>'''
    return doc.replace('__CORE_ROWS__', '\n'.join(rows)).replace('__RANDOM_CATS__', '\n'.join(cats))


def main():
    out = os.path.join(DSH, 'whale_plan.html')
    with open(out, 'w', encoding='utf-8') as f:
        f.write(build())
    print('wrote', out)


if __name__ == '__main__':
    main()
