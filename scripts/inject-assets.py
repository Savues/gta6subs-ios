#!/usr/bin/env python3
"""把散装图标资源注入已构建的 .app（Linux/WSL 没有 actool 时的替代方案）。

用法：
    python3 scripts/inject-assets.py <path/to/GTA6Subs.app>

做两件事：
1) 复制 Assets/prebuilt/AppIcon*.png 到 .app 根目录
2) 在 Info.plist 写入 CFBundleIcons / CFBundleIcons~ipad

散装 PNG + CFBundleIconFiles 在侧载场景下与 Assets.car 等效。
"""
import os
import plistlib
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Assets", "prebuilt")

ICONS = {
    "CFBundleIcons": {
        "CFBundlePrimaryIcon": {
            "CFBundleIconFiles": ["AppIcon60x60"],
            "CFBundleIconName": "AppIcon",
        }
    },
    "CFBundleIcons~ipad": {
        "CFBundlePrimaryIcon": {
            "CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"],
            "CFBundleIconName": "AppIcon",
        }
    },
}


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2

    app = sys.argv[1].rstrip("/")
    if not app.endswith(".app") or not os.path.isdir(app):
        print(f"不是有效的 .app 目录：{app}")
        return 2

    copied = []
    for name in sorted(os.listdir(SRC)):
        if not name.endswith(".png"):
            continue
        shutil.copy2(os.path.join(SRC, name), os.path.join(app, name))
        copied.append(name)

    plist_path = os.path.join(app, "Info.plist")
    with open(plist_path, "rb") as f:
        info = plistlib.load(f)
    info.update(ICONS)
    with open(plist_path, "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)

    print(f"已注入 {len(copied)} 个图标：{', '.join(copied)}")
    print("Info.plist 已写入 CFBundleIcons")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
