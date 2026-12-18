#!/usr/bin/env python3
"""Vẽ icon của SysMon và xuất AppIcon.icns (cần Pillow + iconutil của macOS).

Chỉ cần chạy khi muốn đổi icon:  python3 scripts/make_icon.py
Kết quả ghi vào Resources/AppIcon.icns; build.sh chỉ việc chép vào app.
Đặt biến ICON_PREVIEW=đường/dẫn.png để lưu thêm ảnh xem trước 1024px.
"""
import os
import shutil
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, os.pardir, "Resources", "AppIcon.icns")
S = 2048            # vẽ ở 2x rồi thu nhỏ để mượt cạnh
K = S / 1024        # mọi toạ độ bên dưới tính theo khung 1024


def px(*v):
    return [x * K for x in v]


def vertical_gradient(top, bottom):
    grad = Image.new("RGB", (1, S))
    for y in range(S):
        t = y / (S - 1)
        grad.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return grad.resize((S, S))


def draw_icon() -> Image.Image:
    # nền: hình vuông bo góc kiểu macOS, gradient tím than -> tím
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle(px(100, 100, 924, 924), radius=185 * K, fill=255)
    icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    icon.paste(vertical_gradient((30, 41, 82), (91, 33, 182)), (0, 0), mask)
    d = ImageDraw.Draw(icon)
    # lớp phủ để các nét bán trong suốt hoà vào nền (ImageDraw vẽ thẳng lên RGBA sẽ "khoét" alpha)
    over = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    od = ImageDraw.Draw(over)

    # 3 cột: CPU / RAM / Disk — trắng mờ làm rãnh, phần đầy có màu
    base_y, top_y, w, gap = 770, 300, 128, 56
    x0 = 512 - (3 * w + 2 * gap) / 2
    levels = [0.55, 0.78, 0.40]
    colors = [(96, 165, 250), (192, 132, 252), (251, 191, 36)]   # xanh dương, tím, vàng
    for i, (lv, col) in enumerate(zip(levels, colors)):
        x = x0 + i * (w + gap)
        od.rounded_rectangle(px(x, top_y, x + w, base_y), radius=30 * K, fill=(255, 255, 255, 46))
    icon.alpha_composite(over)
    for i, (lv, col) in enumerate(zip(levels, colors)):
        x = x0 + i * (w + gap)
        y = base_y - (base_y - top_y) * lv
        d.rounded_rectangle(px(x, y, x + w, base_y), radius=30 * K, fill=col + (255,))

    # đường nhịp tim xanh lá chạy ngang qua các cột, có quầng sáng
    pts = [(170, 560), (330, 560), (385, 470), (445, 680), (515, 360),
           (580, 610), (625, 520), (680, 560), (854, 560)]
    line = [(x * K, y * K) for x, y in pts]
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(glow).line(line, fill=(74, 222, 128, 170), width=round(58 * K), joint="curve")
    icon.alpha_composite(glow.filter(ImageFilter.GaussianBlur(22 * K)))
    halo = ImageDraw.Draw(icon)
    halo.line(line, fill=(15, 23, 42, 255), width=round(46 * K), joint="curve")      # viền tối cho dễ đọc
    for x, y in (pts[0], pts[-1]):                                                     # đầu tròn cho viền
        halo.ellipse(px(x - 23, y - 23, x + 23, y + 23), fill=(15, 23, 42, 255))
    halo.line(line, fill=(74, 222, 128, 255), width=round(26 * K), joint="curve")
    for x, y in (pts[0], pts[-1]):
        halo.ellipse(px(x - 13, y - 13, x + 13, y + 13), fill=(74, 222, 128, 255))

    # chấm "đang hoạt động" ở góc trên phải
    cx, cy, r = 800, 222, 46
    ring = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(ring).ellipse(px(cx - r - 16, cy - r - 16, cx + r + 16, cy + r + 16), fill=(74, 222, 128, 80))
    icon.alpha_composite(ring)
    d.ellipse(px(cx - r, cy - r, cx + r, cy + r), fill=(74, 222, 128, 255))
    return icon.resize((1024, 1024), Image.LANCZOS)


def main():
    icon = draw_icon()
    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, "AppIcon.iconset")
        os.makedirs(iconset)
        for size in (16, 32, 128, 256, 512):
            icon.resize((size, size), Image.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}.png"))
            icon.resize((size * 2, size * 2), Image.LANCZOS).save(os.path.join(iconset, f"icon_{size}x{size}@2x.png"))
        out = os.path.join(tmp, "AppIcon.icns")
        subprocess.run(["/usr/bin/iconutil", "-c", "icns", iconset, "-o", out], check=True)
        shutil.copyfile(out, OUT)
    preview = os.environ.get("ICON_PREVIEW")
    if preview:
        icon.save(preview)
    print("Đã tạo", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
