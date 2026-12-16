#!/usr/bin/env python3
"""生成 TrafficLab iOS App 图标（1024×1024，RGB 无透明通道）。

为什么用脚本而不是直接提交 PNG：
  GitHub 仓库通过纯文本通道上传，二进制图标不方便入库，因此把图标做成
  「可复现生成」：CI 在 xcodebuild 之前跑一遍本脚本补齐
  TrafficLab/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png。

依赖：Pillow（macOS 上 `python3 -m pip install --user pillow`）。
用法：python3 scripts/make_icon.py [输出路径]
"""
import math
import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFilter
except ImportError:  # pragma: no cover
    sys.stderr.write("需要 Pillow：python3 -m pip install --user pillow\n")
    raise

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_OUT = os.path.join(
    ROOT, "TrafficLab", "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png"
)

SIZE = 1024
SS = 3  # 超采样倍数，最后 LANCZOS 缩回 1024
S = SIZE * SS

# 品牌色
C_START = (11, 84, 224)    # #0B54E0
C_MID = (30, 139, 255)     # #1E8BFF
C_END = (0, 217, 192)      # #00D9C0
C_CYAN = (140, 250, 255)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def make_background():
    """对角三段渐变 + 径向高光 + 斜向光带。低分辨率生成后放大，省时且柔和。"""
    n = 192
    img = Image.new("RGB", (n, n))
    px = img.load()
    for y in range(n):
        for x in range(n):
            u = x / (n - 1)
            v = y / (n - 1)
            t = (u * 0.55 + v * 0.45)
            if t < 0.5:
                c = lerp(C_START, C_MID, t / 0.5)
            else:
                c = lerp(C_MID, C_END, (t - 0.5) / 0.5)

            # 左上径向高光
            dx, dy = u - 0.26, v - 0.16
            d = math.sqrt(dx * dx + dy * dy)
            glow = max(0.0, 1.0 - d / 0.55) ** 2 * 0.30
            c = lerp(c, (255, 255, 255), glow)

            # 斜向柔光带（从左下到右上）
            band = (u + v) - 0.86
            streak = math.exp(-(band * band) / 0.012) * 0.10
            c = lerp(c, (255, 255, 255), streak)

            # 右下角压暗一点，增加纵深
            dx2, dy2 = u - 1.05, v - 1.08
            d2 = math.sqrt(dx2 * dx2 + dy2 * dy2)
            shade = max(0.0, 1.0 - d2 / 0.62) ** 2 * 0.16
            c = lerp(c, (2, 44, 120), shade)

            px[x, y] = tuple(max(0, min(255, int(round(ch)))) for ch in c)

    return img.resize((S, S), Image.BICUBIC)


def arc_point(cx, cy, r, deg):
    rad = math.radians(deg)
    return (cx + r * math.cos(rad), cy + r * math.sin(rad))


def draw_cap(draw, pt, radius, fill):
    draw.ellipse(
        [pt[0] - radius, pt[1] - radius, pt[0] + radius, pt[1] + radius], fill=fill
    )


