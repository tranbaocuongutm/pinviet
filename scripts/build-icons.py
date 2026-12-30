#!/usr/bin/env python3
"""Sinh mọi icon và banner từ một bộ nét vẽ. Cần rsvg-convert, magick và iconutil (macOS).
Chỉ chạy khi sửa hình; kết quả đã nằm trong git."""
import json, os, subprocess, tempfile

os.chdir(os.path.join(os.path.dirname(__file__), ".."))
# Chữ 拼 (ghép, như trong 拼音) vẽ tay trên khung 100x100, không lấy từ phông chữ nào.
STROKES = [
    "M11 36H37", "M25 14V78Q25 86 17 84L13 82", "M11 63L38 53",
    "M57 14L64 27", "M84 14L77 27", "M54 36H91", "M51 57H95",
    "M63 36V56Q63 76 50 87", "M80 36V88",
]
GLYPH = " ".join(STROKES)
GREEN, DEEP, GOLD = "#12936A", "#075240", "#FFC83D"


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def glyph(x, y, size, color, width=8.5):
    k = size / 100
    return (f'<path transform="translate({x} {y}) scale({k})" d="{GLYPH}" fill="none" stroke="{color}" '
            f'stroke-width="{width}" stroke-linecap="round" stroke-linejoin="round"/>')


def tile(radius, inset=0):
    """Ô nền, chữ và con trỏ màu vàng đứng cạnh."""
    s = 1024 - 2 * inset
    k = s / 1024
    return f'''<defs><linearGradient id="nen" x1="0" y1="0" x2="1" y2="1"><stop stop-color="{GREEN}"/><stop offset="1" stop-color="{DEEP}"/></linearGradient></defs>
<rect x="{inset}" y="{inset}" width="{s}" height="{s}" rx="{radius}" fill="url(#nen)"/>
<g transform="translate({inset} {inset}) scale({k})">{glyph(142, 212, 600, "#fff")}
<rect x="798" y="262" width="58" height="500" rx="29" fill="{GOLD}"/></g>'''


