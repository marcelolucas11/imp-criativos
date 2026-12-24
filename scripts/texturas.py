#!/usr/bin/env python3
"""1.0.0-beta.34: gera as texturas do Editor de vídeo (Resources/Textures). Tudo é desenhado aqui, sem imagem de terceiros.

Cada textura é preto ou branco com transparência: por cima do vídeo ou das letras, escurece e clareia sem trocar a cor.
Uso: pip install numpy pillow && python3 scripts/texturas.py
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "Textures")
rng = np.random.default_rng(34)


def smooth(h, w, sx, sy):
    """Ruído suave que emenda nas bordas (filtro na frequência), entre -1 e 1."""
    fy, fx = np.fft.fftfreq(h)[:, None], np.fft.fftfreq(w)[None, :]
    k = np.exp(-2 * np.pi ** 2 * ((fx * sx) ** 2 + (fy * sy) ** 2))
    a = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((h, w))) * k))
    return np.clip(a / (a.std() * 2.5), -1, 1)


def save(name, v, levels=32):
    """v entre -1 (preto) e 1 (branco); a força vai para a transparência."""
    v = np.clip(v, -1, 1)
    alpha = np.round(np.abs(v) * levels) / levels * 255
    out = np.zeros(v.shape + (2,), np.uint8)
    out[..., 0] = np.where(v > 0, 255, 0)
    out[..., 1] = alpha.astype(np.uint8)
    out[..., 0][out[..., 1] == 0] = 0
    path = os.path.join(OUT, name + ".png")
    Image.fromarray(out, "LA").save(path, optimize=True)
    print(name, v.shape[::-1], os.path.getsize(path) // 1024, "KB")


# poeira e riscos de filme: maior que a tela, para o FFmpeg passear por ela
W, H = 1440, 2160
light, dark = Image.new("L", (W, H)), Image.new("L", (W, H))
dl, dd = ImageDraw.Draw(light), ImageDraw.Draw(dark)
for _ in range(210):
    x, y, r = rng.integers(0, W), rng.integers(0, H), float(rng.choice([1.5, 2, 3, 4, 6], p=[.35, .3, .2, .1, .05]))
    d = dl if rng.random() < .6 else dd
    d.ellipse((x - r, y - r * rng.uniform(.6, 1.4), x + r, y + r), fill=int(rng.integers(150, 256)))
for _ in range(26):  # fiapos
    x, y, a = rng.integers(0, W), rng.integers(0, H), rng.uniform(0, 6.28)
    pts = [(x, y)]
    for _ in range(14):
        a += rng.normal(0, .45)
        pts.append((pts[-1][0] + np.cos(a) * 7, pts[-1][1] + np.sin(a) * 7))
    (dl if rng.random() < .6 else dd).line([tuple(map(float, p)) for p in pts], fill=int(rng.integers(150, 230)), width=2)
for _ in range(9):  # riscos verticais
    x, y0, n = float(rng.integers(0, W)), rng.integers(-300, H - 300), rng.integers(500, 1500)
    pts = [(x + np.sin(i / 160) * 2, float(y0 + i)) for i in range(0, int(n), 20)]
    dl.line(pts, fill=int(rng.integers(90, 170)), width=int(rng.integers(1, 3)))
blur = ImageFilter.GaussianBlur(.7)
save("filme-poeira", np.asarray(light.filter(blur), float) / 255 - np.asarray(dark.filter(blur), float) / 255)

# papel: manchas largas, fibras e grão
h, w = 960, 540
paper = smooth(h, w, 60, 60) * .35 + smooth(h, w, 7, 1.2) * .35 + smooth(h, w, 1.2, 7) * .35 + smooth(h, w, 1, 1) * .45
save("filme-papel", paper * .9, 12)

# letras: 1024×256, emendando na horizontal; a altura é a da linha de texto
h, w = 256, 1024
y = np.linspace(0, 1, h)[:, None]
band = np.interp(y, [0, .18, .42, .50, .54, .74, 1], [-.10, .35, .05, -.75, -.45, .25, -.55])
save("letra-metal", band + smooth(h, w, 70, .7) * .28)
save("letra-papel", smooth(h, w, 30, 30) * .35 + smooth(h, w, 9, 1.5) * .45 + smooth(h, w, 1.5, 9) * .45 + smooth(h, w, 1.2, 1.2) * .5, 16)
glit = smooth(h, w, 2.2, 2.2) * .8
stars = Image.new("L", (w, h))
ds = ImageDraw.Draw(stars)
for _ in range(150):
    x, yy, r = rng.integers(16, w - 16), rng.integers(0, h), rng.uniform(4, 13)
    ds.polygon([(x - r, yy), (x - r * .16, yy - r * .16), (x, yy - r), (x + r * .16, yy - r * .16), (x + r, yy), (x + r * .16, yy + r * .16), (x, yy + r), (x - r * .16, yy + r * .16)], fill=255)
save("letra-brilho", np.where(np.asarray(stars) > 0, 1.0, glit - .12))