def build_icon():
    bg = make_background().convert("RGBA")

    # 坐标按 1024 设计稿书写，乘以 SS 得到超采样画布上的像素
    k = float(SS)
    cx, cy = 512 * k, 528 * k
    r_out = 352 * k
    r_in = 276 * k
    r_mid = (r_out + r_in) / 2.0
    thick = r_out - r_in

    START, END = 142.0, 398.0        # 缺口朝下（约 100° 的开叉，像速度表）
    PROGRESS = START + (END - START) * 0.70

    # ---------- 底层光晕 ----------
    glow_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow_layer)
    gd.arc([cx - r_mid, cy - r_mid, cx + r_mid, cy + r_mid],
           START, PROGRESS, fill=C_CYAN + (150,), width=int(thick))
    end_pt = arc_point(cx, cy, r_mid, PROGRESS)
    gd.ellipse(
        [end_pt[0] - thick * 0.42, end_pt[1] - thick * 0.42,
         end_pt[0] + thick * 0.42, end_pt[1] + thick * 0.42],
        fill=(255, 255, 255, 170),
    )
    glow_layer = glow_layer.filter(ImageFilter.GaussianBlur(radius=30 * k))
    bg.alpha_composite(glow_layer)

    # ---------- 仪表盘底环 ----------
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    rd = ImageDraw.Draw(ring)
    rd.arc([cx - r_out, cy - r_out, cx + r_out, cy + r_out],
           START, END, fill=(255, 255, 255, 78), width=int(thick))
    # 底环内缘高光，做出玻璃感
    rd.arc([cx - r_in - 3 * k, cy - r_in - 3 * k, cx + r_in + 3 * k, cy + r_in + 3 * k],
           START + 2, END - 2, fill=(255, 255, 255, 55), width=max(1, int(2.5 * k)))

    # ---------- 进度弧（青色渐变到白） ----------
    segs = 48
    for i in range(segs):
        a0 = START + (PROGRESS - START) * i / segs
        a1 = START + (PROGRESS - START) * (i + 1) / segs + 0.25
        t = i / max(segs - 1, 1)
        col = lerp((56, 232, 255), (255, 255, 255), t ** 0.85)
        rd.arc([cx - r_mid, cy - r_mid, cx + r_mid, cy + r_mid],
               a0, a1, fill=col + (255,), width=int(thick))
    # 两端圆头
    draw_cap(rd, arc_point(cx, cy, r_mid, PROGRESS), thick / 2, (255, 255, 255, 255))
    bg.alpha_composite(ring)

    # 弧末端发光圆点
    dot_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dot_layer)
    dr = thick * 0.30
    dd.ellipse([end_pt[0] - dr, end_pt[1] - dr, end_pt[0] + dr, end_pt[1] + dr],
               fill=(255, 255, 255, 255))
    dot_glow = dot_layer.filter(ImageFilter.GaussianBlur(radius=14 * k))
    bg.alpha_composite(dot_glow)
    bg.alpha_composite(dot_layer)

    # ---------- 闪电 ----------
    # 顶点相对仪表中心，基准 1024
    raw = [
        (40, -194),
        (-116, 30),
        (-14, 30),
        (-52, 194),
        (118, -28),
        (16, -28),
    ]
    # 轻微顺时针旋转，更有速度感
    ang = math.radians(7)
    ca, sa = math.cos(ang), math.sin(ang)
    raw = [(x * ca - y * sa, x * sa + y * ca) for x, y in raw]
    pts = [(cx + x * k, cy + y * k) for x, y in raw]

    bolt_glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(bolt_glow).polygon(pts, fill=(255, 255, 255, 130))
    bolt_glow = bolt_glow.filter(ImageFilter.GaussianBlur(radius=22 * k))
    bg.alpha_composite(bolt_glow)

    # 阴影让闪电浮起来
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh_pts = [(x + 6 * k, y + 12 * k) for x, y in pts]
    ImageDraw.Draw(shadow).polygon(sh_pts, fill=(4, 40, 120, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=10 * k))
    bg.alpha_composite(shadow)

    bolt_mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(bolt_mask).polygon(pts, fill=255)

    # 闪电内部：从左上亮白到右下略带蓝的竖向渐变
    grad = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gp = grad.load()
    top_y = int(min(p[1] for p in pts))
    bot_y = int(max(p[1] for p in pts))
    for y in range(max(0, top_y), min(S - 1, bot_y) + 1):
        t = (y - top_y) / max(bot_y - top_y, 1)
        col = lerp((255, 255, 255), (208, 240, 255), t * 0.55)
        for x in range(S):
            gp[x, y] = col + (255,)
    grad.putalpha(bolt_mask)
    bg.alpha_composite(grad)

    # 闪电顶部高光
    hi = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hi)
    hi_pts = [
        (raw[0][0] * k + cx, raw[0][1] * k + cy),
        (raw[1][0] * k + cx, raw[1][1] * k + cy),
        (raw[2][0] * k + cx, raw[2][1] * k + cy),
        ((raw[2][0] + 10) * k + cx, (raw[2][1] + 40) * k + cy),
    ]
    hd.polygon(hi_pts, fill=(255, 255, 255, 140))
    hi = hi.filter(ImageFilter.GaussianBlur(radius=6 * k))
    bg.alpha_composite(hi)

    out = bg.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)
    return out


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUT
    os.makedirs(os.path.dirname(out), exist_ok=True)
    img = build_icon()
    img.save(out, "PNG", optimize=True)
    print("icon written:", out, os.path.getsize(out), "bytes")


if __name__ == "__main__":
    main()
