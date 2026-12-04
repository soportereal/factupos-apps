#!/usr/bin/env python3
"""
FactuPOS Wi-Fi — ícono de la app (3-dic-2026). Hasta la 1.1.5 usaba el MISMO archivo que FactuPOS GPS (salía el pin y
«GPS»). Mismo estilo que GPS: fondo oscuro con puntos, el cubo verde de la casa, la figura con su brillo y el nombre.
Uso: python3 -I icono/hacer_icono.py   → escribe app/src/main/res/mipmap-*/ic_launcher_fg.png (432 px = 108 dp @4x)
"""
import re, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

AQUI = os.path.dirname(os.path.abspath(__file__))
GPS = os.path.join(AQUI, '../../factupos-gps-android/app/src/main/res/mipmap-xxxhdpi/ic_launcher_fg.png')
BI_CSS = '/var/www/soportereal.com/lib/bootstrap-icons/bootstrap-icons.min.css'
BI_FONT = '/var/www/soportereal.com/lib/bootstrap-icons/fonts/bootstrap-icons.woff'
LETRA = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
FIGURA, COLOR, NOMBRE = 'wifi', (167, 139, 250), 'WI-FI'
W = 432

css = open(BI_CSS, encoding='utf-8').read()
glifo = chr(int(re.search(r'\.bi-' + FIGURA + r'::?before\{content:"\\([0-9a-f]+)"', css).group(1), 16))
b = Image.open(GPS).convert('RGBA')

im = Image.new('RGBA', (W, W)); d = ImageDraw.Draw(im)
for y in range(W): d.line([(0, y), (W, y)], fill=b.getpixel((3, y)))          # el degradado del fondo de GPS
for y in range(7, W, 15):
    for x in range(7, W, 15):
        r, g, bb, _ = im.getpixel((x, y)); d.ellipse((x - 1, y - 1, x + 1, y + 1), fill=(min(255, r + 22), min(255, g + 22), min(255, bb + 22), 255))
glow = Image.new('RGBA', (W, W), (0, 0, 0, 0)); ImageDraw.Draw(glow).ellipse((70, 90, 362, 320), fill=COLOR + (80,))
im = Image.alpha_composite(im, glow.filter(ImageFilter.GaussianBlur(50)))
cubo = b.crop((80, 80, 160, 160)); m = Image.new('L', cubo.size)                # el cubo verde, en el mismo lugar que en GPS
for y in range(cubo.height):
    for x in range(cubo.width):
        r, g, bb, _ = cubo.getpixel((x, y)); m.putpixel((x, y), max(0, min(255, (g - max(r, bb)) * 6)))
im.paste(cubo, (80, 80), m)
f = ImageFont.truetype(BI_FONT, 150)
mm = Image.new('L', (W, W)); dm = ImageDraw.Draw(mm); c = dm.textbbox((0, 0), glifo, font=f)
dm.text(((W - (c[2] - c[0])) / 2 - c[0], 205 - (c[3] - c[1]) / 2 - c[1]), glifo, font=f, fill=255)
sombra = Image.new('RGBA', (W, W), (0, 0, 0, 0)); sombra.paste((0, 0, 0, 150), (0, 8), mm)
im = Image.alpha_composite(im, sombra.filter(ImageFilter.GaussianBlur(8)))
grad = Image.new('RGBA', (W, W)); gd = ImageDraw.Draw(grad)
for y in range(W):
    k = max(0.0, min(1.0, (y - 130) / 150))
    gd.line([(0, y), (W, y)], fill=tuple(int(v + (255 - v) * (1 - k) * .45) for v in COLOR) + (255,))
fig = Image.new('RGBA', (W, W), (0, 0, 0, 0)); fig.paste(grad, (0, 0), mm)
im = Image.alpha_composite(im, fig)
d = ImageDraw.Draw(im); lf = ImageFont.truetype(LETRA, 30); tw = d.textlength(NOMBRE, font=lf)
d.text(((W - tw) / 2 + 2, 287), NOMBRE, font=lf, fill=(0, 0, 0, 170)); d.text(((W - tw) / 2, 284), NOMBRE, font=lf, fill=(242, 242, 246, 255))
im = im.convert('RGB')
for carpeta, t in (('mdpi', 108), ('hdpi', 162), ('xhdpi', 216), ('xxhdpi', 324), ('xxxhdpi', 432)):
    im.resize((t, t), Image.LANCZOS).save(os.path.join(AQUI, f'../app/src/main/res/mipmap-{carpeta}/ic_launcher_fg.png'), optimize=True)
print('OK ícono Wi-Fi')
