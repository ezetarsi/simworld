"""Generador del arte de Simworld (estilo "Frontera Ocre").

Pixel art de 32 px por celda, contorno oscuro de color, luz desde arriba a la
izquierda y una paleta corta y cálida. Todo sale de este script, así el estilo
queda coherente y se puede rehacer cambiando una constante.

Uso:  python tools/gen_art.py      (escribe en assets/art)
"""
from __future__ import annotations

import math
import os
import random

from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "art")

# --- Paleta "Frontera Ocre" ---------------------------------------------------
def hx(s: str, a: int = 255):
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16), a)

P = {
    "ink": hx("241c1c"), "ink2": hx("3b2f2f"),
    "bark0": hx("4a3426"), "bark1": hx("6b4a32"), "bark2": hx("8c6440"),
    "wood0": hx("7a5230"), "wood1": hx("a0703c"), "wood2": hx("c89a5a"), "wood3": hx("e6c98f"),
    "leaf0": hx("23402c"), "leaf1": hx("2f5a33"), "leaf2": hx("44793a"), "leaf3": hx("6a9a45"), "leaf4": hx("9cc05a"),
    "teal0": hx("1f3d44"), "teal1": hx("2f6166"), "teal2": hx("4f9a8a"), "teal3": hx("86c9ae"),
    "grass0": hx("4a6633"), "grass1": hx("587a3f"), "grass2": hx("688a48"), "grass3": hx("80a058"), "grass4": hx("a3bb6c"),
    "soil0": hx("3e2c20"), "soil1": hx("54402e"), "soil2": hx("6a5038"), "soil3": hx("826446"),
    "sand0": hx("a88a5c"), "sand1": hx("c2a676"), "sand2": hx("d6bf8c"), "sand3": hx("e8d6a8"),
    "water0": hx("1d3550"), "water1": hx("27486a"), "water2": hx("335c84"), "water3": hx("5b8fb0"), "water4": hx("9cc6d6"),
    "rock0": hx("3e3a3a"), "rock1": hx("57524e"), "rock2": hx("77706a"), "rock3": hx("a39a8e"), "rock4": hx("c9bfae"),
    "slate0": hx("34333a"), "slate1": hx("4a4950"), "slate2": hx("626068"), "slate3": hx("7e7a7e"), "slate4": hx("9a948f"),
    "rust": hx("b5532e"), "orange": hx("e08a3c"), "gold": hx("f0c05a"), "red": hx("a8323a"), "red2": hx("d0503e"),
    "cream": hx("f2e6c9"), "violet": hx("7a5c8f"), "blue": hx("4f7fae"),
    "clear": (0, 0, 0, 0),
}

# Valores de gris para capas que se tiñen en el juego (modulate).
L, M, D, O = (255, 255, 255, 255), (206, 206, 206, 255), (150, 150, 150, 255), (72, 66, 70, 255)


