"""Builds walk/idle/talk spritesheets for the Brackenfall villagers.

The village shipped with single front-facing cutouts (assets/village/npcs/*.png).
This script turns each cutout into a proper animation sheet by splitting the
figure into a torso and two legs and animating them:

    row 0  walk_down   (4 frames)
    row 1  walk_left   (4 frames)
    row 2  walk_right  (4 frames)
    row 3  walk_up     (4 frames)
    row 4  idle_down   (2 frames)
    row 5  idle_left   (2 frames)
    row 6  idle_right  (2 frames)
    row 7  idle_up     (2 frames)
    row 8  talk_down   (3 frames)
    row 9  talk_up     (3 frames)

Every cell is PAD pixels larger than the cutout on each side, so legs and arms
have room to swing. scripts/village_npc.gd reads the grid back with
FRAME_COLUMNS=4 / FRAME_ROWS=10 and strips the padding again.

Run from the project root:
    python3 tools/make_npc_sheets.py            # writes the sheets
    python3 tools/make_npc_sheets.py --preview preview.png   # + a 4x contact sheet
"""
import os
import sys

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NPC_DIR = f"{ROOT}/assets/village/npcs"
SHEET_DIR = f"{NPC_DIR}/sheets"

COLUMNS = 4
ROWS = 10
PAD = 4

NAMES = [
    "errand_boy", "ferryman", "midwife", "night_watchman", "old_man",
    "potter", "retired_knight", "tavern_cook", "tinker", "weaver",
]

# (rows of pixels from the top that belong to the torso, in 0..1 of the height)
TORSO = 0.66
# how far the head is darkened on the "up" (back) frames
BACK_SHADE = 0.80

# (dx for the left leg, dx for the right leg, body bob in px) per walk frame
WALK_PHASES = [(-2, 2, 0), (0, 0, -1), (2, -2, 0), (0, 0, -1)]
IDLE_PHASES = [(0, 0), (0, -1)]
# (head bob, body sway) per talk frame
TALK_PHASES = [(0, 0), (-1, 1), (0, 0)]


def content_box(img):
    box = img.getchannel("A").getbbox()
    return box if box else (0, 0, img.width, img.height)


def split(img):
    """Cut a cutout into (torso, left leg, right leg) with their offsets."""
    x0, y0, x1, y1 = content_box(img)
    figure = img.crop((x0, y0, x1, y1))
    h = figure.height
    hip = max(2, int(h * TORSO))
    torso = figure.crop((0, 0, figure.width, hip))
    # the legs reach two pixels up under the torso, so a swinging leg never
    # leaves a gap at the waist
    legs = figure.crop((0, max(0, hip - 2), figure.width, h))
    cx = figure.width // 2
    left = legs.crop((0, 0, cx, legs.height))
    right = legs.crop((cx, 0, legs.width, legs.height))
    return figure, torso, left, right, hip, cx


def shade_back(figure):
    """The 'up' frames keep the same silhouette, flattened into shadow."""
    out = figure.copy()
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = out.getpixel((x, y))
            if a == 0:
                continue
            grey = (r + g + b) / 3.0
            out.putpixel((x, y), (
                int((r * 0.55 + grey * 0.45) * BACK_SHADE),
                int((g * 0.55 + grey * 0.45) * BACK_SHADE),
                int((b * 0.55 + grey * 0.45) * BACK_SHADE), a))
    return out


def compose(canvas_size, figure, torso, left, right, hip, cx,
            bob=0, dx_l=0, dx_r=0, lean=0, hy=0, sy=0):
    """Draw one frame. (`lean` shifts the torso sideways, `hy` the head band.)"""
    w, h = canvas_size
    frame = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    # legs first, reaching under the torso, so the waist seam never opens up
    leg_y = PAD + hip - 2 + bob
    frame.alpha_composite(left, (PAD + dx_l, leg_y))
    frame.alpha_composite(right, (PAD + cx + dx_r, leg_y))
    # torso on top (optionally split again into head + shoulders for talking)
    if hy:
        head_h = max(2, int(hip * 0.45))
        frame.alpha_composite(torso.crop((0, 0, torso.width, head_h)), (PAD + lean, PAD + bob + hy))
        frame.alpha_composite(torso.crop((0, head_h, torso.width, torso.height)),
                              (PAD + lean, PAD + head_h + bob))
    else:
        frame.alpha_composite(torso, (PAD + lean, PAD + bob))
    _ = (figure, sy)
    return frame