def svg(w, h, body, extra=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {w} {h}"{extra}>\n{body}\n</svg>\n'


ICON = svg(1024, 1024, "<title>PinViet</title>\n" + tile(185, 100))
write("assets/icon.svg", ICON)
write("assets/icon-full.svg", svg(1024, 1024, tile(0)))
write("assets/menu.svg", svg(18, 18, glyph(1, 1, 16, "#000", 9), ' width="18" height="18"'))

FONT = "-apple-system,'Segoe UI',Roboto,'Helvetica Neue','PingFang SC','Noto Sans SC','Microsoft YaHei',Arial,sans-serif"


def text(x, y, size, s, fill="#fff", weight=400, anchor="start"):
    return f'<text x="{x}" y="{y}" font-size="{size}" fill="{fill}" font-weight="{weight}" text-anchor="{anchor}">{s}</text>'


cells = [("wǒ xiǎng hē", "我想喝", "tôi muốn uống", 196), ("chá", "…茶", "trà", 96), ("shuǐ", "…水", "nước", 96), ("kā fēi", "…咖啡", "cà phê", 116)]
x, panel = 674, []
for i, (pin, han, vi, w) in enumerate(cells):
    on = i == 0
    if on:
        panel.append(f'<rect x="{x}" y="112" width="{w}" height="104" rx="18" fill="{GREEN}"/>')
    m, soft = x + w / 2, "#D5F2E6" if on else "#5B6661"
    panel += [text(m, 138, 15, pin, soft, 400, "middle"), text(m, 174, 32, han, "#fff" if on else "#18201C", 500, "middle"),
              text(m, 201, 15, vi, soft, 400, "middle")]
    x += w + 4
BANNER = svg(1280, 400, f'''<title>PinViet: bộ gõ tiếng Trung mã nguồn mở cho người Việt. Một dự án của ceestudio.app</title>
<defs><linearGradient id="b" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#0E7A59"/><stop offset="1" stop-color="#06382D"/></linearGradient></defs>
<rect width="1280" height="400" rx="28" fill="url(#b)"/>
<g opacity=".06">{glyph(560, -90, 620, "#fff", 7)}</g>
<g font-family="{FONT}">
{glyph(66, 74, 92, "#fff")}<rect x="166" y="82" width="9" height="76" rx="4.5" fill="{GOLD}"/>
{text(198, 146, 72, "PinViet", weight=700)}
{text(68, 222, 28, "Gõ tiếng Trung, hiểu bằng tiếng Việt", weight=600)}
{text(68, 260, 20, "Bộ gõ mã nguồn mở cho macOS, Windows, Android, iPhone", "#CFE9DF")}
<a href="https://ceestudio.app/vi/pinviet/"><rect x="68" y="300" width="252" height="44" rx="22" fill="{GOLD}"/>
{text(194, 329, 19, "ceestudio.app/pinviet", "#06382D", 700, "middle")}</a>
<rect x="662" y="100" width="540" height="164" rx="28" fill="#fff"/>
{"".join(panel)}
{text(686, 246, 17, "我 đại từ + 想 trợ động từ + 喝 động từ", "#18201C", 700)}
{text(674, 322, 34, "我想喝", weight=500)}<rect x="674" y="332" width="102" height="2.5" fill="#fff"/><rect x="782" y="292" width="4" height="38" rx="2" fill="{GOLD}"/>
</g>''')
write("assets/banner.svg", BANNER)


def png(src, out, size=None, w=None):
    subprocess.run(["rsvg-convert", src, "-w", str(size or w), "-o", out], check=True)


with tempfile.TemporaryDirectory() as tmp:
    setdir = f"{tmp}/PinViet.iconset"
    os.mkdir(setdir)
    for n in (16, 32, 128, 256, 512):
        png("assets/icon.svg", f"{setdir}/icon_{n}x{n}.png", n)
        png("assets/icon.svg", f"{setdir}/icon_{n}x{n}@2x.png", 2 * n)
    subprocess.run(["iconutil", "-c", "icns", setdir, "-o", "apps/macos/Resources/PinViet.icns"], check=True)
    sizes = []
    for n in (16, 24, 32, 48, 256):
        png("assets/icon.svg", f"{tmp}/{n}.png", n)
        sizes.append(f"{tmp}/{n}.png")
    subprocess.run(["magick", *sizes, "apps/windows/pinviet.ico"], check=True)
subprocess.run(["rsvg-convert", "-f", "pdf", "assets/menu.svg", "-o", "apps/macos/Resources/menu.pdf"], check=True)
png("assets/banner.svg", "assets/social.png", w=1280)
# iOS không nhận icon có nền trong suốt.
ios = "apps/ios/App/Assets.xcassets/AppIcon.appiconset"
png("assets/icon-full.svg", f"{ios}/icon.png", 1024)
subprocess.run(["magick", f"{ios}/icon.png", "-alpha", "off", f"{ios}/icon.png"], check=True)
info = {"info": {"author": "xcode", "version": 1}}
write(f"{ios}/Contents.json", json.dumps({"images": [{"filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}], **info}, indent=2) + "\n")
write("apps/ios/App/Assets.xcassets/Contents.json", json.dumps(info, indent=2) + "\n")

A = 'xmlns:android="http://schemas.android.com/apk/res/android"'
paths = "\n".join(f'        <path android:pathData="{d}" android:strokeColor="#FFFFFF" android:strokeWidth="8.5" android:strokeLineCap="round" android:strokeLineJoin="round"/>' for d in STROKES)
write("apps/android/res/drawable/ic_foreground.xml", f'''<vector {A} android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <group android:translateX="26" android:translateY="31" android:scaleX="0.46" android:scaleY="0.46">
{paths}
    </group>
    <path android:fillColor="{GOLD}" android:pathData="M76 37a2.2 2.2 0 0 1 4.4 0v34a2.2 2.2 0 0 1 -4.4 0z"/>
</vector>
''')
write("apps/android/res/drawable/ic_background.xml", f'''<shape {A}><gradient android:startColor="{GREEN}" android:endColor="{DEEP}" android:angle="315"/></shape>
''')
write("apps/android/res/mipmap-anydpi-v26/ic_launcher.xml", f'''<adaptive-icon {A}>
    <background android:drawable="@drawable/ic_background"/>
    <foreground android:drawable="@drawable/ic_foreground"/>
    <monochrome android:drawable="@drawable/ic_foreground"/>
</adaptive-icon>
''')
