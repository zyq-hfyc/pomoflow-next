#!/usr/bin/env python3
"""PomoFlow 品牌图标生成器(2026-12-25 品牌统一批)。

用 App 内一致的「P 标」(渐变橙圆角底 + 白 P)重生成三端图标:
  - mobile:assets/icon/app_icon.png + app_icon_adaptive_fg.png
    (生成后需跑 `dart run flutter_launcher_icons` 落 mipmap)
  - desktop:icons/source.png / icon.png / 32x32 / 64x64 / 128x128(2x) /
    Square* 系列 / StoreLogo / icon.ico / icon.icns
  - (icons/android、icons/ios 是 `tauri icon` 的移动壳输出,当前无桌面
    移动目标,本脚本跳过;将来启用时跑 `cargo tauri icon` 重生成)

依赖:Pillow。用法:`py -3 scripts/gen-brand-icons.py`(仓库根执行)。
"""

from PIL import Image, ImageDraw, ImageFont
import os

C1 = (232, 89, 12)   # #E8590C  pfBrand(light)
C2 = (207, 78, 10)   # #CF4E0A  pfBrand600(渐变收尾)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONTS = [
    r"C:\Windows\Fonts\arialbd.ttf",
    r"C:\Windows\Fonts\segoeuib.ttf",
    r"C:\Windows\Fonts\arial.ttf",
]


def font(size: int):
    for path in FONTS:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def gradient(w: int, h: int) -> Image.Image:
    """左上 -> 右下对角渐变(与桌面 login _logo 的 pfBrand -> pfBrand600 一致)。"""
    base = Image.new("RGB", (w, h))
    px = base.load()
    denom = max(w + h - 2, 1)
    for y in range(h):
        for x in range(w):
            t = (x + y) / denom
            px[x, y] = (
                int(C1[0] + (C2[0] - C1[0]) * t),
                int(C1[1] + (C2[1] - C1[1]) * t),
                int(C1[2] + (C2[2] - C1[2]) * t),
            )
    return base


def rounded_mask(w: int, h: int, corner: float) -> Image.Image:
    m = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(m)
    d.rounded_rectangle([0, 0, w - 1, h - 1], radius=int(w * corner), fill=255)
    return m


def p_icon(size: int, corner: float = 0.22, letter: float = 0.62,
           fg_only: bool = False) -> Image.Image:
    """P 标:fg_only=False 圆角渐变底;True 透明底白 P(adaptive 前景)。"""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    if not fg_only:
        grad = gradient(size, size).convert("RGBA")
        img.paste(grad, (0, 0), rounded_mask(size, size, corner))
    d = ImageDraw.Draw(img)
    d.text((size / 2, size / 2), "P", font=font(int(size * letter)),
           fill=(255, 255, 255, 255), anchor="mm")
    return img


def main() -> None:
    mobile = os.path.join(ROOT, "apps", "mobile", "assets", "icon")
    desktop = os.path.join(ROOT, "apps", "desktop", "icons")

    # mobile 源图(flutter_launcher_icons 的输入)
    p_icon(1024).save(os.path.join(mobile, "app_icon.png"))
    p_icon(1024, fg_only=True, letter=0.50).save(
        os.path.join(mobile, "app_icon_adaptive_fg.png"))

    # desktop(源 + 各尺寸 + Windows 磁贴)
    p_icon(1024).save(os.path.join(desktop, "source.png"))
    p_icon(512).save(os.path.join(desktop, "icon.png"))
    named = {
        "32x32.png": 32,
        "64x64.png": 64,
        "128x128.png": 128,
        "128x128@2x.png": 256,
        "Square30x30Logo.png": 30,
        "Square44x44Logo.png": 44,
        "Square71x71Logo.png": 71,
        "Square89x89Logo.png": 89,
        "Square107x107Logo.png": 107,
        "Square142x142Logo.png": 142,
        "Square150x150Logo.png": 150,
        "Square284x284Logo.png": 284,
        "Square310x310Logo.png": 310,
        "StoreLogo.png": 50,
    }
    for name, size in named.items():
        p_icon(size).save(os.path.join(desktop, name))

    ico = p_icon(256)
    ico.save(os.path.join(desktop, "icon.ico"),
             sizes=[(16, 16), (24, 24), (32, 32), (48, 48),
                    (64, 64), (128, 128), (256, 256)])
    try:
        p_icon(1024).save(os.path.join(desktop, "icon.icns"),
                          sizes=[(16, 16), (32, 32), (64, 64), (128, 128),
                                 (256, 256), (512, 512), (1024, 1024)])
    except Exception as e:  # noqa: BLE001
        print(f"icns 生成失败(保留旧文件,macOS 构建前处理): {e}")

    print("品牌图标生成完毕:mobile assets/icon + desktop/icons")


if __name__ == "__main__":
    main()
