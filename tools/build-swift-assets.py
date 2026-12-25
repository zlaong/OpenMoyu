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
        low_files = {}
        low_alpha_files = {}
        for name, rel in fish.get('assets', {}).items():
            if name not in used:
                continue
            src = os.path.join(ANIMS_DIR, rel)
            base = os.path.splitext(os.path.basename(rel))[0]
            crop = crops.get(name)
            fps = 24 if crop else None
            if crop and os.path.exists(src):
                # HD 档：预裁透明画布，拆成不透明颜色层 + 灰度 alpha 层
                dst_rel = f'deepseek/{base}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                alpha_dst_rel = f'deepseek/{base}_a.mov'
                alpha_dst = os.path.join(MEDIA_DIR, alpha_dst_rel)
                # 低清档：0.65 倍（约 832×468 等效），宠物缩放 <=125% 时自动使用
                low_dst_rel = f'deepseek/low/{base}.mov'
                low_dst = os.path.join(MEDIA_DIR, low_dst_rel)
                low_alpha_rel = f'deepseek/low/{base}_a.mov'
                low_alpha_dst = os.path.join(MEDIA_DIR, low_alpha_rel)
                tasks.append(('color', src, dst, dst_rel, 40, None, 0, crop, fps, 1.0))
                tasks.append(('mask', src, alpha_dst, alpha_dst_rel, 40, None, 0, crop, fps, 1.0))
                tasks.append(('color', src, low_dst, low_dst_rel, 40, None, 0, crop, fps, 0.65))
                tasks.append(('mask', src, low_alpha_dst, low_alpha_rel, 40, None, 0, crop, fps, 0.65))
                fish_files[name] = dst_rel
                alpha_files[name] = alpha_dst_rel
                low_files[name] = low_dst_rel
                low_alpha_files[name] = low_alpha_rel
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
            'lowFiles': low_files,
            'lowAlphaFiles': low_alpha_files,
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
            actions = conf.get('actions', {})
            for key, rel in actions.items():
                src = os.path.join(SKINS_DIR, rel)
                dst_rel = f'{skin_id}/{key}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                if os.path.exists(src):
                    tasks.append(('about', src, dst, dst_rel, None, '0.75', 0, None, None, None))
                files[key] = dst_rel
            skins[skin_id] = {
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

    def run_task(task):
        kind, src, dst, dst_rel, q, alpha_quality, max_width, crop, fps, scale_factor = task
        if kind == 'color':
            done = convert_color(src, dst, crop=crop, fps=fps, jobs_skip=not force, scale_factor=scale_factor or 1.0)
        elif kind == 'mask':
            done = convert_mask(src, dst, crop=crop, fps=fps, jobs_skip=not force, scale_factor=scale_factor or 1.0)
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
        for mp in (ds.get('files', {}), ds.get('alphaFiles', {}), ds.get('lowFiles', {}), ds.get('lowAlphaFiles', {})):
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
