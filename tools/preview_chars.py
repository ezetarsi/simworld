"""Vista previa: arma algunos colonos con capas teñidas (como lo hace el juego)."""
import os
import sys

from PIL import Image, ImageChops

ART = os.path.join(os.path.dirname(__file__), "..", "assets", "art", "chars")


def tint(img, rgb):
    solid = Image.new("RGBA", img.size, rgb + (255,))
    out = ImageChops.multiply(img, solid)
    out.putalpha(img.getchannel("A"))
    return out


def load(n):
    return Image.open(os.path.join(ART, n + ".png")).convert("RGBA")


def colonist(look, frame, row):
    box = (frame * 32, row * 32, frame * 32 + 32, row * 32 + 32)
    canvas = Image.new("RGBA", (32, 32))
    order = [("pack", None)] if row == 0 and look.get("pack") else []
    order += [("body", look["skin"]), ("face", None), ("pants", look["pants"]), ("boots", None), ("shirt", look["shirt"])]
    if look.get("coat"):
        order.append(("coat_" + look["coat"], look["coat_col"]))
    if look.get("beard"):
        order.append(("beard", look["hair_col"]))
    order.append(("hair_" + look["hair"], look["hair_col"]))
    if look.get("hat"):
        order.append(("hat_" + look["hat"], look["hat_col"]))
    if row != 0 and look.get("pack"):
        order.append(("pack", None))
    for name, col in order:
        im = load(name).crop(box)
        if col:
            im = tint(im, col)
        canvas.alpha_composite(im)
    return canvas


LOOKS = [
    dict(skin=(232, 190, 150), shirt=(200, 120, 70), pants=(80, 90, 120), hair="corto", hair_col=(90, 60, 40), hat="gorra", hat_col=(70, 110, 90), pack=True),
    dict(skin=(150, 100, 70), shirt=(220, 210, 180), pants=(110, 85, 60), hair="rulos", hair_col=(40, 30, 30), coat="chaleco", coat_col=(140, 70, 50)),
    dict(skin=(250, 215, 180), shirt=(90, 130, 170), pants=(70, 70, 70), hair="largo", hair_col=(220, 170, 90), coat="saco", coat_col=(120, 100, 80)),
    dict(skin=(200, 150, 110), shirt=(150, 60, 60), pants=(90, 100, 70), hair="rapado", hair_col=(60, 50, 45), beard=True, hat="sombrero", hat_col=(150, 110, 70)),
    dict(skin=(110, 75, 55), shirt=(230, 180, 80), pants=(60, 70, 100), hair="cresta", hair_col=(180, 60, 50), hat=None, pack=True),
    dict(skin=(240, 200, 165), shirt=(100, 150, 110), pants=(120, 100, 80), hair="rodete", hair_col=(130, 80, 50), hat="panuelo", hat_col=(170, 60, 60)),
]

if __name__ == "__main__":
    out = sys.argv[1]
    grid = Image.new("RGBA", (32 * 12, 32 * len(LOOKS)), (106, 146, 74, 255))
    for i, lk in enumerate(LOOKS):
        for row in range(3):
            for f in range(4):
                grid.alpha_composite(colonist(lk, f, row), ((row * 4 + f) * 32, i * 32))
    grid.resize((grid.width * 4, grid.height * 4), Image.NEAREST).save(out)
