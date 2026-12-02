#!/usr/bin/env python3
"""Draws the main-hall tileset: assets/tilesets/main_hall.png + main_hall.tres.

Colours are sampled from castle.png so the hall matches the throne room. Art is drawn at 16 px and
upscaled 2x (nearest) to 32 px tiles, which gives the same chunky look as the throne room.
Atlas coordinates must match the constants in scenes/main_hall.gd.

Run from the project root:  python3 tools/make_hall_tileset.py
"""
import random
from pathlib import Path

from PIL import Image

T = 16  # art pixels per tile (output tile = 2 * T)
COLS, ROWS = 16, 6
OUT = Path("assets/tilesets")


def hx(s):
    return tuple(int(s[i:i + 2], 16) for i in (1, 3, 5)) + (255,)


VOID, DARK, MORTAR = hx("#0e101a"), hx("#151423"), hx("#252235")
CAPC, STONE, STONE2, LIGHT = hx("#2a2838"), hx("#3d3444"), hx("#514758"), hx("#8c8c9f")
FLOOR, FLOOR2, FLOOR3, FLOOR_LINE, FLOOR_HI = hx("#2c2c41"), hx("#312e42"), hx("#3b3447"), hx("#1f1c2c"), hx("#443c52")
RED, RED2, RED_DK, RED_MID, CLOTH, CLOTH_DK = hx("#4f1225"), hx("#541326"), hx("#2a0a14"), hx("#3a0d1c"), hx("#7c1a32"), hx("#5c1226")
GOLD, GOLD_DK, GOLD_HI = hx("#d0a24a"), hx("#8a5f2c"), hx("#f0cf80")
WOOD, WOOD_DK = hx("#5a3a30"), hx("#3b2424")
FLAME, FLAME_HI, EMBER = hx("#e99a49"), hx("#ffd98a"), hx("#a14b33")
GLASS_HI, GLASS_LO = hx("#9db3d6"), hx("#2e3d73")


def lerp(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(4))


def canvas(w=T, h=T, c=(0, 0, 0, 0)):
    im = Image.new("RGBA", (w, h), c)
    return im, im.load()


def u_of(x, y):
    """Diamond distance from the tile centre (even numbers, 0..30)."""
    return abs(2 * x - 15) + abs(2 * y - 15)


# --- floor -------------------------------------------------------------------------------------
def floor_tile(variant):
    rnd = random.Random(variant)
    im, p = canvas(c=FLOOR)
    for y in range(T):
        for x in range(T):
            u = u_of(x, y)
            if u == 14 or (u == 16 and (x in (0, 15) or y in (0, 15))):
                p[x, y] = FLOOR_LINE  # diamond joint (continuous across tile borders)
            elif u == 12 and x + y < 15:
                p[x, y] = FLOOR_HI  # lit upper-left edge of each slab
            elif rnd.random() < (0.07 if variant != 2 else 0.16):
                p[x, y] = rnd.choice([FLOOR2, FLOOR3])
    if variant == 1:  # a crack
        for pt in [(4, 3), (5, 4), (6, 4), (7, 5), (7, 6), (8, 7), (9, 7)]:
            p[pt] = FLOOR_LINE
    return im


def shade(im, side):
    """Darkens one edge so the floor looks shadowed by the wall next to it."""
    p = im.load()
    for y in range(T):
        for x in range(T):
            d = {"n": y, "w": x, "e": T - 1 - x}[side]
            p[x, y] = lerp(p[x, y], VOID, max(0.0, 0.55 - d * 0.09))
    return im


# --- carpet / dais -------------------------------------------------------------------------------
def carpet_tile(kind):
    rnd = random.Random(11)
    im, p = canvas(c=RED)
    for y in range(T):
        for x in range(T):
            if x % 4 == 0 and y % 2 == 0:
                p[x, y] = RED2
            elif rnd.random() < 0.06:
                p[x, y] = RED_MID
    if kind in "LR":
        cols = [RED_DK, GOLD, RED_MID, GOLD_DK]
        for i, c in enumerate(cols):
            x = i if kind == "L" else T - 1 - i
            for y in range(T):
                p[x, y] = c
    if kind == "M":  # gold diamond medallion
        for y in range(T):
            for x in range(T):
                u = u_of(x, y)
                if u in (10, 12):
                    p[x, y] = GOLD
                elif u <= 4:
                    p[x, y] = GOLD_HI
                elif u in (6, 8):
                    p[x, y] = RED_MID
    return im


def dais_top():
    im, p = canvas(c=hx("#4a4254"))
    rnd = random.Random(3)
    for y in range(T):
        for x in range(T):
            if x % 8 == 0 or y % 8 == 0:
                p[x, y] = hx("#2e2a3c")
            elif x % 8 == 1 or y % 8 == 1:
                p[x, y] = hx("#5a5066")
            elif rnd.random() < 0.06:
                p[x, y] = STONE2
    return im


