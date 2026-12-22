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


def video_width(path):
    out = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'v:0',
         '-show_entries', 'stream=width', '-of', 'csv=p=0', path],
        capture_output=True, text=True)
    try:
        return int(out.stdout.strip().split(',')[0])
    except Exception:
        return 0


def convert(webm_path, mov_path, jobs_skip=True, q=None, alpha_quality='0.75', max_width=0):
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
    vf = (
        'format=gbrap:alpha_modes=straight,'
        'premultiply_dynamic,'
        'format=bgra:alpha_modes=premultiplied,'
    )
    w = video_width(webm_path)
    if max_width > 0 and w > max_width:
        # 桌面宠物显示宽度约 413pt（Retina 2x 约 826px），960 宽已足够清晰；
        # 降到 960×540 可显著降低 Intel 机型上 HEVC-alpha 的解码与合成负载
        vf += f'scale={max_width}:-2:flags=lanczos,fps=24,'
    vf += 'setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709'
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


def main():
    args = sys.argv[1:]
    force = '--force' in args
    jobs = 4
    if '--jobs' in args:
        jobs = max(1, int(args[args.index('--jobs') + 1]))
    os.makedirs(MEDIA_DIR, exist_ok=True)
    skins = {}
    tasks = []  # (src, dst, dst_rel, q, alpha_quality, max_width)

    # ---- DeepSeek（fish-pet 109 段动画）----
    fish_manifest_path = os.path.join(ANIMS_DIR, 'manifest.js')
    if os.path.exists(fish_manifest_path):
        fish = load_js_manifest(fish_manifest_path, 'window.FISH_MANIFEST =')
        fish_files = {}
        for name, rel in fish.get('assets', {}).items():
            src = os.path.join(ANIMS_DIR, rel)
            base = os.path.splitext(os.path.basename(rel))[0]
            dst_rel = f'deepseek/{base}.mov'
            dst = os.path.join(MEDIA_DIR, dst_rel)
            if os.path.exists(src):
                # DeepSeek 源保持原始分辨率和帧率（新版为 1280×720@30fps）；裁剪与合成优化由播放器完成
                tasks.append((src, dst, dst_rel, 40, '0.5', 0))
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
        crops_path = os.path.join(ROOT, 'tools', 'crops.json')
        if not os.path.exists(crops_path):
            crops_path = os.path.join(OUT_DIR, 'crops.json')
        crops = {}
        if os.path.exists(crops_path):
            crops = json.load(open(crops_path, encoding='utf-8'))
        skins['deepseek'] = {
            'label': '蓝毛小女仆',
            'modelLabel': 'DeepSeek',
            'files': fish_files,
            'crops': crops,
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
                    tasks.append((src, dst, dst_rel, None, '0.75', 0))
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
        src, dst, dst_rel, q, alpha_quality, max_width = task
        if convert(src, dst, jobs_skip=not force, q=q, alpha_quality=alpha_quality, max_width=max_width):
            print('convert', dst_rel, flush=True)

    with ThreadPoolExecutor(max_workers=jobs) as ex:
        list(ex.map(run_task, tasks))

    manifest = {'skins': skins}
    with open(os.path.join(OUT_DIR, 'skins.json'), 'w', encoding='utf-8') as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    print('wrote', os.path.join(OUT_DIR, 'skins.json'), 'skins:', list(skins.keys()))


if __name__ == '__main__':
    main()
