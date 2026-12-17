#!/usr/bin/env python3
"""
从 aboutme-pets 下载选定角色动作，并转换成透明 WebM（VP9 alpha），供桌宠使用。

用法：
  python3 build-aboutme-skins.py <输出目录> [--only claude,gpt,gemini] [--jobs 2]

依赖：Python3 + Pillow，ffmpeg（libvpx-vp9 编码器）。

授权说明：
  角色立绘来自 https://github.com/lokicorvus/crosspet （CC BY-NC-SA 4.0）
  动作素材来自 https://github.com/hunmer/aboutme-pets （见 THIRD_PARTY_NOTICES.md）
  仅限个人与非商业使用，公开分发须署名。
"""
import concurrent.futures
import io
import json
import os
import subprocess
import sys
import time
import urllib.parse
import urllib.request

from PIL import Image

REPO_RAW = 'https://raw.githubusercontent.com/hunmer/aboutme-pets/main'
HEADERS = {
    'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120 Safari/537.36',
    'Referer': 'https://petdex.dev/',
}

SKINS = {
    'claude': {
        'label': '花花娘',
        'modelLabel': 'Claude',
        'pack': 'claude',
        'actions': {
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
        },
        'clicks': ['click1', 'click2', 'click3', 'click4', 'click5'],
    },
    'gpt': {
        'label': '白龙娘',
        'modelLabel': 'GPT',
        'pack': 'gpt',
        'actions': {
            'idle': '待机呼吸休闲',
            'sleep': '原地小憩沉眠',
            'drag': '被鼠标拖拽悬空反馈',
            'thinking': '思考冒泡',
            'working': '忙碌点按',
            'result': '原地敲击桌面互动',
            'waiting': '原地踱步张望',
            'success': '雀跃庆祝',
            'error': '垂头叹气冒汗',
            'click1': '开心跃动',
            'click2': '元气挥手',
            'click3': '害羞惊讶',
            'click4': '傲娇生气',
            'click5': '挠痒咯咯笑',
        },
        'clicks': ['click1', 'click2', 'click3', 'click4', 'click5'],
    },
    'gemini': {
        'label': '猫娘',
        'modelLabel': 'Gemini',
        'pack': 'gemini',
        'actions': {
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
        },
        'clicks': ['click1', 'click2', 'click3', 'click4'],
    },
}


def fetch(url, timeout=40):
    req = urllib.request.Request(url, headers=HEADERS)
    return urllib.request.urlopen(req, timeout=timeout).read()


def convert_action(pack, name, meta, out_path):
    if os.path.exists(out_path) and os.path.getsize(out_path) > 1000:
        return f'skip {out_path}'
    sp = meta.get('spritesheet') or {}
    fw = int(sp.get('frameWidth') or 640)
    fh = int(sp.get('frameHeight') or 360)
    cols = int(sp.get('columns') or 8)
    frames = int(sp.get('frameCount') or 120)
    fps = float(sp.get('fps') or 12)
    webp_path = meta.get('sources', {}).get('webp') or f'spritesheet/{name}.webp'
    url = f'{REPO_RAW}/pets/{pack}/{urllib.parse.quote(webp_path)}'
    data = fetch(url)
    sheet = Image.open(io.BytesIO(data)).convert('RGBA')
    if sheet.width < cols * fw or sheet.height < ((frames + cols - 1) // cols) * fh:
        raise ValueError(f'unexpected sheet size {sheet.size} for {pack}/{name}')
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    tmp_out = out_path + '.tmp.webm'
    cmd = [
        'ffmpeg', '-y', '-loglevel', 'error',
        '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', f'{fw}x{fh}', '-r', str(fps), '-i', '-',
        '-c:v', 'libvpx-vp9', '-pix_fmt', 'yuva420p', '-auto-alt-ref', '0', '-lag-in-frames', '0',
        '-b:v', '0', '-crf', '36', '-cpu-used', '4', '-row-mt', '1', '-an', tmp_out,
    ]
    proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        for i in range(frames):
            col = i % cols
            row = i // cols
            frame = sheet.crop((col * fw, row * fh, (col + 1) * fw, (row + 1) * fh))
            proc.stdin.write(frame.tobytes())
        proc.stdin.close()
        err = proc.stderr.read()
        code = proc.wait()
        if code != 0:
            raise RuntimeError(err.decode('utf-8', 'ignore')[:400])
        os.replace(tmp_out, out_path)
        return f'ok {out_path} {os.path.getsize(out_path) // 1024}KB'
    except Exception:
        try:
            proc.kill()
        except Exception:
            pass
        if os.path.exists(tmp_out):
            os.remove(tmp_out)
        raise


def main():
    if len(sys.argv) < 2:
        print('usage: build-aboutme-skins.py <out_dir> [--only claude,gpt,gemini] [--jobs 2]')
        raise SystemExit(2)
    out_dir = sys.argv[1]
    only = None
    jobs = 2
    args = sys.argv[2:]
    for i, a in enumerate(args):
        if a == '--only' and i + 1 < len(args):
            only = set(args[i + 1].split(','))
        if a == '--jobs' and i + 1 < len(args):
            jobs = int(args[i + 1])
    os.makedirs(out_dir, exist_ok=True)
    manifest = {}
    tasks = []
    for skin_id, conf in SKINS.items():
        if only and skin_id not in only:
            continue
        pack = conf['pack']
        actions = json.loads(fetch(f'{REPO_RAW}/pets/{pack}/actions.json').decode('utf-8'))
        by_name = {}
        for a in actions.get('animations', []):
            by_name[a.get('name')] = a
            by_name[a.get('id')] = a
        out_actions = {}
        for key, action_name in conf['actions'].items():
            meta = by_name.get(action_name)
            if not meta:
                raise SystemExit(f'action not found: {pack}/{action_name}')
            rel = f'{skin_id}/{key}.webm'
            out_actions[key] = rel
            tasks.append((pack, action_name, meta, os.path.join(out_dir, rel)))
        manifest[skin_id] = {
            'label': conf['label'],
            'modelLabel': conf['modelLabel'],
            'actions': out_actions,
            'clicks': conf['clicks'],
        }
    total = len(tasks)
    done = 0
    t0 = time.time()
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        futs = {pool.submit(convert_action, *t): t[3] for t in tasks}
        for fut in concurrent.futures.as_completed(futs):
            done += 1
            try:
                msg = fut.result()
            except Exception as e:
                msg = f'ERR {futs[fut]}: {e}'
            print(f'[{done}/{total}] {msg}', flush=True)
    with open(os.path.join(out_dir, 'manifest.js'), 'w', encoding='utf-8') as f:
        f.write('window.ABOUTME_SKINS = ')
        json.dump(manifest, f, ensure_ascii=False)
        f.write(';\n')
    print(f'done {total} actions in {time.time() - t0:.1f}s -> {out_dir}', flush=True)


if __name__ == '__main__':
    main()
