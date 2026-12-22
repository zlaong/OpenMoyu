#!/usr/bin/env python3
"""去除 VP9 透明 WebM 的绿幕边缘溢色 + alpha bleed，重新编码为 VP9-alpha WebM。

问题背景：
  从绿幕素材直接抠像导出的 VP9-alpha 视频，半透明边缘的 RGB 仍带有绿幕底色；
  加上 yuv420p 色度二次采样，解码后角色轮廓外侧会有一圈明显绿边。

处理流程（V2）：
  1) 仅在轮廓附近 despill：只处理半透明像素（alpha < 250）及其向内 2px 的相邻
     不透明边，把绿色分量夹到 max(R, B)。角色本体内部的不透明绿色（眼睛、配饰、
     布料）完全不动，避免误伤其它角色。
  2) alpha bleed：只处理 alpha < 8 的低透明度 / 全透明像素，用半径 4px 内最近的
     不透明前景色（alpha >= 128）扩散填充，保留 8 ~ 254 之间真实半透明边缘色；
     远离角色的全透明背景统一填前景平均色，避免重新编码 4:2:0 时绿底渗回边缘。
  3) 保持 1280x720 / 原始帧率 / 透明通道，重新编码为 VP9-alpha WebM（默认 CRF 28）。

用法：
  python3 tools/despill-webm.py <in.webm> <out.webm> [--crf 28]

依赖：Python3 + numpy + Pillow，ffmpeg（libvpx-vp9 编解码器）。
"""
import os
import subprocess
import sys
import time

import numpy as np
from PIL import Image, ImageFilter


def dilate(mask, radius):
    if radius <= 0:
        return mask
    im = Image.fromarray(mask.astype(np.uint8) * 255)
    return np.array(im.filter(ImageFilter.MaxFilter(radius * 2 + 1))) > 127


def bleed_nearest(rgb, alpha, low_thresh=8, anchor_thresh=128, radius=4):
    """把 alpha < low_thresh 的像素替换为半径内最近的前景颜色。

    只替换轮廓附近（radius 内）的低透明度像素；远处全透明背景填前景平均色。
    8 ~ 254 的真实半透明边缘像素保持原样。
    """
    low = alpha < low_thresh
    if not low.any():
        return rgb
    anchor = alpha >= anchor_thresh
    if not anchor.any():
        return rgb
    near = dilate(anchor, radius)
    target = low & near
    far = low & ~target
    mean = rgb[anchor].mean(axis=0)
    for c in range(3):
        rgb[..., c][far] = mean[c]
    ys, xs = np.where(target)
    if len(ys) == 0:
        return rgb
    h, w = alpha.shape
    assigned = np.zeros(len(ys), dtype=bool)
    colors = np.zeros((len(ys), 3), dtype=np.float32)
    offsets = [(dy, dx) for dy in range(-radius, radius + 1) for dx in range(-radius, radius + 1)
               if (dy or dx) and dy * dy + dx * dx <= radius * radius]
    offsets.sort(key=lambda o: o[0] * o[0] + o[1] * o[1])
    for dy, dx in offsets:
        if assigned.all():
            break
        rem = np.where(~assigned)[0]
        ty = ys[rem] + dy
        tx = xs[rem] + dx
        ok = (ty >= 0) & (ty < h) & (tx >= 0) & (tx < w)
        rem = rem[ok]
        ty = ty[ok]
        tx = tx[ok]
        hit = anchor[ty, tx]
        if hit.any():
            idx = rem[hit]
            colors[idx] = rgb[ty[hit], tx[hit]]
            assigned[idx] = True
    if (~assigned).any():
        colors[~assigned] = mean
    rgb[ys, xs] = colors
    return rgb


def process_frame(buf, w, h):
    arr = np.frombuffer(buf, dtype=np.uint8).reshape(h, w, 4).astype(np.float32)
    rgb = arr[..., :3]
    alpha = arr[..., 3]

    # 1) 仅轮廓附近 despill，保护角色内部的不透明绿色
    edge = alpha < 250
    near = dilate(edge, 2)
    mask = edge | near
    mx = np.maximum(rgb[..., 0], rgb[..., 2])
    rgb[..., 1] = np.where(mask, np.minimum(rgb[..., 1], mx), rgb[..., 1])

    # 2) alpha bleed：只替换 alpha < 8 的像素
    rgb = bleed_nearest(rgb, alpha, 8, 128, 4)

    arr[..., :3] = np.clip(rgb, 0, 255)
    return arr.round().astype(np.uint8).tobytes()


def main():
    args = list(sys.argv[1:])
    crf = '28'
    pos = []
    i = 0
    while i < len(args):
        if args[i] == '--crf' and i + 1 < len(args):
            crf = args[i + 1]
            i += 2
        else:
            pos.append(args[i])
            i += 1
    if len(pos) != 2:
        print(__doc__)
        raise SystemExit(2)
    src, dst = pos
    if os.path.exists(dst) and os.path.getsize(dst) > 1000:
        print(f'skip {dst}')
        return

    pr = subprocess.run(
        ['ffprobe', '-v', 'error', '-select_streams', 'v:0',
         '-show_entries', 'stream=width,height,r_frame_rate', '-of', 'csv=p=0', src],
        capture_output=True, text=True, check=True).stdout.strip().split(',')
    w, h = int(pr[0]), int(pr[1])
    fps = pr[2] if len(pr) > 2 else '30/1'
    nbytes = w * h * 4

    os.makedirs(os.path.dirname(os.path.abspath(dst)), exist_ok=True)
    tmp_dst = dst + '.tmp.webm'
    dec = subprocess.Popen(
        ['ffmpeg', '-v', 'error', '-c:v', 'libvpx-vp9', '-i', src,
         '-f', 'rawvideo', '-pix_fmt', 'rgba', '-'],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    enc = subprocess.Popen(
        ['ffmpeg', '-y', '-v', 'error', '-f', 'rawvideo', '-pix_fmt', 'rgba',
         '-s', f'{w}x{h}', '-r', fps, '-i', '-',
         '-c:v', 'libvpx-vp9', '-pix_fmt', 'yuva420p',
         '-auto-alt-ref', '0', '-lag-in-frames', '0',
         '-b:v', '0', '-crf', crf, '-cpu-used', '4', '-row-mt', '1', '-an',
         tmp_dst],
        stdin=subprocess.PIPE, stderr=subprocess.PIPE)
    n = 0
    t0 = time.time()
    try:
        while True:
            buf = dec.stdout.read(nbytes)
            if len(buf) < nbytes:
                break
            enc.stdin.write(process_frame(buf, w, h))
            n += 1
        enc.stdin.close()
        err = enc.stderr.read().decode('utf-8', 'ignore')
        code = enc.wait()
        dec.wait()
        if code != 0:
            raise RuntimeError(f'encode failed: {err[:500]}')
    except Exception:
        for p in (dec, enc):
            try:
                p.kill()
            except Exception:
                pass
        if os.path.exists(tmp_dst):
            os.remove(tmp_dst)
        raise
    os.replace(tmp_dst, dst)
    dt = time.time() - t0
    print(f'{os.path.basename(dst)}: {n} frames, {dt:.1f}s ({dt / max(1, n) * 1000:.0f}ms/f), {os.path.getsize(dst) / 1e6:.2f} MB', flush=True)


if __name__ == '__main__':
    main()
