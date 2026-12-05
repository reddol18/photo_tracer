# 그래픽 이미지 1024x500: "AI 사진 검색" 고급폰 / 보통 폰 / 보통 폰 + 추억먹는하마 비교 그림
# 쓰기: python make_feature.py <출력.png> <아이콘 512.png>
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

S = 2
W, H = 1024 * S, 500 * S
OUT, ICON = sys.argv[1], sys.argv[2]
FONT = r"C:\Windows\Fonts\NotoSansKR-VF.ttf"

INK = (36, 28, 72)
SUB = (96, 86, 130)
PURPLE = (108, 79, 216)
GREEN = (34, 170, 110)
RED = (226, 76, 76)


def font(size, weight):
    f = ImageFont.truetype(FONT, int(size * S))
    f.set_variation_by_axes([weight])
    return f


def P(*v):
    return [int(x * S) for x in v]


# ── 바탕: 연보라 → 복숭아 (아이콘의 색과 맞춤)
bg = Image.new("RGB", (W, H))
a, b = (238, 233, 252), (255, 240, 230)
for x in range(W):
    t = x / (W - 1)
    col = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
    ImageDraw.Draw(bg).line([(x, 0), (x, H)], fill=col)
img = bg.convert("RGBA")


def shadow(box, radius, blur=14, alpha=60, dy=8):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    x0, y0, x1, y1 = box
    ImageDraw.Draw(layer).rounded_rectangle([x0, y0 + dy * S, x1, y1 + dy * S], radius=radius, fill=(60, 40, 120, alpha))
    return layer.filter(ImageFilter.GaussianBlur(blur * S))


