#!/usr/bin/env python3
"""
把 Electron 版用的透明 WebM 动画转换成 macOS 原生可播放的 HEVC 透明 .mov，
并生成 Swift 版使用的 assets/swift/skins.json。

用法：
  python3 tools/build-swift-assets.py
"""
import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANIMS_DIR = os.path.join(ROOT, 'assets', 'anims')
SKINS_DIR = os.path.join(ROOT, 'assets', 'skins')
OUT_DIR = os.path.join(ROOT, 'assets', 'swift')
MEDIA_DIR = os.path.join(OUT_DIR, 'media')
DSH_DIR = os.path.join(ROOT, 'assets', 'dsh')

# 先把鲸鱼娘（deepseek）的裁剪高清动作切到“单流拼帧 HEVC”（左半颜色 Y + 右半 alpha Y，色度复用左半）；
# 其他角色先保留颜色 + alpha 双流，验证无误后再逐个迁过来。
COMBINED_HD_SKINS = {'deepseek'}

# 各形象状态 → 高清清洗版动作名（1280×720，来自 assets/dsh/<clean 目录>）
SKIN_HD_DIRS = {
    'claude': ('claude_clean', {
        'idle': '待机呼吸休闲',
        'sleep': '原地小憩沉眠',
        'drag': '被鼠标拖拽悬空反馈',
        'thinking': '工作状态-思考冒泡',
        'working': '工作状态-忙碌点按',
        'result': '工作状态-清点归档',
        'waiting': '轻快记录',
        'success': '工作状态-雀跃庆祝',
        'error': '工作状态-垂头叹气冒汗',
        'click1': '点击回应-开心跃动',
        'click2': '点击回应-元气挥手',
        'click3': '点击回应-害羞惊讶',
        'click4': '点击回应-傲娇生气',
        'click5': '点击回应-挠痒咯咯笑',
    }),
    'gpt': ('gpt_clean', {
        'idle': '待机呼吸起伏',
        'sleep': '待机瞌睡点头',
        'drag': '悬浮微漂',
        'thinking': '咬手指思索',
        'working': '打字哑剧',
        'result': '翻阅书册',
        'waiting': '左右张望',
        'success': '狂喜跃起',
        'error': '沮丧垂头v2',
        'click1': '开心蹦跳',
        'click2': '挥手双手',
        'click3': '害羞捂脸',
        'click4': '生气鼓腮',
        'click5': '大笑',
    }),
    'gemini': ('gemini_clean', {
        'idle': '待机呼吸休闲',
        'sleep': '原地小憩沉眠',
        'drag': '被鼠标拖拽悬空反馈',
        'thinking': '工作状态-思考冒泡',
        'working': '工作状态-忙碌点按',
        'result': '工作状态-清点归档',
        'waiting': '工作状态-原地踱步张望',
        'success': '工作状态-雀跃庆祝',
        'error': '被吓一跳',
        'click1': '点击回应-开心跃动',
        'click2': '点击回应-元气挥手',
        'click3': '点击回应-害羞惊讶',
        'click4': '点击回应-傲娇生气',
    }),
}


def load_js_manifest(path, prefix):
    raw = open(path, encoding='utf-8').read().strip()
    if raw.startswith(prefix):
        raw = raw[len(prefix):].strip()
    if raw.endswith(';'):
        raw = raw[:-1].strip()
    return json.loads(raw)


def video_size(path):
    out = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'v:0',
         '-show_entries', 'stream=width,height', '-of', 'csv=p=0', path],
        capture_output=True, text=True)
    try:
        parts = out.stdout.strip().split(',')
        return int(parts[0]), int(parts[1])
    except Exception:
        return 0, 0