def dais_front():
    im, p = canvas(c=STONE)
    for y in range(T):
        for x in range(T):
            if y == 0:
                p[x, y] = LIGHT
            elif y == 1:
                p[x, y] = STONE2
            elif y == 3:
                p[x, y] = GOLD_DK  # gold trim
            elif y in (8, 9) and False:
                pass
            elif y % 6 == 2 and y > 3:
                p[x, y] = MORTAR
            elif y >= 13:
                p[x, y] = lerp(STONE, DARK, (y - 12) / 4)
    return im


# --- walls ---------------------------------------------------------------------------------------
def cap_tile(edge=False):
    rnd = random.Random(21)
    im, p = canvas(c=CAPC)
    for y in range(T):
        for x in range(T):
            off = 0 if (y // 8) % 2 == 0 else 4
            if y % 8 == 0 or (x + off) % 8 == 0:
                p[x, y] = DARK
            elif y % 8 == 1 or (x + off) % 8 == 1:
                p[x, y] = hx("#3a3649")
            elif rnd.random() < 0.08:
                p[x, y] = STONE
            if edge and y >= 13:
                p[x, y] = MORTAR if y == 13 else DARK
    return im


def brick_tile(seed, top=False, base=False, side=None):
    rnd = random.Random(seed)
    im, p = canvas(c=STONE)
    for y in range(T):
        row = y // 4
        for x in range(T):
            off = 0 if row % 2 == 0 else 4
            if y % 4 == 3 or (x + off) % 8 == 0:
                p[x, y] = MORTAR
            else:
                p[x, y] = STONE2 if ((x + off) // 8 + row + seed) % 3 == 0 else STONE
                if y % 4 == 0 and rnd.random() < 0.5:
                    p[x, y] = lerp(p[x, y], LIGHT, 0.35)
    if top:  # lintel highlight
        for x in range(T):
            p[x, 0], p[x, 1] = LIGHT, STONE2
    if base:  # darkens towards the floor
        for y in range(10, T):
            for x in range(T):
                p[x, y] = lerp(p[x, y], DARK, (y - 9) / 7)
    if side:  # shaded inner edge of the side wall
        for y in range(T):
            for x in range(T):
                d = (T - 1 - x) if side == "w" else x
                p[x, y] = lerp(p[x, y], DARK, max(0.0, 0.7 - d * 0.14))
    return im


def torch_tile():
    im = brick_tile(5)
    p = im.load()
    for y in range(T):
        for x in range(T):  # warm glow on the stone
            d = ((x - 8) ** 2 + (y - 5) ** 2) ** 0.5
            if d < 8:
                p[x, y] = lerp(p[x, y], FLAME, 0.32 * (1 - d / 8))
    for pt in [(7, 8), (8, 8), (7, 9), (8, 9), (7, 10), (8, 10), (6, 8), (9, 8)]:
        p[pt] = WOOD_DK
    for pt in [(7, 7), (8, 7), (7, 6), (8, 6), (7, 5), (8, 5), (7, 4), (8, 4), (8, 3)]:
        p[pt] = FLAME
    for pt in [(7, 6), (8, 6), (7, 5), (8, 5), (8, 4)]:
        p[pt] = FLAME_HI
    p[7, 7] = EMBER
    return im


def wall_block(w, h):
    """Brick backdrop of w x h tiles for the big props."""
    im, _ = canvas(w * T, h * T)
    for ty in range(h):
        for tx in range(w):
            im.paste(brick_tile(tx + ty * 3, top=ty == 0, base=ty == h - 1), (tx * T, ty * T))
    return im


def in_arch(x, y, cx, cy, r, bottom):
    if y > bottom:
        return False
    if y >= cy:
        return abs(x - cx) <= r
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def window():
    im = wall_block(2, 3)
    p = im.load()
    cx, cy = 15.5, 16
    for y in range(48):
        for x in range(32):
            if in_arch(x, y, cx, cy, 9.5, 41):  # glass
                p[x, y] = lerp(GLASS_HI, GLASS_LO, (y - 6) / 36)
                if x in (15, 16) or y == 26:
                    p[x, y] = MORTAR  # mullions
            elif in_arch(x, y, cx, cy, 11.5, 43):
                p[x, y] = STONE2  # frame
            elif in_arch(x, y, cx, cy, 12.5, 44):
                p[x, y] = LIGHT  # lit outer ring
    for x in range(4, 28):  # sill
        p[x, 44], p[x, 45] = LIGHT, STONE2
    return im


def banner():
    im = wall_block(2, 3)
    p = im.load()
    for x in range(4, 28):
        p[x, 3], p[x, 4] = GOLD, GOLD_DK  # pole
    for x in (3, 28):
        p[x, 3] = p[x, 4] = GOLD_HI
    for y in range(5, 47):
        d = y - 40
        for x in range(8, 24):
            if d > 0 and abs(x - 15.5) < d * 2:
                continue  # swallowtail notch
            c = CLOTH_DK if x in (8, 9, 22, 23) else CLOTH
            if x in (8, 23) or y == 5:
                c = GOLD_DK  # trim
            p[x, y] = c
    for y in range(12, 29):  # gold diamond emblem
        for x in range(10, 22):
            u = abs(x - 15.5) + abs(y - 20)
            if 5 <= u <= 6:
                p[x, y] = GOLD
            elif u <= 2:
                p[x, y] = GOLD_HI
    return im


def door():
    im = wall_block(4, 3)
    p = im.load()
    cx, cy = 31.5, 24
    for y in range(48):
        for x in range(64):
            if in_arch(x, y, cx, cy, 21.5, 43):  # door leaves
                p[x, y] = WOOD_DK if (x % 5 == 0 or x in (31, 32)) else WOOD
                if y in (14, 15, 30, 31, 38):
                    p[x, y] = GOLD_DK  # iron straps
            elif in_arch(x, y, cx, cy, 24.5, 43):
                p[x, y] = STONE2  # stone arch
            elif in_arch(x, y, cx, cy, 25.5, 44):
                p[x, y] = LIGHT
    for x in range(5, 59):  # threshold step
        p[x, 44], p[x, 45], p[x, 46] = LIGHT, STONE2, STONE
    for cxr in (27, 36):  # ring handles
        for pt in [(0, 0), (1, 0), (0, 1), (1, 1), (0, -1), (1, -1), (-1, 0), (2, 0)]:
            p[cxr + pt[0], 34 + pt[1]] = GOLD
    return im


# --- atlas ---------------------------------------------------------------------------------------
# name: (col, row, image)
SINGLES = {
    "floor_a": (0, 0, floor_tile(0)), "floor_b": (1, 0, floor_tile(1)), "floor_c": (2, 0, floor_tile(2)),
    "floor_shade_n": (3, 0, shade(floor_tile(0), "n")), "floor_shade_w": (4, 0, shade(floor_tile(0), "w")),
    "floor_shade_e": (5, 0, shade(floor_tile(0), "e")),
    "carpet_l": (0, 1, carpet_tile("L")), "carpet_c": (1, 1, carpet_tile("C")), "carpet_r": (2, 1, carpet_tile("R")),
    "carpet_m": (3, 1, carpet_tile("M")), "dais_top": (4, 1, dais_top()), "dais_front": (5, 1, dais_front()),
    "cap": (0, 2, cap_tile()), "cap_edge": (1, 2, cap_tile(edge=True)),
    "face_top": (2, 2, brick_tile(1, top=True)), "brick_a": (3, 2, brick_tile(2)), "brick_b": (4, 2, brick_tile(3)),
    "face_base": (5, 2, brick_tile(4, base=True)),
    "side_w": (6, 2, brick_tile(6, side="w")), "side_e": (7, 2, brick_tile(7, side="e")), "torch": (8, 2, torch_tile()),
}
# name: (col, row, tiles wide, tiles high, image) - stamped as a block of 1x1 tiles
PROPS = {"window": (0, 3, 2, 3, window()), "banner": (2, 3, 2, 3, banner()), "door": (4, 3, 4, 3, door())}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    atlas = Image.new("RGBA", (COLS * T, ROWS * T), (0, 0, 0, 0))
    used = []
    for c, r, im in SINGLES.values():
        atlas.paste(im, (c * T, r * T))
        used.append((c, r))
    for c, r, w, h, im in PROPS.values():
        assert im.size == (w * T, h * T), im.size
        atlas.paste(im, (c * T, r * T))
        used += [(c + dx, r + dy) for dy in range(h) for dx in range(w)]
    assert len(set(used)) == len(used), "two tiles share an atlas cell"
    atlas.resize((atlas.width * 2, atlas.height * 2), Image.NEAREST).save(OUT / "main_hall.png")

    cells = "\n".join(f"{c}:{r}/0 = 0" for c, r in sorted(used, key=lambda t: (t[1], t[0])))
    (OUT / "main_hall.tres").write_text(
        '[gd_resource type="TileSet" format=3]\n\n'
        '[ext_resource type="Texture2D" path="res://assets/tilesets/main_hall.png" id="1_hall"]\n\n'
        '[sub_resource type="TileSetAtlasSource" id="TileSetAtlasSource_hall"]\n'
        'texture = ExtResource("1_hall")\n'
        "texture_region_size = Vector2i(32, 32)\n"
        f"{cells}\n\n"
        "[resource]\n"
        "tile_size = Vector2i(32, 32)\n"
        'sources/0 = SubResource("TileSetAtlasSource_hall")\n'
    )
    print(f"{len(used)} tiles -> {OUT}")


if __name__ == "__main__":
    main()