# ── 바다 사진 한 장: 하늘·해·바다·물결·모래·노는 아이
def beach(w, h, variant):
    t = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(t)
    skies = [((190, 226, 248), (232, 245, 252)), ((255, 214, 190), (255, 238, 222)), ((176, 214, 246), (222, 238, 252)), ((206, 222, 250), (240, 244, 255))]
    s0, s1 = skies[variant % 4]
    for y in range(h):
        k = y / h
        d.line([(0, y), (w, y)], fill=tuple(int(s0[i] + (s1[i] - s0[i]) * k) for i in range(3)))
    sea_y, sand_y = int(h * 0.42), int(h * 0.70)
    sr = int(h * 0.09)
    sx = int(w * (0.74 if variant % 2 == 0 else 0.26))
    d.ellipse([sx - sr, int(h * 0.2) - sr, sx + sr, int(h * 0.2) + sr], fill=(255, 238, 170))
    d.rectangle([0, sea_y, w, sand_y], fill=(64, 156, 214))
    for i in range(3):
        y = sea_y + int((sand_y - sea_y) * (0.28 + i * 0.25))
        for x in range(0, w, max(4, w // 6)):
            d.arc([x, y - 3 * S, x + w // 6, y + 3 * S], 200, 340, fill=(200, 232, 250), width=max(1, S))
    d.rectangle([0, sand_y, w, h], fill=(244, 222, 176))
    # 아이: 머리·몸·팔 (물가에서 노는 모습)
    cx = int(w * (0.38 if variant % 2 == 0 else 0.62))
    base = sand_y + int(h * 0.04)
    hr = int(h * 0.07)
    body = [(255, 120, 110), (255, 196, 60), (120, 200, 120), (250, 140, 190)][variant % 4]
    d.rounded_rectangle([cx - hr, base - int(hr * 2.6), cx + hr, base], radius=hr // 2, fill=body)
    d.line([cx - hr, base - int(hr * 2.1), cx - int(hr * 2.0), base - int(hr * 3.0)], fill=(242, 196, 160), width=max(2, hr // 2))
    d.line([cx + hr, base - int(hr * 2.1), cx + int(hr * 2.0), base - int(hr * 3.0)], fill=(242, 196, 160), width=max(2, hr // 2))
    d.ellipse([cx - hr, base - int(hr * 4.4), cx + hr, base - int(hr * 2.4)], fill=(242, 196, 160))
    # 모래 위 양동이
    bx = int(w * (0.72 if variant % 2 == 0 else 0.22))
    d.polygon([(bx - hr, base - hr), (bx + hr, base - hr), (bx + int(hr * 0.7), base + int(hr * 0.4)), (bx - int(hr * 0.7), base + int(hr * 0.4))], fill=(255, 150, 60))
    return t


def rounded(im, r):
    m = Image.new("L", im.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, im.width - 1, im.height - 1], radius=r, fill=255)
    im.putalpha(m)
    return im


def badge(d, cx, cy, ok):
    r = 15 * S
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=GREEN if ok else RED, outline=(255, 255, 255), width=3 * S)
    w = 3 * S
    if ok:
        d.line([(cx - 7 * S, cy), (cx - 2 * S, cy + 5 * S), (cx + 7 * S, cy - 5 * S)], fill="white", width=w, joint="curve")
    else:
        d.line([(cx - 6 * S, cy - 6 * S), (cx + 6 * S, cy + 6 * S)], fill="white", width=w)
        d.line([(cx - 6 * S, cy + 6 * S), (cx + 6 * S, cy - 6 * S)], fill="white", width=w)


PW, PH = 128, 232  # 폰 크기(1배 기준)


def phone(x, y, found, seed):
    global img
    box = P(x, y, x + PW, y + PH)
    img = Image.alpha_composite(img, shadow(box, 20 * S))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(box, radius=20 * S, fill=(40, 34, 64))
    sx0, sy0, sx1, sy1 = P(x + 6, y + 6, x + PW - 6, y + PH - 6)
    d.rounded_rectangle([sx0, sy0, sx1, sy1], radius=15 * S, fill=(250, 250, 253))
    # 검색창
    qb = P(x + 13, y + 20, x + PW - 13, y + 42)
    d.rounded_rectangle(qb, radius=11 * S, fill=(255, 255, 255), outline=(214, 210, 230), width=S)
    gx, gy = qb[0] + 11 * S, (qb[1] + qb[3]) // 2
    d.ellipse([gx - 4 * S, gy - 4 * S, gx + 3 * S, gy + 3 * S], outline=SUB, width=max(1, int(1.5 * S)))
    d.line([gx + 2 * S, gy + 2 * S, gx + 5 * S, gy + 5 * S], fill=SUB, width=max(1, int(1.5 * S)))
    d.text((gx + 9 * S, gy), "바다에서 노는 아이", font=font(8.2, 500), fill=INK, anchor="lm")
    if found:
        tw = (PW - 26 - 6) // 2
        for i in range(4):
            cx = x + 13 + (i % 2) * (tw + 6)
            cy = y + 52 + (i // 2) * (tw + 6)
            t = rounded(beach(tw * S, tw * S, seed + i), 7 * S)
            img.alpha_composite(t, (cx * S, cy * S))
        d = ImageDraw.Draw(img)
        for i in range(2):
            ly = y + 52 + 2 * (tw + 6) + 2 + i * 12
            d.rounded_rectangle(P(x + 13, ly, x + 13 + (70 if i == 0 else 46), ly + 6), radius=3 * S, fill=(226, 222, 238))
    else:
        cx, cy = x + PW / 2, y + PH / 2 + 4
        r = 17
        d.ellipse(P(cx - r, cy - r - 6, cx + r, cy + r - 6), outline=(196, 190, 214), width=3 * S)
        d.line(P(cx + r * 0.7, cy + r * 0.7 - 6, cx + r * 1.4, cy + r * 1.4 - 6), fill=(196, 190, 214), width=4 * S)
        d.text(P(cx, cy + 36), "찾은 사진 없음", font=font(9.5, 500), fill=(150, 144, 172), anchor="mm")
    return d


# ── 왼쪽: 아이콘과 문구
icon = Image.open(ICON).convert("RGBA").resize((76 * S, 76 * S), Image.LANCZOS)
icon = rounded(icon, 18 * S)
ix, iy = 52, 92
img = Image.alpha_composite(img, shadow(P(ix, iy, ix + 76, iy + 76), 18 * S, blur=10, alpha=70, dy=6))
img.alpha_composite(icon, (ix * S, iy * S))
d = ImageDraw.Draw(img)
d.text(P(ix, iy + 104), "폰에서 AI 사진 검색이 안되나요?", font=font(25, 600), fill=SUB)
d.text(P(ix - 2, iy + 146), "추억먹는하마가 있으면", font=font(39, 800), fill=INK)
d.text(P(ix - 2, iy + 200), "가능해요.", font=font(39, 800), fill=PURPLE)

# ── 오른쪽: 세 폰 비교
py = 112
cols = [(500, True, 0, "최신 고급폰"), (648, False, 0, "보통 폰"), (856, True, 4, "보통 폰 + 하마")]
for x, found, seed, label in cols:
    d = phone(x, py, found, seed)
for x, found, seed, label in cols:
    d = ImageDraw.Draw(img)
    badge(d, (x + PW - 4) * S, (py + 4) * S, found)
    d.text(P(x + PW / 2, py + PH + 24), label, font=font(15.5, 700), fill=INK, anchor="mm")
    d.text(P(x + PW / 2, py + PH + 45), "AI 사진 검색 " + ("돼요" if found else "안 돼요"), font=font(11.5, 500),
           fill=GREEN if found else RED, anchor="mm")

# 보통 폰 → 하마 → 보통 폰 + 하마
ax0, ax1, ay = 648 + PW + 10, 856 - 12, py + PH / 2
d = ImageDraw.Draw(img)
d.line(P(ax0, ay, ax1 - 6, ay), fill=PURPLE, width=3 * S)
d.polygon(P(ax1, ay, ax1 - 11, ay - 7, ax1 - 11, ay + 7), fill=PURPLE)
mini = rounded(Image.open(ICON).convert("RGBA").resize((40 * S, 40 * S), Image.LANCZOS), 10 * S)
mx = int((ax0 + ax1) / 2 - 20)
my = int(ay - 52)
ring = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ImageDraw.Draw(ring).rounded_rectangle(P(mx - 3, my - 3, mx + 43, my + 43), radius=13 * S, fill=(255, 255, 255))
img = Image.alpha_composite(img, shadow(P(mx - 3, my - 3, mx + 43, my + 43), 13 * S, blur=8, alpha=60, dy=4))
img = Image.alpha_composite(img, ring)
img.alpha_composite(mini, (mx * S, my * S))
d = ImageDraw.Draw(img)
d.text(P((ax0 + ax1) / 2, ay + 17), "설치", font=font(11, 700), fill=PURPLE, anchor="mm")

out = img.resize((1024, 500), Image.LANCZOS).convert("RGB")
out.save(OUT, "PNG")
print(out.size, out.mode)