def convert(webm_path, mov_path, jobs_skip=True, q=None, alpha_quality='0.75', max_width=0, crop=None, fps=None):
    if jobs_skip and os.path.exists(mov_path) and os.path.getsize(mov_path) > 1000:
        return False
    os.makedirs(os.path.dirname(mov_path), exist_ok=True)
    tmp = mov_path + '.tmp.mov'
    enc = ['-c:v', 'hevc_videotoolbox']
    if q is not None:
        enc += ['-q:v', str(q)]
    enc += ['-alpha_quality', str(alpha_quality)]
    # WebM 是直通 alpha（straight），而 VideoToolbox 编码出的 HEVC 会标记为预乘 alpha（PremultipliedAlpha），
    # 不预乘会让播放器把半透明边缘当预乘数据合成，出现发亮的白边；同时补齐 BT.709 SDR 色彩标记，
    # 避免 HDR/EDR 显示器把无标记视频按未知传输曲线处理导致主体偏暗。
    w, h = video_size(webm_path)
    parts = ['format=gbrap:alpha_modes=straight']
    if crop and len(crop) == 4 and w > 0 and h > 0:
        cx = max(0, min(w - 2, int(round(crop[0] * w)) & ~1))
        cy = max(0, min(h - 2, int(round(crop[1] * h)) & ~1))
        cw = max(2, min(w - cx, int(round(crop[2] * w)) & ~1))
        ch = max(2, min(h - cy, int(round(crop[3] * h)) & ~1))
        parts.append(f'crop={cw}:{ch}:{cx}:{cy}')
    parts.append('premultiply_dynamic')
    parts.append('format=bgra:alpha_modes=premultiplied')
    if max_width > 0 and w > max_width:
        parts.append(f'scale={max_width}:-2:flags=lanczos')
    if fps:
        parts.append(f'fps={fps}')
    parts.append('setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709')
    vf = ','.join(parts)
    cmd = [
        'ffmpeg', '-y', '-loglevel', 'error',
        '-c:v', 'libvpx-vp9', '-i', webm_path,
        '-vf', vf,
        *enc, '-tag:v', 'hvc1', '-pix_fmt', 'bgra', '-an', tmp,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise RuntimeError(r.stderr[:400])
    os.replace(tmp, mov_path)
    return True



def crop_filter(webm_path, crop):
    w, h = video_size(webm_path)
    if not crop or len(crop) != 4 or w <= 0 or h <= 0:
        return None
    cx = max(0, min(w - 2, int(round(crop[0] * w)) & ~1))
    cy = max(0, min(h - 2, int(round(crop[1] * h)) & ~1))
    cw = max(2, min(w - cx, int(round(crop[2] * w)) & ~1))
    ch = max(2, min(h - cy, int(round(crop[3] * h)) & ~1))
    return f'crop={cw}:{ch}:{cx}:{cy}'


def convert_color(webm_path, mov_path, crop=None, fps=None, jobs_skip=True, scale_factor=1.0):
    """不透明 HEVC 颜色层（yuv420p，BT.709），配合同目录的灰度 alpha 层使用。"""
    if jobs_skip and os.path.exists(mov_path) and os.path.getsize(mov_path) > 1000:
        return False
    os.makedirs(os.path.dirname(mov_path), exist_ok=True)
    tmp = mov_path + '.tmp.mov'
    parts = ['format=gbrap:alpha_modes=straight']
    cf = crop_filter(webm_path, crop)
    if cf:
        parts.append(cf)
    if fps:
        parts.append(f'fps={fps}')
    if scale_factor and abs(scale_factor - 1.0) > 1e-6:
        parts.append(f'scale=trunc(iw*{scale_factor}/2)*2:trunc(ih*{scale_factor}/2)*2:flags=lanczos')
    parts += ['format=bgra', 'scale=out_color_matrix=bt709:out_range=tv', 'format=yuv420p',
              'setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709']
    cmd = [
        'ffmpeg', '-y', '-loglevel', 'error',
        '-c:v', 'libvpx-vp9', '-i', webm_path,
        '-vf', ','.join(parts),
        '-c:v', 'hevc_videotoolbox', '-q:v', '40', '-tag:v', 'hvc1',
        '-pix_fmt', 'yuv420p', '-an', tmp,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise RuntimeError(r.stderr[:400])
    os.replace(tmp, mov_path)
    return True


def convert_mask(webm_path, mov_path, crop=None, fps=None, jobs_skip=True, scale_factor=1.0):
    """灰度 alpha 层：把 alpha 通道作为 yuv420p 的 Y 平面（TV range）编码，硬解成本远低于 HEVC-alpha。"""
    if jobs_skip and os.path.exists(mov_path) and os.path.getsize(mov_path) > 1000:
        return False
    os.makedirs(os.path.dirname(mov_path), exist_ok=True)
    tmp = mov_path + '.tmp.mov'
    parts = ['format=gbrap:alpha_modes=straight']
    cf = crop_filter(webm_path, crop)
    if cf:
        parts.append(cf)
    if fps:
        parts.append(f'fps={fps}')
    parts += ['alphaextract', 'format=gray']
    if scale_factor and abs(scale_factor - 1.0) > 1e-6:
        parts.append(f'scale=trunc(iw*{scale_factor}/2)*2:trunc(ih*{scale_factor}/2)*2:flags=lanczos')
    parts += ['scale=in_range=full:out_range=tv', 'format=yuv420p']
    cmd = [
        'ffmpeg', '-y', '-loglevel', 'error',
        '-c:v', 'libvpx-vp9', '-i', webm_path,
        '-vf', ','.join(parts),
        '-c:v', 'hevc_videotoolbox', '-q:v', '40', '-tag:v', 'hvc1',
        '-pix_fmt', 'yuv420p', '-an', tmp,
    ]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise RuntimeError(r.stderr[:400])
    os.replace(tmp, mov_path)
    return True


def convert_combined(webm_path, mov_path, crop=None, fps=None, jobs_skip=True, q=40, scale_factor=1.0):
    """单流拼帧：颜色层和灰度 alpha 层并排拼进同一个 HEVC 帧，一个解码会话搞定。
    布局：Y 平面按行交错 [颜色行 | alpha 行]；UV 平面左半保留颜色色度、右半填中性 128。
    画面和双流逐像素等价（颜色 YUV 与 alpha Y 均来自同一份原始 WebM 的一次转码），只是省掉一套解码会话。"""
    if jobs_skip and os.path.exists(mov_path) and os.path.getsize(mov_path) > 1000:
        return False
    os.makedirs(os.path.dirname(mov_path), exist_ok=True)
    w, h = video_size(webm_path)
    if not crop or len(crop) != 4 or w <= 0 or h <= 0:
        raise RuntimeError('combined 需要 crop')
    cx = max(0, min(w - 2, int(round(crop[0] * w)) & ~1))
    cy = max(0, min(h - 2, int(round(crop[1] * h)) & ~1))
    cw = max(2, min(w - cx, int(round(crop[2] * w)) & ~1))
    ch = max(2, min(h - cy, int(round(crop[3] * h)) & ~1))
    base_parts = ['format=gbrap:alpha_modes=straight', f'crop={cw}:{ch}:{cx}:{cy}']
    if fps:
        base_parts.append(f'fps={fps}')
    color_parts = base_parts + [
        'format=bgra', 'scale=out_color_matrix=bt709:out_range=tv', 'format=yuv420p',
        'setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709',
    ]
    alpha_parts = base_parts + ['alphaextract', 'format=gray', 'scale=in_range=full:out_range=tv', 'format=yuv420p']
    raw_in = ['ffmpeg', '-v', 'error', '-c:v', 'libvpx-vp9', '-i', webm_path, '-vf']
    p_color = subprocess.Popen(raw_in + [','.join(color_parts), '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-'],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    p_alpha = subprocess.Popen(raw_in + [','.join(alpha_parts), '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-'],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    tmp = mov_path + '.tmp.mov'
    out_fps = str(fps or 24)
    p_out = subprocess.Popen([
        'ffmpeg', '-y', '-v', 'error',
        '-f', 'rawvideo', '-pixel_format', 'yuv420p', '-s', f'{2 * cw}x{ch}', '-r', out_fps, '-i', '-',
        '-vf', 'setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709',
        '-c:v', 'hevc_videotoolbox', '-q:v', str(q), '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p',
        '-color_primaries', 'bt709', '-color_trc', 'bt709', '-colorspace', 'bt709', '-color_range', 'tv',
        '-an', tmp,
    ], stdin=subprocess.PIPE, stderr=subprocess.PIPE)
    ys = cw * ch
    hw = cw // 2
    hh = ch // 2
    cs = hw * hh
    frame_in = ys + 2 * cs
    neutral = b'\x80' * hw
    frames = 0
    try:
        while True:
            fc = p_color.stdout.read(frame_in)
            if not fc:
                break
            fa = p_alpha.stdout.read(frame_in)
            if len(fa) != frame_in:
                raise RuntimeError(f'alpha 帧不足: frame {frames}')
            cy_plane = fc[:ys]
            cu = fc[ys:ys + cs]
            cv = fc[ys + cs:ys + 2 * cs]
            ay = fa[:ys]
            out_y = bytearray()
            for r in range(ch):
                out_y += cy_plane[r * cw:(r + 1) * cw]
                out_y += ay[r * cw:(r + 1) * cw]
            out_u = bytearray()
            out_v = bytearray()
            for r in range(hh):
                out_u += cu[r * hw:(r + 1) * hw]
                out_u += neutral
                out_v += cv[r * hw:(r + 1) * hw]
                out_v += neutral
            p_out.stdin.write(out_y)
            p_out.stdin.write(out_u)
            p_out.stdin.write(out_v)
            frames += 1
    finally:
        for p in (p_color, p_alpha):
            try:
                p.stdout.close()
            except Exception:
                pass
        try:
            p_out.stdin.close()
        except Exception:
            pass
    rc_out = p_out.wait()
    rc_color = p_color.wait()
    rc_alpha = p_alpha.wait()
    if rc_out != 0 or rc_color != 0 or rc_alpha != 0 or frames == 0:
        err = p_out.stderr.read().decode(errors='ignore')[:400] if p_out.stderr else ''
        if os.path.exists(tmp):
            os.remove(tmp)
        raise RuntimeError(f'combined 转码失败 rc={rc_color}/{rc_alpha}/{rc_out} frames={frames} {err}')
    os.replace(tmp, mov_path)
    return True


def main():
    args = sys.argv[1:]
    force = '--force' in args
    jobs = 4
    if '--jobs' in args:
        jobs = max(1, int(args[args.index('--jobs') + 1]))
    os.makedirs(MEDIA_DIR, exist_ok=True)
    skins = {}
    tasks = []  # (src, dst, dst_rel, q, alpha_quality, max_width)

    # ---- DeepSeek（fish-pet 109 段动画 + 新版高清素材）----
    crops_path = os.path.join(ROOT, 'tools', 'crops.json')
    if not os.path.exists(crops_path):
        crops_path = os.path.join(OUT_DIR, 'crops.json')
    crops = {}
    if os.path.exists(crops_path):
        crops = json.load(open(crops_path, encoding='utf-8'))
    fish_manifest_path = os.path.join(ANIMS_DIR, 'manifest.js')
    if os.path.exists(fish_manifest_path):
        fish = load_js_manifest(fish_manifest_path, 'window.FISH_MANIFEST =')
        pools = fish.get('pools', {})
        names = pools.get('names') or {}
        work = pools.get('work', [])
        sleep = pools.get('sleep', [])
        categories = pools.get('categories', [])
        clip_pools = pools.get('clipPools') or {}
        clicks = list(pools.get('clicks', []))
        # Swift 端只打包实际用到的动作（核心池 + 点击 + 旧拖拽/睡觉起止），避免把废弃的 100 多条旧动作带进包里
        used = set(clicks)
        for arr in clip_pools.values():
            used.update(arr)
        for k in ('idle', 'drag', 'clickHappy', 'workingEdit', 'workingSearch'):
            if names.get(k): used.add(names[k])
        # 旧版低清睡觉起止已废弃，只打包中间那段高清「沙发打瞌睡」
        for n in list(work) + (sleep[1:2] if len(sleep) > 1 else []):
            if n: used.add(n)
        used.update(pools.get('cueMap', {}).values())
        fish_files = {}
        alpha_files = {}
        combined_names = []
        for name, rel in fish.get('assets', {}).items():
            if name not in used:
                continue
            src = os.path.join(ANIMS_DIR, rel)
            base = os.path.splitext(os.path.basename(rel))[0]
            crop = crops.get(name)
            fps = 24 if crop else None
            if crop and os.path.exists(src):
                if 'deepseek' in COMBINED_HD_SKINS:
                    # 鲸鱼娘先切单流拼帧：一个文件同时装颜色 YUV 与 alpha Y
                    dst_rel = f'deepseek/{base}_c.mov'
                    dst = os.path.join(MEDIA_DIR, dst_rel)
                    tasks.append(('combined', src, dst, dst_rel, 40, None, 0, crop, fps, 1.0))
                    fish_files[name] = dst_rel
                    combined_names.append(name)
                else:
                    # HD 档：预裁透明画布，拆成不透明颜色层 + 灰度 alpha 层
                    dst_rel = f'deepseek/{base}.mov'
                    dst = os.path.join(MEDIA_DIR, dst_rel)
                    alpha_dst_rel = f'deepseek/{base}_a.mov'
                    alpha_dst = os.path.join(MEDIA_DIR, alpha_dst_rel)
                    tasks.append(('color', src, dst, dst_rel, 40, None, 0, crop, fps, 1.0))
                    tasks.append(('mask', src, alpha_dst, alpha_dst_rel, 40, None, 0, crop, fps, 1.0))
                    fish_files[name] = dst_rel
                    alpha_files[name] = alpha_dst_rel
            else:
                dst_rel = f'deepseek/{base}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                if os.path.exists(src):
                    tasks.append(('alpha', src, dst, dst_rel, 40, '0.5', 0, None, None, None))
                fish_files[name] = dst_rel
        random_names = []
        for c in categories:
            random_names.extend(c.get('actions', []))
        random_names.extend(clicks)
        for m in pools.get('moves', []):
            random_names.append(m if isinstance(m, str) else m.get('name'))
        skins['deepseek'] = {
            'label': '蓝毛小女仆',
            'modelLabel': 'DeepSeek',
            'files': fish_files,
            'alphaFiles': alpha_files,
            'combined': combined_names,
            'crops': crops,
            'clipPools': clip_pools,
            'durations': {},
            'clips': {
                'workingEdit': names.get('workingEdit'),
                'workingSearch': names.get('workingSearch'),
                'idle': names.get('idle', '待机呼吸休闲'),
                'sleep': sleep[1] if len(sleep) > 1 else None,
                'sleepStart': None,
                'sleepWake': None,
                'drag': (pools.get('names') or {}).get('drag'),
                'thinking': work[0] if len(work) > 0 else None,
                'working': work[1] if len(work) > 1 else None,
                'result': work[2] if len(work) > 2 else None,
                'waiting': work[3] if len(work) > 3 else None,
                'success': work[4] if len(work) > 4 else None,
                'error': work[5] if len(work) > 5 else None,
            },
            'clicks': clicks,
            'random': [n for n in dict.fromkeys(random_names) if n],
        }
    else:
        print('warn: assets/anims/manifest.js missing, skip deepseek', file=sys.stderr)

    # ---- Claude / GPT / Gemini（aboutme-pets 转换）----
    about_path = os.path.join(SKINS_DIR, 'manifest.js')
    if os.path.exists(about_path):
        about = load_js_manifest(about_path, 'window.ABOUTME_SKINS =')
        for skin_id, conf in about.items():
            files = {}
            alpha_files = {}
            skin_crops = {}
            actions = conf.get('actions', {})
            for key, rel in actions.items():
                src = os.path.join(SKINS_DIR, rel)
                dst_rel = f'{skin_id}/{key}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                # 高清形象：优先用 assets/dsh/<skin>_clean 的清洗版（颜色层 + alpha 层 + 裁剪框）
                hd_conf = SKIN_HD_DIRS.get(skin_id)
                hd_name = hd_conf[1].get(key) if hd_conf else None
                hd_src = os.path.join(DSH_DIR, hd_conf[0], hd_name + '.webm') if hd_name else None
                hd_crop = crops.get(f'{skin_id}:{hd_name}') if hd_name else None
                if hd_src and os.path.exists(hd_src) and isinstance(hd_crop, list) and len(hd_crop) == 4:
                    alpha_rel = f'{skin_id}/hd_{key}_a.mov'
                    dst_rel = f'{skin_id}/hd_{key}.mov'
                    dst = os.path.join(MEDIA_DIR, dst_rel)
                    alpha_dst = os.path.join(MEDIA_DIR, alpha_rel)
                    tasks.append(('color', hd_src, dst, dst_rel, 40, None, 0, hd_crop, 24, 1.0))
                    tasks.append(('mask', hd_src, alpha_dst, alpha_rel, 40, None, 0, hd_crop, 24, 1.0))
                    files[key] = dst_rel
                    alpha_files[key] = alpha_rel
                    skin_crops[key] = hd_crop
                    continue
                if os.path.exists(src):
                    tasks.append(('about', src, dst, dst_rel, None, '0.75', 0, None, None, None))
                files[key] = dst_rel
            skin_entry = {
                'label': conf.get('label', skin_id),
                'modelLabel': conf.get('modelLabel', skin_id),
                'files': files,
                'clips': {
                    'idle': 'idle',
                    'sleep': 'sleep' if 'sleep' in files else None,
                    'sleepStart': None,
                    'sleepWake': None,
                    'drag': 'drag',
                    'thinking': 'thinking',
                    'working': 'working',
                    'result': 'result',
                    'waiting': 'waiting',
                    'success': 'success',
                    'error': 'error',
                },
                'clicks': conf.get('clicks', []),
                'random': conf.get('clicks', []),
            }
            if alpha_files:
                skin_entry['alphaFiles'] = alpha_files
            if skin_crops:
                skin_entry['crops'] = skin_crops
            skins[skin_id] = skin_entry

    def run_task(task):
        kind, src, dst, dst_rel, q, alpha_quality, max_width, crop, fps, scale_factor = task
        if kind == 'color':
            done = convert_color(src, dst, crop=crop, fps=fps, jobs_skip=not force, scale_factor=scale_factor or 1.0)
        elif kind == 'mask':
            done = convert_mask(src, dst, crop=crop, fps=fps, jobs_skip=not force, scale_factor=scale_factor or 1.0)
        elif kind == 'combined':
            done = convert_combined(src, dst, crop=crop, fps=fps, jobs_skip=not force, q=q, scale_factor=scale_factor or 1.0)
        else:
            done = convert(src, dst, jobs_skip=not force, q=q, alpha_quality=alpha_quality,
                           max_width=max_width, crop=crop, fps=fps)
        if done:
            print('convert', dst_rel, flush=True)

    with ThreadPoolExecutor(max_workers=jobs) as ex:
        list(ex.map(run_task, tasks))

    # 记录 DeepSeek 动作池中各动作的实际时长，供 Swift 端按循环周期轮换动作
    if 'deepseek' in skins:
        ds = skins['deepseek']
        files_map = ds.get('files', {})
        pool_names = []
        for arr in (ds.get('clipPools') or {}).values():
            pool_names.extend(arr)
        for n in (ds.get('clicks') or []):
            if n not in pool_names: pool_names.append(n)
        durations = {}
        for name in dict.fromkeys(pool_names):
            rel = files_map.get(name)
            if not rel: continue
            mp = os.path.join(MEDIA_DIR, rel)
            if not os.path.exists(mp): continue
            r = subprocess.run(['ffprobe', '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', mp],
                               capture_output=True, text=True)
            try:
                durations[name] = round(float(r.stdout.strip()), 3)
            except Exception:
                pass
        ds['durations'] = durations
        # 清理 Swift deepseek 目录中不再被引用的旧 mov，避免把废弃动作打进安装包
        allowed = set()
        for mp in (ds.get('files', {}), ds.get('alphaFiles', {})):
            allowed.update(mp.values())
        deep_dir = os.path.join(MEDIA_DIR, 'deepseek')
        removed = 0
        if os.path.isdir(deep_dir):
            for root, dirs, files in os.walk(deep_dir):
                for f in files:
                    if not f.endswith('.mov'):
                        continue
                    rel = os.path.relpath(os.path.join(root, f), MEDIA_DIR)
                    if rel not in allowed:
                        try:
                            os.remove(os.path.join(root, f))
                            removed += 1
                        except OSError:
                            pass
        if removed:
            print('pruned', removed, 'stale deepseek movs', flush=True)

    manifest = {'skins': skins}
    with open(os.path.join(OUT_DIR, 'skins.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('wrote', os.path.join(OUT_DIR, 'skins.json'), 'skins:', list(skins.keys()))


if __name__ == '__main__':
    main()
