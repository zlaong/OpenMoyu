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


def convert_color(webm_path, mov_path, crop=None, fps=None, jobs_skip=True):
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


def convert_mask(webm_path, mov_path, crop=None, fps=None, jobs_skip=True):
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
    parts += ['alphaextract', 'format=gray', 'scale=in_range=full:out_range=tv', 'format=yuv420p']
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
        fish_files = {}
        alpha_files = {}
        for name, rel in fish.get('assets', {}).items():
            src = os.path.join(ANIMS_DIR, rel)
            base = os.path.splitext(os.path.basename(rel))[0]
            crop = crops.get(name)
            fps = 24 if crop else None
            if crop and os.path.exists(src):
                # 新版高清素材：预裁透明画布，拆成不透明颜色层 + 灰度 alpha 层（避开 HEVC-alpha 慢路径与 BGRA 转换）
                dst_rel = f'deepseek/{base}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                alpha_dst_rel = f'deepseek/{base}_a.mov'
                alpha_dst = os.path.join(MEDIA_DIR, alpha_dst_rel)
                tasks.append(('color', src, dst, dst_rel, 40, None, 0, crop, fps))
                tasks.append(('mask', src, alpha_dst, alpha_dst_rel, 40, None, 0, crop, fps))
                fish_files[name] = dst_rel
                alpha_files[name] = alpha_dst_rel
            else:
                dst_rel = f'deepseek/{base}.mov'
                dst = os.path.join(MEDIA_DIR, dst_rel)
                if os.path.exists(src):
                    tasks.append(('alpha', src, dst, dst_rel, 40, '0.5', 0, None, None))
                fish_files[name] = dst_rel
        pools = fish.get('pools', {})
        work = pools.get('work', [])
        sleep = pools.get('sleep', [])
        categories = pools.get('categories', [])
        random_names = []
        for c in categories:
            random_names.extend(c.get('actions', []))
        random_names.extend(pools.get('clicks', []))
        for m in pools.get('moves', []):
            random_names.append(m if isinstance(m, str) else m.get('name'))
        names = pools.get('names') or {}
        clip_pools = pools.get('clipPools') or {}
        skins['deepseek'] = {
            'label': '蓝毛小女仆',
            'modelLabel': 'DeepSeek',
            'files': fish_files,
            'alphaFiles': alpha_files,
            'crops': crops,
            'clipPools': clip_pools,
            'durations': {},
            'clips': {
                'workingEdit': names.get('workingEdit'),
                'workingSearch': names.get('workingSearch'),
                'idle': names.get('idle', '待机呼吸休闲'),
                'sleep': sleep[1] if len(sleep) > 1 else None,
                'sleepStart': sleep[0] if len(sleep) > 0 else None,
                'sleepWake': sleep[2] if len(sleep) > 2 else None,
                'drag': (pools.get('names') or {}).get('drag'),
                'thinking': work[0] if len(work) > 0 else None,
                'working': work[1] if len(work) > 1 else None,
                'result': work[2] if len(work) > 2 else None,
                'waiting': work[3] if len(work) > 3 else None,
                'success': work[4] if len(work) > 4 else None,
                'error': work[5] if len(work) > 5 else None,
            },
            'clicks': pools.get('clicks', []),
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
                    tasks.append(('about', src, dst, dst_rel, None, '0.75', 0, None, None))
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
        kind, src, dst, dst_rel, q, alpha_quality, max_width, crop, fps = task
        if kind == 'color':
            done = convert_color(src, dst, crop=crop, fps=fps, jobs_skip=not force)
        elif kind == 'mask':
            done = convert_mask(src, dst, crop=crop, fps=fps, jobs_skip=not force)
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

    manifest = {'skins': skins}
    with open(os.path.join(OUT_DIR, 'skins.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('wrote', os.path.join(OUT_DIR, 'skins.json'), 'skins:', list(skins.keys()))


if __name__ == '__main__':
    main()