def new(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def put(img, x, y, c):
    if 0 <= x < img.width and 0 <= y < img.height:
        img.putpixel((int(x), int(y)), c)


def get(img, x, y):
    if 0 <= x < img.width and 0 <= y < img.height:
        return img.getpixel((int(x), int(y)))
    return (0, 0, 0, 0)


def rect(img, x0, y0, x1, y1, c):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(img, x, y, c)


def disc(img, cx, cy, r, c, ry=None):
    ry = r if ry is None else ry
    for y in range(int(cy - ry - 1), int(cy + ry + 2)):
        for x in range(int(cx - r - 1), int(cx + r + 2)):
            if ((x + 0.5 - cx) / r) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                put(img, x, y, c)


def mask_of(img):
    return {(x, y) for y in range(img.height) for x in range(img.width) if img.getpixel((x, y))[3] > 0}


def shade(cells, light, mid, dark, img, ox=0, oy=0):
    """Pinta un conjunto de celdas con sombreado automático: borde de arriba/izquierda
    claro, de abajo/derecha oscuro."""
    for (x, y) in cells:
        up = (x, y - 1) in cells
        left = (x - 1, y) in cells
        down = (x, y + 1) in cells
        right = (x + 1, y) in cells
        c = mid
        if not up or not left:
            c = light
        if not down or not right:
            c = dark
        put(img, x + ox, y + oy, c)


def outline(img, color=None):
    """Contorno exterior de 1 px alrededor de todo lo opaco."""
    color = color or P["ink"]
    m = mask_of(img)
    for (x, y) in list(m):
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if n not in m:
                put(img, n[0], n[1], color)


def cells_rect(x0, y0, x1, y1):
    return {(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)}


def cells_disc(cx, cy, r, ry=None):
    ry = r if ry is None else ry
    out = set()
    for y in range(int(cy - ry - 1), int(cy + ry + 2)):
        for x in range(int(cx - r - 1), int(cx + r + 2)):
            if ((x + 0.5 - cx) / r) ** 2 + ((y + 0.5 - cy) / ry) ** 2 <= 1.0:
                out.add((x, y))
    return out


def paste(dst, src, x, y):
    dst.alpha_composite(src, (x, y))


# --- Ruido con bordes que repiten (para texturas de terreno) ------------------
def value_noise(size, cells, seed):
    rnd = random.Random(seed)
    grid = [[rnd.random() for _ in range(cells)] for _ in range(cells)]
    out = [[0.0] * size for _ in range(size)]
    for y in range(size):
        for x in range(size):
            gx, gy = x / size * cells, y / size * cells
            x0, y0 = int(gx), int(gy)
            fx, fy = gx - x0, gy - y0
            fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
            a = grid[y0 % cells][x0 % cells]
            b = grid[y0 % cells][(x0 + 1) % cells]
            c = grid[(y0 + 1) % cells][x0 % cells]
            d = grid[(y0 + 1) % cells][(x0 + 1) % cells]
            out[y][x] = (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
    return out


def fbm(size, seed):
    a = value_noise(size, 4, seed)
    b = value_noise(size, 8, seed + 1)
    c = value_noise(size, 16, seed + 2)
    return [[a[y][x] * 0.55 + b[y][x] * 0.3 + c[y][x] * 0.15 for x in range(size)] for y in range(size)]


def ramp(v, cols, cuts):
    for i, t in enumerate(cuts):
        if v < t:
            return cols[i]
    return cols[-1]


T = 64  # cada textura de terreno cubre 2x2 celdas y repite


def tex_grass(seed=11):
    img = new(T, T)
    n = fbm(T, seed)
    rnd = random.Random(seed)
    cols = [P["grass0"], P["grass1"], P["grass2"], P["grass3"]]
    for y in range(T):
        for x in range(T):
            put(img, x, y, ramp(n[y][x], cols, [0.36, 0.5, 0.64]))
    for _ in range(70):  # matas de pasto: trazo claro con pie oscuro
        x, y = rnd.randrange(T), rnd.randrange(T)
        h = rnd.choice((2, 2, 3))
        for i in range(h):
            put(img, x, (y - i) % T, P["grass4"] if i == h - 1 else P["grass3"])
        put(img, x, (y + 1) % T, P["grass0"])
        if rnd.random() < 0.5:
            put(img, (x + 1) % T, (y - 1) % T, P["grass3"])
    for _ in range(6):  # florcitas
        x, y = rnd.randrange(T), rnd.randrange(T)
        c = rnd.choice((P["cream"], P["gold"], P["violet"]))
        put(img, x, y, c)
    return img


def tex_soil(seed=21):
    img = new(T, T)
    n = fbm(T, seed)
    rnd = random.Random(seed)
    cols = [P["soil0"], P["soil1"], P["soil2"], P["soil3"]]
    for y in range(T):
        for x in range(T):
            put(img, x, y, ramp(n[y][x], cols, [0.3, 0.5, 0.7]))
    for _ in range(40):  # terrones
        x, y = rnd.randrange(T), rnd.randrange(T)
        put(img, x, y, P["soil3"])
        put(img, (x + 1) % T, y, P["soil2"])
        put(img, x, (y + 1) % T, P["soil0"])
        put(img, (x + 1) % T, (y + 1) % T, P["soil0"])
    for _ in range(10):  # piedritas
        x, y = rnd.randrange(T), rnd.randrange(T)
        put(img, x, y, P["rock3"])
        put(img, x, (y + 1) % T, P["rock1"])
    return img


def tex_sand(seed=31):
    img = new(T, T)
    n = fbm(T, seed)
    rnd = random.Random(seed)
    for y in range(T):
        for x in range(T):
            v = n[y][x] + 0.12 * math.sin((x * 0.5 + y) * (2 * math.pi / 16) + n[y][x] * 4)
            put(img, x, y, ramp(v, [P["sand0"], P["sand1"], P["sand2"], P["sand3"]], [0.25, 0.5, 0.78]))
    for _ in range(25):
        x, y = rnd.randrange(T), rnd.randrange(T)
        put(img, x, y, P["sand0"])
    return img


def tex_water(seed=41):
    img = new(T, T)
    n = fbm(T, seed)
    for y in range(T):
        for x in range(T):
            put(img, x, y, ramp(n[y][x], [P["water0"], P["water1"], P["water2"]], [0.4, 0.62]))
    return img


def tex_rockfloor(seed=51):
    img = new(T, T)
    n = fbm(T, seed)
    rnd = random.Random(seed)
    for y in range(T):
        for x in range(T):
            put(img, x, y, ramp(n[y][x], [P["slate1"], P["slate2"], P["slate3"]], [0.3, 0.72]))
    for _ in range(6):  # grietas
        x, y = rnd.randrange(T), rnd.randrange(T)
        for _ in range(rnd.randint(5, 12)):
            put(img, x % T, y % T, P["slate0"])
            put(img, (x + 1) % T, (y + 1) % T, P["slate3"])
            x += rnd.choice((-1, 0, 1, 1))
            y += rnd.choice((0, 1, 1))
    return img


def build_terrain():
    sheet = new(T * 5, T)
    for i, f in enumerate((tex_grass, tex_soil, tex_sand, tex_water, tex_rockfloor)):
        paste(sheet, f(), i * T, 0)
    sheet.save(os.path.join(OUT, "terrain.png"))


# --- Flora y rocas (cuadros de 32x48, pie de la celda abajo) -------------------
FW, FH = 32, 48


def shadow(img, cx, cy, rx, ry, a=80):
    disc(img, cx, cy, rx, (20, 14, 18, a), ry)


def canopy(img, blobs, cols):
    """Copa hecha de varias bolas: sombreado por bola y brillos arriba a la izquierda."""
    layer = new(img.width, img.height)
    cells = set()
    for (cx, cy, r) in blobs:
        cells |= cells_disc(cx, cy, r)
    shade(cells, cols[2], cols[1], cols[0], layer)
    for (cx, cy, r) in blobs:  # brillo de cada bola
        for (x, y) in cells_disc(cx - r * 0.3, cy - r * 0.35, r * 0.45):
            if (x, y) in cells:
                put(layer, x, y, cols[2])
        for (x, y) in cells_disc(cx - r * 0.4, cy - r * 0.45, r * 0.2):
            if (x, y) in cells:
                put(layer, x, y, cols[3])
    outline(layer)
    img.alpha_composite(layer)


def trunk(img, x0, x1, y0, y1):
    layer = new(img.width, img.height)
    shade(cells_rect(x0, y0, x1, y1) | {(x0 - 1, y1), (x1 + 1, y1)}, P["bark2"], P["bark1"], P["bark0"], layer)
    outline(layer)
    img.alpha_composite(layer)


def tree_round(seed):
    img = new(FW, FH)
    shadow(img, 16, 44, 11, 3.2)
    trunk(img, 14, 17, 30, 44)
    rnd = random.Random(seed)
    blobs = [(16, 19, 11), (9, 23, 6.5), (23, 23, 6.5), (16, 11, 7)]
    blobs = [(x + rnd.uniform(-1, 1), y + rnd.uniform(-1, 1), r) for (x, y, r) in blobs]
    canopy(img, blobs, [P["leaf0"], P["leaf1"], P["leaf2"], P["leaf3"]])
    for _ in range(5):
        x, y = rnd.randint(8, 23), rnd.randint(9, 26)
        if get(img, x, y)[3] and get(img, x, y) != P["ink"]:
            put(img, x, y, P["leaf4"])
    return img


def tree_pine(seed):
    img = new(FW, FH)
    shadow(img, 16, 44, 9, 3)
    trunk(img, 15, 16, 36, 44)
    layer = new(FW, FH)
    cells = set()
    for i, (w, y0, y1) in enumerate([(12, 28, 38), (10, 19, 30), (7, 11, 21), (4, 4, 13)]):
        for y in range(y0, y1 + 1):
            half = int(w * (y - y0 + 1) / (y1 - y0 + 1)) + 1
            for x in range(16 - half, 16 + half):
                cells.add((x, y))
    shade(cells, P["leaf2"], P["leaf1"], P["leaf0"], layer)
    for (x, y) in cells:
        if (x + y) % 5 == 0 and x < 16 and (x, y - 1) in cells:
            put(layer, x, y, P["leaf3"])
    outline(layer)
    img.alpha_composite(layer)
    return img


def tree_alien(seed):
    img = new(FW, FH)
    shadow(img, 16, 44, 10, 3)
    trunk(img, 15, 16, 26, 44)
    put(img, 13, 33, P["bark1"]); put(img, 14, 32, P["bark1"])
    blobs = [(16, 16, 10), (10, 22, 5), (22, 21, 5.5)]
    canopy(img, blobs, [P["teal0"], P["teal1"], P["teal2"], P["teal3"]])
    rnd = random.Random(seed)
    for _ in range(7):  # frutos que brillan
        x, y = rnd.randint(8, 24), rnd.randint(9, 25)
        if get(img, x, y)[3] and get(img, x, y) != P["ink"]:
            put(img, x, y, P["gold"])
    return img


def bush(seed, berries=True):
    img = new(FW, FH)
    shadow(img, 16, 43, 10, 2.6)
    blobs = [(16, 36, 8), (10, 39, 5), (22, 39, 5)]
    canopy(img, blobs, [P["leaf0"], P["leaf1"], P["leaf2"], P["leaf3"]])
    if berries:
        rnd = random.Random(seed)
        for _ in range(7):
            x, y = rnd.randint(9, 22), rnd.randint(31, 41)
            if get(img, x, y)[3] and get(img, x, y) != P["ink"]:
                put(img, x, y, P["red2"])
                put(img, x, y + 1, P["red"])
    return img


def boulder(seed):
    img = new(FW, FH)
    rnd = random.Random(seed)
    shadow(img, 16, 43, 13, 3.5)
    layer = new(FW, FH)
    cells = cells_disc(16, 36, 12, 9) | cells_disc(11 + rnd.uniform(-1, 1), 33, 7, 6)
    shade(cells, P["rock3"], P["rock2"], P["rock1"], layer)
    for (x, y) in cells_disc(12, 31, 4, 3):  # cara de arriba clara
        if (x, y) in cells:
            put(layer, x, y, P["rock4"])
    for _ in range(3):  # vetas
        x, y = rnd.randint(10, 22), rnd.randint(32, 40)
        for _ in range(4):
            if (x, y) in cells:
                put(layer, x, y, P["rock1"])
            x += 1; y += rnd.choice((0, 1))
    outline(layer)
    img.alpha_composite(layer)
    return img


def stump():
    img = new(FW, FH)
    shadow(img, 16, 43, 7, 2)
    trunk(img, 13, 18, 36, 42)
    rect(img, 13, 36, 18, 37, P["wood2"])
    put(img, 15, 36, P["wood1"]); put(img, 16, 37, P["wood1"])
    return img


def build_flora():
    frames = [tree_round(1), tree_round(7), tree_pine(3), tree_alien(5), bush(2), bush(9), boulder(4), boulder(8), stump()]
    sheet = new(FW * len(frames), FH)
    for i, f in enumerate(frames):
        paste(sheet, f, i * FW, 0)
    sheet.save(os.path.join(OUT, "flora.png"))


# --- Construcciones (32x32) ----------------------------------------------------
def wall_tile(mask, stone):
    """mask: bits N=1, E=2, S=4, W=8 (vecinos que también son pared)."""
    img = new(32, 32)
    n, e, s, w = mask & 1, mask & 2, mask & 4, mask & 8
    top0, topl, topd = (P["slate3"], P["slate4"], P["slate1"]) if stone else (P["wood1"], P["wood2"], P["wood0"])
    face0, facel, faced = (P["slate2"], P["slate3"], P["slate0"]) if stone else (P["wood0"], P["wood1"], P["bark1"])
    face_h = 0 if s else 11
    x0, x1 = (0 if w else 2), (31 if e else 29)
    y0 = 0 if n else 2
    ytop1 = 31 - face_h
    rect(img, x0, y0, x1, ytop1, top0)
    # vetas o juntas en la cara de arriba
    if stone:
        for y in range(y0, ytop1 + 1):
            for x in range(x0, x1 + 1):
                row = y // 6
                if y % 6 == 0 or (x + (row % 2) * 6) % 12 == 0:
                    put(img, x, y, topd)
                elif (y % 6 == 1) or ((x + (row % 2) * 6) % 12 == 1):
                    put(img, x, y, topl)
    else:
        for y in range(y0, ytop1 + 1):
            for x in range(x0, x1 + 1):
                if y % 8 == 0:
                    put(img, x, y, topd)
                elif y % 8 == 1:
                    put(img, x, y, topl)
                elif (x * 7 + y // 8 * 13) % 23 == 0:
                    put(img, x, y, topd)
    if face_h:
        rect(img, x0, ytop1 + 1, x1, 31, face0)
        for y in range(ytop1 + 1, 32):
            for x in range(x0, x1 + 1):
                if stone:
                    row = (y - ytop1 - 1) // 4
                    if (y - ytop1 - 1) % 4 == 3 or (x + (row % 2) * 4) % 8 == 0:
                        put(img, x, y, faced)
                    elif (y - ytop1 - 1) % 4 == 0:
                        put(img, x, y, facel)
                else:
                    if x % 6 == 0:
                        put(img, x, y, faced)
                    elif x % 6 == 1:
                        put(img, x, y, facel)
        rect(img, x0, ytop1 + 1, x1, ytop1 + 1, P["ink2"])  # arista entre cara y tapa
        rect(img, x0, 31, x1, 31, P["ink"])
    # contornos donde no hay vecino
    if not n:
        rect(img, x0, y0, x1, y0, P["ink"])
        rect(img, x0, y0 + 1, x1, y0 + 1, topl)
    if not w:
        rect(img, x0, y0, x0, 31, P["ink"])
    if not e:
        rect(img, x1, y0, x1, 31, P["ink"])
    return img


def door_tile():
    img = new(32, 32)
    rect(img, 3, 2, 28, 31, P["bark0"])
    rect(img, 5, 4, 26, 31, P["wood1"])
    for x in range(5, 27):
        if x % 5 == 0:
            rect(img, x, 4, x, 31, P["wood0"])
    rect(img, 5, 10, 26, 11, P["bark1"])
    rect(img, 5, 23, 26, 24, P["bark1"])
    rect(img, 22, 16, 23, 17, P["gold"])
    outline_rect(img, 3, 2, 28, 31)
    return img


def outline_rect(img, x0, y0, x1, y1, c=None):
    c = c or P["ink"]
    rect(img, x0, y0, x1, y0, c); rect(img, x0, y1, x1, y1, c)
    rect(img, x0, y0, x0, y1, c); rect(img, x1, y0, x1, y1, c)


def bed_tile():
    img = new(32, 32)
    layer = new(32, 32)
    shade(cells_rect(5, 1, 26, 30), P["wood2"], P["wood1"], P["wood0"], layer)
    rect(layer, 7, 3, 24, 9, P["cream"])  # almohada
    rect(layer, 7, 8, 24, 9, P["sand2"])
    blanket = cells_rect(6, 11, 25, 29)
    shade(blanket, P["water4"], P["water3"], P["water2"], layer)
    for x in range(6, 26):
        put(layer, x, 11, P["cream"])
    for y in range(14, 29, 5):
        rect(layer, 7, y, 24, y, P["water2"])
    outline(layer)
    img.alpha_composite(layer)
    return img


def campfire_tile():
    img = new(32, 32)
    shadow(img, 16, 20, 12, 7, 60)
    for a in range(10):  # anillo de piedras
        ang = a / 10 * math.tau
        x, y = 16 + math.cos(ang) * 10, 19 + math.sin(ang) * 7
        layer = new(32, 32)
        shade(cells_disc(x, y, 2.6, 2.2), P["rock3"], P["rock2"], P["rock1"], layer)
        outline(layer)
        img.alpha_composite(layer)
    disc(img, 16, 19, 6.5, P["ink2"], 4.5)
    disc(img, 16, 19, 4.5, P["rust"], 3)  # brasas
    disc(img, 16, 19, 2.5, P["orange"], 1.6)
    layer = new(32, 32)  # leños cruzados
    for i in range(9):
        put(layer, 10 + i, 15 + i // 2, P["bark1"]); put(layer, 10 + i, 16 + i // 2, P["bark0"])
        put(layer, 22 - i, 15 + i // 2, P["bark2"]); put(layer, 22 - i, 16 + i // 2, P["bark1"])
    img.alpha_composite(layer)
    return img


def bench_tile():
    img = new(32, 32)
    layer = new(32, 32)
    shade(cells_rect(2, 8, 29, 22), P["wood2"], P["wood1"], P["wood0"], layer)
    rect(layer, 2, 23, 29, 27, P["wood0"])  # frente de la mesa
    rect(layer, 4, 27, 5, 30, P["bark0"]); rect(layer, 26, 27, 27, 30, P["bark0"])
    rect(layer, 5, 10, 14, 17, P["cream"])  # papeles
    for y in (12, 14, 16):
        rect(layer, 6, y, 12, y, P["rock2"])
    rect(layer, 17, 4, 25, 12, P["ink2"])  # pantallita
    rect(layer, 18, 5, 24, 10, P["teal1"])
    rect(layer, 19, 6, 21, 6, P["teal3"]); rect(layer, 19, 8, 23, 8, P["teal2"])
    rect(layer, 20, 13, 22, 13, P["rock1"])
    disc(layer, 25.5, 17.5, 2.5, P["teal3"])  # frasco
    put(layer, 25, 14, P["cream"]); put(layer, 25, 15, P["cream"])
    outline(layer)
    img.alpha_composite(layer)
    return img


def build_buildings():
    sheet = new(32 * 16, 32 * 3)
    for m in range(16):
        paste(sheet, wall_tile(m, False), m * 32, 0)
        paste(sheet, wall_tile(m, True), m * 32, 32)
    for i, f in enumerate((door_tile, bed_tile, campfire_tile, bench_tile)):
        paste(sheet, f(), i * 32, 64)
    sheet.save(os.path.join(OUT, "buildings.png"))


# --- Fuego (4 cuadros de 16x24) -----------------------------------------------
def build_fire():
    sheet = new(16 * 4, 24)
    for f in range(4):
        img = new(16, 24)
        rnd = random.Random(f * 3 + 1)
        for layer_cols, scale in ((P["red"], 1.0), (P["orange"], 0.72), (P["gold"], 0.45), (P["cream"], 0.22)):
            for y in range(24):
                t = y / 23.0
                width = scale * 7.0 * math.sin(t * math.pi * 0.95) * (0.65 + 0.35 * t)
                off = math.sin(y * 0.6 + f * 1.7) * 1.3 * (1 - t)
                for x in range(16):
                    if abs(x + 0.5 - 8 - off) < width:
                        put(img, x, y, layer_cols)
        for _ in range(3):
            put(img, rnd.randint(4, 11), rnd.randint(0, 6), P["gold"])
        sheet.alpha_composite(img, (f * 16, 0))
    sheet.save(os.path.join(OUT, "fire.png"))


# --- Partículas (8x8) -----------------------------------------------------------
def build_particles():
    names = ["leaf", "chip", "pebble", "spark", "smoke", "blood", "dust", "firefly"]
    sheet = new(8 * len(names), 8)
    imgs = []
    img = new(8, 8); rect(img, 2, 3, 5, 4, P["leaf2"]); put(img, 1, 4, P["leaf1"]); put(img, 6, 3, P["leaf3"]); put(img, 3, 3, P["leaf3"]); imgs.append(img)
    img = new(8, 8); rect(img, 2, 3, 5, 4, P["wood2"]); put(img, 5, 4, P["wood0"]); put(img, 2, 3, P["wood3"]); imgs.append(img)
    img = new(8, 8); rect(img, 3, 3, 4, 4, P["rock2"]); put(img, 3, 3, P["rock4"]); put(img, 4, 4, P["rock1"]); imgs.append(img)
    img = new(8, 8); put(img, 3, 3, P["gold"]); put(img, 4, 3, P["orange"]); put(img, 3, 4, P["orange"]); imgs.append(img)
    img = new(8, 8); disc(img, 4, 4, 3.4, (255, 255, 255, 140)); disc(img, 3.5, 3.5, 2, (255, 255, 255, 200)); imgs.append(img)
    img = new(8, 8); rect(img, 3, 3, 4, 4, P["red"]); put(img, 3, 3, P["red2"]); imgs.append(img)
    img = new(8, 8); disc(img, 4, 4, 2.5, (255, 255, 255, 170)); imgs.append(img)
    img = new(8, 8); disc(img, 4, 4, 2.6, (240, 230, 140, 90)); rect(img, 3, 3, 4, 4, (255, 250, 190, 255)); imgs.append(img)
    for i, im in enumerate(imgs):
        paste(sheet, im, i * 8, 0)
    sheet.save(os.path.join(OUT, "particles.png"))


# --- Personajes por capas -------------------------------------------------------
# Hojas de 4 cuadros (caminar) x 3 filas (abajo, arriba, de costado mirando a la derecha).
CW = 32
DIRS = ("down", "up", "side")


def pose(frame):
    """(levante pierna izq, levante pierna der, rebote del cuerpo, brazo izq, brazo der)."""
    return [(0, 0, 0, 0, 0), (1, 0, -1, 0, 1), (0, 0, 0, 0, 0), (0, 1, -1, 1, 0)][frame]


def side_pose(frame):
    """De costado: desplazamiento x de pierna delantera/trasera y del brazo."""
    return [(0, 0, 0, 0), (2, -2, -1, 2), (0, 0, 0, 0), (-2, 2, -1, -2)][frame]


HEAD_TOP = 3


def head_cells(d, bob):
    y0 = HEAD_TOP + bob
    if d == "side":
        c = cells_rect(11, y0 + 1, 21, y0 + 9) | cells_rect(12, y0, 20, y0 + 10)
        c.add((22, y0 + 6))  # nariz
        return c
    return cells_rect(10, y0 + 1, 21, y0 + 9) | cells_rect(11, y0, 20, y0 + 10)


def layer_body(d, f):
    """Piel: cabeza, cuello y manos (se tiñe con el tono de piel)."""
    img = new(CW, CW)
    ll, rl, bob, la, ra = pose(f)
    parts = []
    parts.append(head_cells(d, bob))
    parts.append(cells_rect(15, 14 + bob, 16, 14 + bob))
    if d == "side":
        fx, bx, sb, ax = side_pose(f)
        parts.append(cells_rect(15 + ax, 21 + sb, 16 + ax, 22 + sb))
    else:
        parts.append(cells_rect(8, 21 + bob + la, 9, 22 + bob + la))
        parts.append(cells_rect(22, 21 + bob + ra, 23, 22 + bob + ra))
    for c in parts:
        shade(c, L, M, D, img)
    if d == "down":  # orejas
        put(img, 9, HEAD_TOP + 6 + bob, M); put(img, 22, HEAD_TOP + 6 + bob, D)
    elif d == "side":
        put(img, 14, HEAD_TOP + 5 + bob, D); put(img, 14, HEAD_TOP + 6 + bob, D)
    outline(img, O)
    return img


def layer_face(d, f):
    img = new(CW, CW)
    bob = pose(f)[2] if d != "side" else side_pose(f)[2]
    y = HEAD_TOP + 6 + bob
    if d == "down":
        for x in (13, 18):
            put(img, x, y, P["ink"]); put(img, x, y + 1, P["ink"])
            put(img, x + 1, y, (255, 255, 255, 120))
        put(img, 15, y + 3, (150, 80, 70, 160)); put(img, 16, y + 3, (150, 80, 70, 160))
    elif d == "side":
        put(img, 19, y, P["ink"]); put(img, 19, y + 1, P["ink"])
        put(img, 20, y + 3, (150, 80, 70, 160))
    return img


def layer_shirt(d, f, sleeves=True):
    img = new(CW, CW)
    ll, rl, bob, la, ra = pose(f)
    if d == "side":
        fx, bx, sb, ax = side_pose(f)
        torso = cells_rect(12, 15 + sb, 19, 23 + sb) - {(12, 15 + sb), (19, 15 + sb)}
        shade(torso, L, M, D, img)
        arm = cells_rect(14 + ax, 16 + sb, 17 + ax, 20 + sb)
        if sleeves:
            shade(arm, M, M, D, img)
            rect(img, 14 + ax, 16 + sb, 14 + ax, 20 + sb, D)
    else:
        torso = cells_rect(11, 15 + bob, 20, 23 + bob) - {(11, 15 + bob), (20, 15 + bob)}
        shade(torso, L, M, D, img)
        if sleeves:
            shade(cells_rect(8, 16 + bob + la, 10, 20 + bob + la), L, M, D, img)
            shade(cells_rect(21, 16 + bob + ra, 23, 20 + bob + ra), L, M, D, img)
        if d == "down":  # cuello en V y botones
            put(img, 15, 15 + bob, D); put(img, 16, 15 + bob, D); put(img, 15, 16 + bob, D)
            put(img, 16, 18 + bob, D); put(img, 16, 20 + bob, D)
        rect(img, 11, 23 + bob, 20, 23 + bob, D)  # cinturón
    outline(img, O)
    return img


def layer_pants(d, f):
    img = new(CW, CW)
    ll, rl, bob, la, ra = pose(f)
    if d == "side":
        fx, bx, sb, ax = side_pose(f)
        back = cells_rect(14 + bx, 23, 17 + bx, 28)
        front = cells_rect(14 + fx, 23, 17 + fx, 28)
        shade(back, D, D, D, img)
        shade(front, L, M, D, img)
    else:
        shade(cells_rect(12, 23, 15, 28 - ll), L, M, D, img)
        shade(cells_rect(16, 23, 19, 28 - rl), L, M, D, img)
        rect(img, 16, 24, 16, 28 - rl, D)
    outline(img, O)
    return img


def layer_boots(d, f):
    img = new(CW, CW)
    ll, rl, bob, la, ra = pose(f)
    c0, c1, c2 = P["bark0"], P["bark1"], P["bark2"]
    if d == "side":
        fx, bx, sb, ax = side_pose(f)
        rect(img, 14 + bx, 28, 18 + bx, 30, c0)
        rect(img, 14 + fx, 28, 18 + fx, 30, c1); rect(img, 14 + fx, 28, 17 + fx, 28, c2)
    else:
        rect(img, 12, 28 - ll, 15, 30 - ll, c1); rect(img, 12, 28 - ll, 14, 28 - ll, c2)
        rect(img, 16, 28 - rl, 19, 30 - rl, c1); rect(img, 16, 28 - rl, 18, 28 - rl, c2)
    outline(img)
    return img


def layer_coat(d, f, kind):
    """Abrigo encima de la camisa: 'chaleco' o 'saco'."""
    img = new(CW, CW)
    ll, rl, bob, la, ra = pose(f)
    bottom = 23 if kind == "chaleco" else 26
    if d == "side":
        fx, bx, sb, ax = side_pose(f)
        body = cells_rect(11, 15 + sb, 19, bottom + sb) - {(11, 15 + sb), (19, 15 + sb)}
        shade(body, L, M, D, img)
        if kind == "saco":
            shade(cells_rect(14 + ax, 16 + sb, 17 + ax, 21 + sb), M, M, D, img)
    else:
        body = cells_rect(11, 15 + bob, 20, bottom + bob) - {(11, 15 + bob), (20, 15 + bob)}
        if d == "down":
            body -= cells_rect(14, 15 + bob, 17, bottom + bob)  # abierto adelante
        shade(body, L, M, D, img)
        if kind == "saco":
            shade(cells_rect(8, 16 + bob + la, 10, 21 + bob + la), L, M, D, img)
            shade(cells_rect(21, 16 + bob + ra, 23, 21 + bob + ra), L, M, D, img)
        if d == "down":
            put(img, 12, 19 + bob, D); put(img, 19, 19 + bob, D)  # bolsillos
    outline(img, O)
    return img


def hair_cells(d, style, bob):
    y0 = HEAD_TOP + bob
    c = set()
    if style == "pelado":
        return c
    if d == "up":
        top = cells_rect(10, y0, 21, y0 + 9) | cells_rect(11, y0 - 1, 20, y0 - 1)
        if style == "rapado":
            return cells_rect(11, y0, 20, y0 + 6)
        if style == "largo":
            return top | cells_rect(10, y0 + 9, 21, y0 + 14)
        if style == "rulos":
            return cells_disc(16, y0 + 4, 8, 7)
        if style == "rodete":
            return top | cells_disc(16, y0 - 1, 3)
        if style == "cresta":
            return cells_rect(14, y0 - 2, 17, y0 + 9)
        return top
    if d == "side":
        base = cells_rect(11, y0 - 1, 20, y0 + 2) | cells_rect(11, y0, 14, y0 + 7) | {(21, y0 + 1), (20, y0 + 3)}
        if style == "rapado":
            return cells_rect(12, y0, 20, y0 + 1) | cells_rect(12, y0, 13, y0 + 5)
        if style == "largo":
            return base | cells_rect(10, y0 + 2, 14, y0 + 14)
        if style == "rulos":
            return cells_disc(14, y0 + 3, 7.5, 6.5) - cells_rect(18, y0 + 5, 30, y0 + 20)
        if style == "rodete":
            return base | cells_disc(11, y0 + 1, 3)
        if style == "cresta":
            return cells_rect(12, y0 - 3, 19, y0 + 0)
        return base
    # de frente
    fringe = cells_rect(10, y0 - 1, 21, y0 + 2) | {(10, y0 + 3), (10, y0 + 4), (21, y0 + 3), (21, y0 + 4)}
    fringe -= {(10, y0 - 1), (21, y0 - 1)}
    if style == "rapado":
        return cells_rect(11, y0, 20, y0 + 1)
    if style == "largo":
        return fringe | cells_rect(9, y0 + 2, 10, y0 + 13) | cells_rect(21, y0 + 2, 22, y0 + 13)
    if style == "rulos":
        return (cells_disc(16, y0 + 3, 8.5, 6) - cells_rect(11, y0 + 3, 20, y0 + 12)) | cells_rect(11, y0 + 1, 20, y0 + 2)
    if style == "rodete":
        return fringe | cells_disc(16, y0 - 2, 3)
    if style == "cresta":
        return cells_rect(14, y0 - 3, 17, y0 + 1)
    return fringe | {(13, y0 + 3), (14, y0 + 3), (17, y0 + 3)}


HAIR_STYLES = ["corto", "largo", "rulos", "rodete", "cresta", "rapado", "pelado"]


def layer_hair(d, f, style):
    img = new(CW, CW)
    bob = pose(f)[2] if d != "side" else side_pose(f)[2]
    c = hair_cells(d, style, bob)
    if not c:
        return img
    shade(c, L, M, D, img)
    for (x, y) in c:  # mechones
        if (x * 3 + y) % 7 == 0 and (x, y + 1) in c:
            put(img, x, y, D)
    outline(img, O)
    return img


def layer_beard(d, f):
    img = new(CW, CW)
    bob = pose(f)[2] if d != "side" else side_pose(f)[2]
    y0 = HEAD_TOP + bob
    if d == "down":
        c = cells_rect(11, y0 + 8, 20, y0 + 10) | cells_rect(13, y0 + 11, 18, y0 + 11)
        c -= {(15, y0 + 9), (16, y0 + 9)}
    elif d == "side":
        c = cells_rect(16, y0 + 8, 21, y0 + 10) | {(15, y0 + 7), (16, y0 + 7)}
    else:
        return img
    shade(c, M, M, D, img)
    return img


def layer_hat(d, f, kind):
    img = new(CW, CW)
    bob = pose(f)[2] if d != "side" else side_pose(f)[2]
    y0 = HEAD_TOP + bob
    c = set()
    if kind == "gorra":
        if d == "side":
            c = cells_rect(11, y0 - 2, 20, y0 + 2) | cells_rect(20, y0 + 2, 24, y0 + 3)
        elif d == "up":
            c = cells_rect(10, y0 - 2, 21, y0 + 3)
        else:
            c = cells_rect(10, y0 - 2, 21, y0 + 1) | cells_rect(11, y0 + 2, 20, y0 + 3)
    elif kind == "sombrero":
        if d == "side":
            c = cells_rect(12, y0 - 4, 20, y0 + 0) | cells_rect(7, y0 + 1, 25, y0 + 2)
        else:
            c = cells_rect(12, y0 - 4, 19, y0 + 0) | cells_rect(6, y0 + 1, 25, y0 + 2)
    elif kind == "casco":
        if d == "side":
            c = cells_disc(16, y0 + 3, 6.5, 5.5) - cells_rect(10, y0 + 5, 30, y0 + 20) | cells_rect(10, y0 + 4, 22, y0 + 4)
        else:
            c = cells_disc(16, y0 + 3, 7, 5.5) - cells_rect(0, y0 + 5, 31, y0 + 20) | cells_rect(9, y0 + 4, 22, y0 + 4)
    elif kind == "panuelo":
        if d == "side":
            c = cells_rect(11, y0 - 1, 20, y0 + 1) | {(10, y0 + 2), (9, y0 + 3), (10, y0 + 3)}
        else:
            c = cells_rect(10, y0 - 1, 21, y0 + 1)
            if d == "up":
                c |= {(15, y0 + 2), (16, y0 + 2), (14, y0 + 3), (17, y0 + 3)}
    shade(c, L, M, D, img)
    if kind == "sombrero":
        rect(img, 12, y0 - 1, 19 if d != "side" else 20, y0 - 1, D)  # cinta
    if kind == "casco":
        put(img, 13, y0 - 1, L); put(img, 14, y0 - 1, L)
    outline(img, O)
    return img


HATS = ["gorra", "sombrero", "casco", "panuelo"]


def layer_pack(d, f):
    """Mochila: en el juego se dibuja detrás (de frente) o delante (de espaldas)."""
    img = new(CW, CW)
    bob = pose(f)[2] if d != "side" else side_pose(f)[2]
    if d == "side":
        c = cells_rect(8, 15 + bob, 12, 23 + bob)
    elif d == "up":
        c = cells_rect(12, 15 + bob, 19, 23 + bob)
    else:
        c = cells_rect(11, 14 + bob, 20, 16 + bob)  # asoma por arriba de los hombros
    shade(c, P["wood2"], P["wood1"], P["wood0"], img)
    if d == "up":
        rect(img, 12, 18 + bob, 19, 18 + bob, P["bark1"])
        put(img, 15, 20 + bob, P["gold"]); put(img, 16, 20 + bob, P["gold"])
    if d == "down":  # tiras
        rect(img, 12, 17 + bob, 12, 22 + bob, P["bark1"]); rect(img, 19, 17 + bob, 19, 22 + bob, P["bark1"])
    outline(img)
    return img


def sheet(fn):
    s = new(CW * 4, CW * 3)
    for r, d in enumerate(DIRS):
        for f in range(4):
            paste(s, fn(d, f), f * CW, r * CW)
    return s


def build_characters():
    out = os.path.join(OUT, "chars")
    os.makedirs(out, exist_ok=True)
    sheet(layer_body).save(os.path.join(out, "body.png"))
    sheet(layer_face).save(os.path.join(out, "face.png"))
    sheet(layer_shirt).save(os.path.join(out, "shirt.png"))
    sheet(layer_pants).save(os.path.join(out, "pants.png"))
    sheet(layer_boots).save(os.path.join(out, "boots.png"))
    sheet(layer_beard).save(os.path.join(out, "beard.png"))
    sheet(layer_pack).save(os.path.join(out, "pack.png"))
    for k in ("chaleco", "saco"):
        sheet(lambda d, f, k=k: layer_coat(d, f, k)).save(os.path.join(out, "coat_%s.png" % k))
    for st in HAIR_STYLES:
        sheet(lambda d, f, st=st: layer_hair(d, f, st)).save(os.path.join(out, "hair_%s.png" % st))
    for h in HATS:
        sheet(lambda d, f, h=h: layer_hat(d, f, h)).save(os.path.join(out, "hat_%s.png" % h))
    build_tools(out)


def build_tools(out):
    """Herramientas en la mano (16x16, mango abajo a la izquierda, se rotan en el juego)."""
    names = ["hacha", "pico", "martillo", "cuchillo", "libro", "bolsa"]
    s = new(16 * len(names), 16)
    for i, n in enumerate(names):
        img = new(16, 16)
        if n in ("hacha", "pico", "martillo"):
            for k in range(11):  # mango diagonal
                put(img, 3 + k, 13 - k, P["wood1"]); put(img, 4 + k, 13 - k, P["wood0"])
        if n == "hacha":
            rect(img, 10, 1, 13, 5, P["rock3"]); rect(img, 13, 1, 14, 5, P["rock4"]); rect(img, 10, 5, 12, 6, P["rock2"])
        elif n == "pico":
            for k in range(7):
                put(img, 8 + k, 1 + k // 3, P["rock3"]); put(img, 13 - k // 3, 2 + k, P["rock2"])
        elif n == "martillo":
            rect(img, 10, 1, 14, 4, P["rock2"]); rect(img, 10, 1, 14, 1, P["rock4"])
        elif n == "cuchillo":
            rect(img, 4, 10, 6, 12, P["bark1"]);
            for k in range(6):
                put(img, 7 + k, 9 - k, P["rock4"]); put(img, 7 + k, 10 - k, P["rock2"])
        elif n == "libro":
            rect(img, 3, 4, 12, 12, P["rust"]); rect(img, 4, 5, 11, 11, P["cream"]); rect(img, 7, 4, 8, 12, P["red"])
        elif n == "bolsa":
            disc(img, 8, 9, 5, P["wood1"]); rect(img, 6, 3, 10, 5, P["wood0"]); put(img, 6, 8, P["wood2"])
        outline(img)
        paste(s, img, i * 16, 0)
    s.save(os.path.join(out, "tools.png"))


# --- Rastrero (depredador): 4 cuadros de 40x32 de costado ----------------------
def build_creature():
    s = new(40 * 4, 32)
    for f in range(4):
        img = new(40, 32)
        shadow(img, 20, 27, 15, 3)
        leg = [(0, 2), (1, -1), (2, -2), (1, 1)][f]
        layer = new(40, 32)
        # patas (atrás más oscuras)
        for i, x in enumerate((9, 14, 24, 29)):
            sw = leg[0] if i % 2 == 0 else -leg[0]
            for y in range(19, 27):
                put(layer, x + sw * (y - 19) // 6, y, P["ink2"] if i % 2 else P["violet"])
        body = cells_disc(19, 16, 12, 5.5) | cells_disc(31, 13, 5, 4.5)
        shade(body, hx("8a6a9e"), P["violet"], hx("4f3a5e"), layer)
        for x in range(10, 28, 3):  # placas del lomo
            put(layer, x, 10 - (x % 2), hx("c47a5a")); put(layer, x, 11, hx("c47a5a"))
        for k in range(9):  # cola
            put(layer, 7 - k, 15 - k // 2 + (1 if f % 2 and k > 4 else 0), P["violet"])
        put(layer, 33, 11, P["gold"]); put(layer, 34, 11, P["gold"])  # ojo
        rect(layer, 34, 15, 36, 15, P["cream"])  # dientes
        outline(layer)
        img.alpha_composite(layer)
        paste(s, img, f * 40, 0)
    s.save(os.path.join(OUT, "rastrero.png"))


# --- Íconos 16x16 ---------------------------------------------------------------
ICON_PAL = {
    ".": None, "k": P["ink"], "w": P["wood1"], "W": P["wood2"], "d": P["wood0"], "s": P["rock3"], "S": P["rock4"],
    "g": P["rock2"], "G": P["rock1"], "r": P["red2"], "R": P["red"], "l": P["leaf2"], "L": P["leaf3"], "y": P["gold"],
    "o": P["orange"], "c": P["cream"], "b": P["water3"], "B": P["water4"], "t": P["teal2"], "T": P["teal3"],
    "u": P["rust"], "v": P["violet"], "n": P["bark1"], "e": P["sand2"],
}

ICONS = {
    "select": [
        "................",
        "...kk...........",
        "...kck..........",
        "...kcck.........",
        "...kccck........",
        "...kcccck.......",
        "...kccccck......",
        "...kcccccck.....",
        "...kccccccck....",
        "...kcccckkkk....",
        "...kcckck.......",
        "...kck.kck......",
        "...kk..kck......",
        "........kck.....",
        "........kk......",
        "................"],
    "cut": [
        "................",
        "........kkkk....",
        ".......kSSssk...",
        "......kSSsssk...",
        ".....kkSsssgk...",
        "....kwkksssgk...",
        "...kwdk.kgggk...",
        "..kwdk...kkk....",
        ".kwdk...........",
        "kwdk............",
        "kdk.............",
        ".k..............",
        "................",
        "................",
        "................",
        "................"],
    "mine": [
        "................",
        "...kkkkkk.......",
        "..kSSsssskk.....",
        ".kSk...kwdsk....",
        ".kk...kwdk.sk...",
        "......kwdk..sk..",
        ".....kwdk....k..",
        "....kwdk........",
        "...kwdk.........",
        "..kwdk..........",
        ".kwdk...........",
        ".kdk............",
        "..k.............",
        "................",
        "................",
        "................"],
    "harvest": [
        "................",
        ".......kk.......",
        "......kLlk......",
        ".....kLllk......",
        "....kkkllk......",
        "...krrkkkk......",
        "..krRrkrrk......",
        "..krrRkrRrk.....",
        "...kkkrrrRk.....",
        "....krrRkkk.....",
        "....krRrk.......",
        ".....kkk........",
        "................",
        "................",
        "................",
        "................"],
    "cancel": [
        "................",
        "..kk.......kk...",
        ".krrk.....krrk..",
        ".krRrk...krRrk..",
        "..krRrk.krRrk...",
        "...krRrkrRrk....",
        "....krRRRrk.....",
        ".....krRrk......",
        "....krRRRrk.....",
        "...krRrkrRrk....",
        "..krRrk.krRrk...",
        ".krRrk...krRrk..",
        ".krrk.....krrk..",
        "..kk.......kk...",
        "................",
        "................"],
    "stockpile": [
        "................",
        "................",
        "..kkkkkkkkkkkk..",
        "..kWWWWWWWWWWk..",
        "..kwkkkkkkkkwk..",
        "..kwkwwwwwwkwk..",
        "..kwkwddddwkwk..",
        "..kkkkkkkkkkkk..",
        "..kWWWWWWWWWWk..",
        "..kwwwwwwwwwwk..",
        "..kwdwwwwwwdwk..",
        "..kwwwwwwwwwwk..",
        "..kddddddddddk..",
        "..kkkkkkkkkkkk..",
        "................",
        "................"],
    "unstockpile": [
        "................",
        "..kkkkkkkkkkkk..",
        "..kWWWWWWWWWWk..",
        "..kwwwwwwwwwwk..",
        "..kwdkk..kkdwk..",
        "..kwwkrk.krkwk..",
        "..kkkkkrkrkkkk..",
        "..kWWWWkrkWWWk..",
        "..kwwwkrkrkwwk..",
        "..kwwkrk.krkwk..",
        "..kwwkk...kkwk..",
        "..kddddddddddk..",
        "..kkkkkkkkkkkk..",
        "................",
        "................",
        "................"],
    "pared": [
        "................",
        "................",
        ".kkkkkkkkkkkkkk.",
        ".kWWWWWWWWWWWWk.",
        ".kwwwwwwwwwwwwk.",
        ".kkkkkkkkkkkkkk.",
        ".kwdwwdwwdwwdwk.",
        ".kwdwwdwwdwwdwk.",
        ".kwdwwdwwdwwdwk.",
        ".kwdwwdwwdwwdwk.",
        ".kwdwwdwwdwwdwk.",
        ".kdddddddddddddk",
        ".kkkkkkkkkkkkkk.",
        "................",
        "................",
        "................"],
    "pared_piedra": [
        "................",
        "................",
        ".kkkkkkkkkkkkkk.",
        ".kSSSSSSSSSSSSk.",
        ".ksssssssssssk.",
        ".kkkkkkkkkkkkkk.",
        ".ksssgsssssgssk.",
        ".kgggggggggggggk",
        ".ksgsssssgssssk.",
        ".kgggggggggggggk",
        ".ksssgsssssgssk.",
        ".kGGGGGGGGGGGGk.",
        ".kkkkkkkkkkkkkk.",
        "................",
        "................",
        "................"],
    "puerta": [
        "................",
        "...kkkkkkkkkk...",
        "...knnnnnnnnk...",
        "...knwwdwwdnk...",
        "...knwwdwwdnk...",
        "...knddddddnk...",
        "...knwwdwwdnk...",
        "...knwwdwydnk...",
        "...knwwdwwdnk...",
        "...knddddddnk...",
        "...knwwdwwdnk...",
        "...knwwdwwdnk...",
        "...knwwdwwdnk...",
        "...kkkkkkkkkk...",
        "................",
        "................"],
    "cama": [
        "................",
        "..kkkkkkkkkkkk..",
        "..kWWWWWWWWWWk..",
        "..kwccccccccwk..",
        "..kweeeeeeeewk..",
        "..kwccccccccwk..",
        "..kwBBBBBBBBwk..",
        "..kwbbbbbbbbwk..",
        "..kwbbbbbbbbwk..",
        "..kwbbbbbbbbwk..",
        "..kwbbbbbbbbwk..",
        "..kwbbbbbbbbwk..",
        "..kdddddddddd k.",
        "..kkkkkkkkkkkk..",
        "................",
        "................"],
    "fogata": [
        "................",
        ".......k........",
        "......kyk.......",
        "......kyk..k....",
        ".....kyoyk.kk...",
        "..k..kyooykok...",
        "..kk.kyooyyok...",
        "..kokoyyoooyok..",
        "..kooyyooooyok..",
        "...kooyyyyyok...",
        "..kgkkkkkkkkgk..",
        ".kgskdwwwwdkSgk.",
        ".kggkkkkkkkkggk.",
        "..kkk......kkk..",
        "................",
        "................"],
    "mesa_investigacion": [
        "................",
        "......kkkk......",
        ".......kk.......",
        ".......kk.......",
        "......kcck......",
        ".....kcTTck.....",
        "....kcTTTTck....",
        "...kcTTtTTTck...",
        "...kTTTTtTTTk...",
        "...kTtTTTTtTk...",
        "...ktTTTTTTtk...",
        "....kkkkkkkk....",
        "................",
        "................",
        "................",
        "................"],
    "work": [
        "................",
        ".kkkkkkkkkkkkk..",
        ".kcccccccccccck.",
        ".kckkkcgggggggk.",
        ".kckykcccccccck.",
        ".kckkkcgggggck..",
        ".kcccccccccccck.",
        ".kckkkcgggggggk.",
        ".kckykcccccccck.",
        ".kckkkcggggck...",
        ".kcccccccccccck.",
        ".kckkkcgggggggk.",
        ".kckykcccccccck.",
        ".kkkkkkkkkkkkkk.",
        "................",
        "................"],
    "save": [
        "................",
        ".kkkkkkkkkkkkk..",
        ".kbkcccccccckbk.",
        ".kbkcccccccckbk.",
        ".kbkcccccccckbk.",
        ".kbkkkkkkkkkkbk.",
        ".kbbbbbbbbbbbbk.",
        ".kbbkkkkkkkkbbk.",
        ".kbbkggggSgkbbk.",
        ".kbbkggggSgkbbk.",
        ".kbbkggggSgkbbk.",
        ".kkkkkkkkkkkkkk.",
        "................",
        "................",
        "................",
        "................"],
    "predator": [
        "................",
        "....k.....k.....",
        "...kvk...kvk....",
        "...kvk...kvk....",
        "..kvvk..kvvk....",
        "..kvk..kvvk..k..",
        ".kvvk.kvvk..kvk.",
        ".kvk..kvk..kvvk.",
        ".kk..kvk..kvvk..",
        ".....kk..kvvk...",
        "........kvvk....",
        "........kvk.....",
        "........kk......",
        "................",
        "................",
        "................"],
    "possess": [
        "................",
        "......kkkk......",
        ".....kyyyyk.....",
        ".....kyyyyk.....",
        ".....kyyyyk.....",
        "......kkkk......",
        "....kkooookk....",
        "...kooyyyyook...",
        "...kooyyyyook...",
        "...kokooookok...",
        "...kk.kookk.k...",
        "......kookk.....",
        "......ko.ok.....",
        "......kk.kk.....",
        "................",
        "................"],
    "pause": [
        "................",
        "................",
        "...kkkk..kkkk...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kcck..kcck...",
        "...kkkk..kkkk...",
        "................",
        "................",
        "................",
        "................"],
    "play1": [
        "................",
        "................",
        ".....kk.........",
        ".....kck........",
        ".....kcck.......",
        ".....kccck......",
        ".....kcccck.....",
        ".....kcccck.....",
        ".....kccck......",
        ".....kcck.......",
        ".....kck........",
        ".....kk.........",
        "................",
        "................",
        "................",
        "................"],
    "play2": [
        "................",
        "................",
        "..kk....kk......",
        "..kck...kck.....",
        "..kcck..kcck....",
        "..kccck.kccck...",
        "..kcccckkcccck..",
        "..kcccckkcccck..",
        "..kccck.kccck...",
        "..kcck..kcck....",
        "..kck...kck.....",
        "..kk....kk......",
        "................",
        "................",
        "................",
        "................"],
    "play3": [
        "................",
        "................",
        "kk...kk...kk....",
        "kck..kck..kck...",
        "kcck.kcck.kcck..",
        "kccckkccckkccck.",
        "kccckkccckkccck.",
        "kcck.kcck.kcck..",
        "kck..kck..kck...",
        "kk...kk...kk....",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................"],
    "item_madera": [
        "................",
        "................",
        "................",
        "...kkkkkkkkk....",
        "..kWWWWWWWWWkk..",
        "..kwwwwwwwwkWWk.",
        "..kddddddddkwnk.",
        "...kkkkkkkkkkk..",
        "..kWWWWWWWWWkk..",
        "..kwwwwwwwwkWWk.",
        "..kddddddddkwnk.",
        "...kkkkkkkkkkk..",
        "................",
        "................",
        "................",
        "................"],
    "item_piedra": [
        "................",
        "................",
        "................",
        "....kkkkkkk.....",
        "...kSSSSSSSk....",
        "...ksssssssgk...",
        "...ksssssssgk...",
        "..kkkkkkkkkkkk..",
        ".kSSSSSkSSSSSSk.",
        ".ksssssgksssssgk",
        ".ksssssgksssssgk",
        ".kGGGGGGkGGGGGGk",
        "..kkkkkkkkkkkkk.",
        "................",
        "................",
        "................"],
    "item_bayas": [
        "................",
        "................",
        "........kk......",
        ".......kLk......",
        ".....kkkkkk.....",
        "....krrkrrk.....",
        "...krRrkrRrk....",
        "...krrRkrrRk....",
        "....kkkrrkkk....",
        "......krRrk.....",
        "......krrRk.....",
        ".......kkk......",
        "................",
        "................",
        "................",
        "................"],
    "item_comida": [
        "................",
        "................",
        "................",
        "......kkkk......",
        "....kkyoyykk....",
        "...kyoyyoyoyk...",
        "...kyyoyyyoyk...",
        "..kkkkkkkkkkkk..",
        "..kccccccccccck.",
        "...kcccccccck...",
        "....kggggggk....",
        ".....kkkkkk.....",
        "................",
        "................",
        "................",
        "................"],
    "item_carne": [
        "................",
        "................",
        "................",
        ".....kkkkkk.....",
        "....krrrrrrk....",
        "...krRrrrrRrk...",
        "...krrrccrrrk...",
        "...krrcSScrrk...",
        "...krrrccrrrk...",
        "....krRrrrRk....",
        ".....kkkkkk.....",
        "................",
        "................",
        "................",
        "................",
        "................"],
    "food": [
        "................",
        "......kkkk......",
        "....kkyoyykk....",
        "...kyoyyoyoyk...",
        "..kkkkkkkkkkkk..",
        "..kcccccccccck..",
        "...kcccccccck...",
        "....kggggggk....",
        ".....kkkkkk.....",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................"],
    "rest": [
        "................",
        ".....kkkkk......",
        "...kkBBBBBk.....",
        "..kBBBkkkk......",
        "..kBBk..........",
        ".kBBk...........",
        ".kBBk...........",
        ".kBBk.......k...",
        ".kBBBk....kkBk..",
        "..kBBBkkkkBBBk..",
        "..kkBBBBBBBBk...",
        "....kkBBBBkk....",
        "......kkkk......",
        "................",
        "................",
        "................"],
    "mood": [
        "................",
        ".....kkkkkk.....",
        "...kkyyyyyykk...",
        "..kyyyyyyyyyyk..",
        "..kyykyyyykyyk..",
        ".kyyykyyyykyyyk.",
        ".kyyyyyyyyyyyyk.",
        ".kyykyyyyyykyyk.",
        ".kyyykyyyykyyyk.",
        "..kyyykkkkyyyk..",
        "..kyyyyyyyyyyk..",
        "...kkyyyyyykk...",
        ".....kkkkkk.....",
        "................",
        "................",
        "................"],
    "temp": [
        "................",
        "......kkk.......",
        ".....kccck......",
        ".....kcrck......",
        ".....kcrck......",
        ".....kcrck......",
        ".....kcrck......",
        "....kcrrrck.....",
        "...kcrrrrrck....",
        "...krrRRRrrk....",
        "...krRRRRRrk....",
        "....krrrrrk.....",
        ".....kkkkk......",
        "................",
        "................",
        "................"],
    "sun": [
        "................",
        ".......kk.......",
        "..k....kk....k..",
        "...k.kkkkkk.k...",
        ".....kyyyyk.....",
        "....kyyyyyyk....",
        ".kkkkyyyyyykkkk.",
        "....kyyyyyyk....",
        ".....kyyyyk.....",
        "...k.kkkkkk.k...",
        "..k....kk....k..",
        ".......kk.......",
        "................",
        "................",
        "................",
        "................"],
    "moon": [
        "................",
        ".....kkkkk......",
        "...kkBBBkk......",
        "..kBBBBk........",
        "..kBBBk.........",
        ".kBBBk..........",
        ".kBBBk..........",
        ".kBBBk..........",
        ".kBBBBk......k..",
        "..kBBBBkkkkkkBk.",
        "..kkBBBBBBBBBk..",
        "....kkBBBBBkk...",
        "......kkkkk.....",
        "................",
        "................",
        "................"],
    "blood": [
        "................",
        ".......kk.......",
        "......krrk......",
        "......krrk......",
        ".....krrrrk.....",
        ".....krrrrk.....",
        "....krrrrrrk....",
        "....krcrrrrk....",
        "...krrcrrrrrk...",
        "...krrrrrrRrk...",
        "...krrrrrRRrk...",
        "....krRRRRrk....",
        ".....kkkkkk.....",
        "................",
        "................",
        "................"],
    "downed": [
        "................",
        "................",
        "................",
        "................",
        "................",
        "..kkkk..........",
        ".kcccck.kkkkkkk.",
        ".kcccckkooooook.",
        ".kcccckooooooook",
        "..kkkk.kkkkkkkk.",
        "................",
        ".kkkkkkkkkkkkkk.",
        "................",
        "................",
        "................",
        "................"],
    "skull": [
        "................",
        "....kkkkkkkk....",
        "...kccccccccck..",
        "..kccccccccccck.",
        "..kcckkcckkccck.",
        "..kcckkcckkccck.",
        "..kccccccccccck.",
        "...kcccckcccck..",
        "....kckckckck...",
        "....kkkkkkkkk...",
        "................",
        "................",
        "................",
        "................",
        "................",
        "................"],
    "star": [
        "................",
        ".......kk.......",
        "......kyyk......",
        "......kyyk......",
        ".kkkkkkyykkkkkk.",
        "..kyyyyyyyyyyk..",
        "...kyyyyyyyyk...",
        "....kyyyyyyk....",
        "...kyyykkyyyk...",
        "...kyyk..kyyk...",
        "..kyk......kyk..",
        "..kk........kk..",
        "................",
        "................",
        "................",
        "................"],
    "colonist": [
        "................",
        "......kkkk......",
        ".....kcccck.....",
        ".....kcccck.....",
        ".....kcccck.....",
        "......kkkk......",
        "....kkttttkk....",
        "...kttTTTTttk...",
        "...ktkttttktk...",
        "...ktkttttktk...",
        "...kk.kttk.kk...",
        "......kttk......",
        "......kk.kk.....",
        "................",
        "................",
        "................"],
    "relations": [
        "......kk.kk.....",
        ".....kRRkRRk....",
        ".....kRRRRRk....",
        "......kRRRk.....",
        ".......kRk......",
        "..kkk...k...kkk.",
        ".kccck.....kccck",
        ".kccck.....kccck",
        "..kkk.......kkk.",
        ".kttTk.....kuuok",
        "kttTTTk...kuuooo",
        "kttTTTk...kuuoook",
        "kttTTTk...kuuoook",
        "kkttTkk...kkuook.",
        "..kkk.......kkk.",
        "................"],
    "journal": [
        "................",
        "..kkkkk..kkkkk..",
        ".kcccccekecccck.",
        ".kcnnnceeecnnck.",
        ".kcccccekeccccck",
        ".kcnnnceeecnnnck",
        ".kcccccekecccck.",
        ".kcnncceeeccnck.",
        ".kcccccekecccck.",
        ".kcnnnceeecnnck.",
        ".kcccccekecccck.",
        ".kkkkkkkkkkkkkk.",
        ".kWWWWWWkWWWWWk.",
        "..kkkkkk.kkkkk..",
        "................",
        "................"],
}


def build_icons():
    names = list(ICONS.keys())
    s = new(16 * len(names), 16)
    for i, n in enumerate(names):
        rows = ICONS[n]
        for y, row in enumerate(rows):
            for x, ch in enumerate(row[:16]):
                c = ICON_PAL.get(ch)
                if c:
                    put(s, i * 16 + x, y, c)
    s.save(os.path.join(OUT, "icons.png"))
    s.resize((s.width * 2, s.height * 2), Image.NEAREST).save(os.path.join(OUT, "icons_x2.png"))
    with open(os.path.join(OUT, "icons.txt"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(names))


# --- Interfaz: marcos de 9 partes ----------------------------------------------
UI = {
    "bg": hx("1f1a17"), "bg2": hx("2a231e"), "bg3": hx("372d25"),
    "brass0": hx("5e4527"), "brass1": hx("8a6a3e"), "brass2": hx("c9a05a"), "brass3": hx("ecd08e"),
    "edge": hx("0f0b0a"),
}


def ui_panel():
    img = new(24, 24)
    rect(img, 0, 0, 23, 23, UI["edge"])
    rect(img, 1, 1, 22, 22, UI["brass1"])
    rect(img, 1, 1, 22, 1, UI["brass2"]); rect(img, 1, 1, 1, 22, UI["brass2"])
    rect(img, 1, 22, 22, 22, UI["brass0"]); rect(img, 22, 1, 22, 22, UI["brass0"])
    rect(img, 2, 2, 21, 21, UI["edge"])
    rect(img, 3, 3, 20, 20, UI["bg"])
    rect(img, 3, 3, 20, 3, UI["bg3"])
    for (x, y) in ((1, 1), (22, 1), (1, 22), (22, 22)):  # remaches
        put(img, x, y, UI["brass3"])
    return img


def ui_panel_dark():
    img = new(12, 12)
    rect(img, 0, 0, 11, 11, UI["edge"])
    rect(img, 1, 1, 10, 10, UI["bg2"])
    rect(img, 1, 1, 10, 1, UI["bg3"])
    return img


def ui_button(state):
    img = new(12, 12)
    face = {"normal": UI["bg3"], "hover": hx("4a3c2f"), "pressed": UI["brass1"], "disabled": UI["bg2"]}[state]
    hi = {"normal": hx("4d4033"), "hover": hx("665240"), "pressed": UI["brass2"], "disabled": UI["bg2"]}[state]
    lo = {"normal": UI["bg"], "hover": UI["bg2"], "pressed": UI["brass0"], "disabled": UI["bg"]}[state]
    border = UI["brass2"] if state in ("hover", "pressed") else UI["brass0"]
    rect(img, 0, 0, 11, 11, UI["edge"])
    rect(img, 1, 1, 10, 10, border)
    rect(img, 2, 2, 9, 9, face)
    if state == "pressed":
        rect(img, 2, 2, 9, 2, lo); rect(img, 2, 2, 2, 9, lo)
    else:
        rect(img, 2, 2, 9, 2, hi); rect(img, 2, 9, 9, 9, lo)
    return img


def ui_bar(fill):
    img = new(8, 8)
    rect(img, 0, 0, 7, 7, UI["edge"])
    if fill:
        rect(img, 1, 1, 6, 6, (255, 255, 255, 255))
        rect(img, 1, 1, 6, 2, (255, 255, 255, 255))
        rect(img, 1, 5, 6, 6, (190, 190, 190, 255))
    else:
        rect(img, 1, 1, 6, 6, UI["bg2"])
    return img


def ui_title():
    img = new(12, 12)
    rect(img, 0, 0, 11, 11, UI["brass1"])
    rect(img, 0, 0, 11, 0, UI["brass3"]); rect(img, 0, 1, 11, 1, UI["brass2"])
    rect(img, 0, 10, 11, 10, UI["brass0"]); rect(img, 0, 11, 11, 11, UI["edge"])
    return img


def ui_slot():
    img = new(12, 12)
    rect(img, 0, 0, 11, 11, UI["brass0"])
    rect(img, 1, 1, 10, 10, UI["edge"])
    rect(img, 2, 2, 9, 9, UI["bg2"])
    return img


def build_ui():
    out = os.path.join(OUT, "ui")
    os.makedirs(out, exist_ok=True)
    ui_panel().save(os.path.join(out, "panel.png"))
    ui_panel_dark().save(os.path.join(out, "panel_dark.png"))
    for st in ("normal", "hover", "pressed", "disabled"):
        ui_button(st).save(os.path.join(out, "button_%s.png" % st))
    ui_bar(False).save(os.path.join(out, "bar_bg.png"))
    ui_bar(True).save(os.path.join(out, "bar_fill.png"))
    ui_title().save(os.path.join(out, "title.png"))
    ui_slot().save(os.path.join(out, "slot.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    build_terrain()
    build_flora()
    build_buildings()
    build_fire()
    build_particles()
    build_characters()
    build_creature()
    build_icons()
    build_ui()
    print("Arte generado en", os.path.abspath(OUT))
