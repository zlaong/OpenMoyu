#!/usr/bin/env python3
"""
从 fish-pet 的 gui-experimental.cjs 中提取全部动画素材和动画池配置。

用法：
  python3 extract-fish-assets.py <gui-experimental.cjs> <输出目录>

输出：
  <输出目录>/a001.webm ... a109.webm
  <输出目录>/manifest.js   （window.FISH_MANIFEST = { assets, pools }）

素材来源：opencode-fish-pet（移植自 dsh-pet），仅限非商业使用，
公开分发需署名 https://github.com/PC2005-cloud/dsh-pet 。
"""
import base64
import json
import os
import re
import sys


def parse_object_after(source, marker):
    start = source.index(marker) + len(marker)
    rest = source[start:]
    depth = 0
    in_str = False
    esc = False
    end = None
    for i, ch in enumerate(rest):
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                end = i + 1
                break
    if end is None:
        raise ValueError(f"unterminated object after {marker}")
    return json.loads(rest[:end])


def main():
    if len(sys.argv) != 3:
        print("usage: extract-fish-assets.py <gui-experimental.cjs> <out_dir>")
        raise SystemExit(2)
    src_path, out_dir = sys.argv[1], sys.argv[2]
    source = open(src_path, encoding="utf-8").read()
    assets = parse_object_after(source, "const ASSETS = ")
    pools = parse_object_after(source, "const POOLS = ")

    os.makedirs(out_dir, exist_ok=True)
    file_map = {}
    for idx, (name, data_url) in enumerate(assets.items(), start=1):
        m = re.match(r"^data:video/webm;base64,(.+)$", data_url, re.S)
        if not m:
            raise ValueError(f"unexpected asset format for {name}")
        filename = f"a{idx:03d}.webm"
        with open(os.path.join(out_dir, filename), "wb") as f:
            f.write(base64.b64decode(m.group(1)))
        file_map[name] = filename

    manifest = {"assets": file_map, "pools": pools}
    with open(os.path.join(out_dir, "manifest.js"), "w", encoding="utf-8") as f:
        f.write("window.FISH_MANIFEST = ")
        json.dump(manifest, f, ensure_ascii=False)
        f.write(";\n")
    print(f"extracted {len(file_map)} animations + manifest to {out_dir}")


if __name__ == "__main__":
    main()