def direction_frames(figure, torso, left, right, hip, cx, direction):
    """Returns the animation frames for one facing as a dict of lists."""
    canvas = (figure.width + PAD * 2, figure.height + PAD * 2)
    back = direction == "up"
    mirror = direction in ("left", "up")
    if back:
        figure, torso = shade_back(figure), shade_back(torso)
    # facing sideways: the whole figure leans 1px into the walk direction
    side_lean = 1 if direction == "right" else -1 if direction == "left" else 0

    def build(t, l, r, **kw):
        bob = kw.get("bob", 0)
        dx_l = kw.get("dx_l", 0)
        dx_r = kw.get("dx_r", 0)
        lean = kw.get("lean", 0) + side_lean
        hy = kw.get("hy", 0)
        frame = compose(canvas, figure, t, l, r, hip, cx,
                        bob=bob, dx_l=dx_l, dx_r=dx_r, lean=lean, hy=hy)
        if mirror:
            frame = frame.transpose(Image.FLIP_LEFT_RIGHT)
        return frame

    walk = []
    for dx_l, dx_r, bob in WALK_PHASES:
        # a lifted leg is shortened by one pixel so the stride reads as a step
        walk.append(build(torso, left, right, dx_l=dx_l, dx_r=dx_r, bob=bob))
    idle = []
    for _dx, bob in IDLE_PHASES:
        idle.append(build(torso, left, right, bob=bob))
    talk = []
    for hy, sway in TALK_PHASES:
        talk.append(build(torso, left, right, hy=hy, lean=sway))
    return {"walk": walk, "idle": idle, "talk": talk}


def build_sheet(path, name):
    img = Image.open(path).convert("RGBA")
    figure, torso, left, right, hip, cx = split(img)
    dirs = {d: direction_frames(figure, torso, left, right, hip, cx, d)
            for d in ("down", "left", "right", "up")}

    cell_w = figure.width + PAD * 2
    cell_h = figure.height + PAD * 2
    sheet = Image.new("RGBA", (cell_w * COLUMNS, cell_h * ROWS), (0, 0, 0, 0))

    layout = [
        ("walk", "down"), ("walk", "left"), ("walk", "right"), ("walk", "up"),
        ("idle", "down"), ("idle", "left"), ("idle", "right"), ("idle", "up"),
        ("talk", "down"), ("talk", "up"),
    ]
    for row, (anim, direction) in enumerate(layout):
        for col, frame in enumerate(dirs[direction][anim]):
            sheet.alpha_composite(frame, (col * cell_w, row * cell_h))
    return sheet, cell_w, cell_h


def main():
    os.makedirs(SHEET_DIR, exist_ok=True)
    made = []
    cells = []
    for name in NAMES:
        src = f"{NPC_DIR}/{name}.png"
        if not os.path.exists(src):
            print("skip, missing:", src)
            continue
        sheet, cw, ch = build_sheet(src, name)
        out = f"{SHEET_DIR}/{name}_sheet.png"
        sheet.save(out)
        made.append(out)
        cells.append((name, sheet, cw, ch))
        print(f"{name}: {sheet.width}x{sheet.height}  cell {cw}x{ch}")

    if "--preview" in sys.argv:
        path = sys.argv[sys.argv.index("--preview") + 1]
        zoom = 4
        margin = 8
        width = sum(c[1].width * zoom + margin for c in cells)
        height = max(c[1].height * zoom for c in cells) + 20
        prev = Image.new("RGBA", (width, height), (40, 44, 52, 255))
        x = 0
        for name, sheet, _cw, _ch in cells:
            big = sheet.resize((sheet.width * zoom, sheet.height * zoom), Image.NEAREST)
            prev.alpha_composite(big, (x, 0))
            x += big.width + margin
        prev.convert("RGB").save(path)
        print("preview:", path)
    print(f"{len(made)} sheets written to {SHEET_DIR}")


if __name__ == "__main__":
    main()
