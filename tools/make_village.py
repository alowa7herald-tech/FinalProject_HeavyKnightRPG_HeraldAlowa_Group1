"""Regenerates scenes/village.tscn and scripts/village_ground.gd with a planned layout.
Run from the project root:  python3 tools/make_village.py  [--preview preview.png]
Single source of truth for roads/plaza: ROADS below (also written into village_ground.gd)."""
import math, random, re, sys, os
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD_PATH = f"{ROOT}/scenes/village.tscn"
old = open(OLD_PATH).read()
if os.path.exists(f"{ROOT}/scenes/village.tscn.orig"):   # regenerate from the untouched original
    old = open(f"{ROOT}/scenes/village.tscn.orig").read()
else:
    open(f"{ROOT}/scenes/village.tscn.orig", "w").write(old)

rng = random.Random(11)
MAP = (-1700, -1300, 1700, 1300)          # x0, y0, x1, y1
PLAZA = (0, 215, 330, 190)                # cx, cy, rx, ry
CORE = (-1280, -560, 1280, 1110)          # village core; forest outside

# ---- roads: (centre line, half-width) ----
ROADS = [
    ([(-1290, 50), (-700, 70), (-300, 55), (0, 60), (300, 55), (700, 72), (1290, 50)], 62),
    ([(-1150, 775), (-600, 765), (0, 772), (600, 764), (1150, 775)], 48),
    ([(0, 380), (0, 600), (10, 772), (-10, 900), (-70, 1050), (-110, 1170)], 58),
]

def sz(rel):
    return Image.open(f"{ROOT}/assets/{rel}").size

# ---- sprite catalogue: key -> (path, scale) ----
SZ = {}
def reg(key, rel):
    SZ[key] = (rel, sz(rel))
    return key

# ---- buildings: name, texture, scale, x, bottom-y ----
BUILD = [
    ("GuildHall", "guild_hall", 0.85, 0, -20),
    ("WeaversCottage", "wood_house_3", 0.80, -500, -10),
    ("MillersCottage", "brick_house_2", 0.95, -910, -5),
    ("PottersHouse", "brick_house_3", 0.80, 500, -10),
    ("Storehouse", "wood_warehouse_2", 0.95, 930, -5),
    ("LanternInn", "brick_house_3", 0.90, -900, 700),
    ("WestCottage", "wood_house_1", 1.10, -470, 700),
    ("EastCottage", "brick_house_1", 1.10, 470, 700),
    ("Workshop", "brick_warehouse_2", 0.95, 930, 700),
]
for _, t, *_ in BUILD:
    reg(t, f"village/structures/{t}.png")

NPC_POS = {
    "Guildmaster": (115, 48), "Watchman": (140, 1000), "ErrandBoy": (180, 262),
    "Midwife": (-395, 775), "TavernCook": (-815, 772), "Potter": (575, 52),
    "Weaver": (-415, 55), "Ferryman": (1235, 145), "Tinker": (870, 776), "OldMan": (-1175, 132),
}
PLAYER_START = (-20, 985)
GATE_POS = (-110, 1125)

# ---------------------------------------------------------------- helpers
def seg_dist(p, a, b):
    ax, ay = a; bx, by = b; px, py = p
    dx, dy = bx - ax, by - ay
    t = 0 if dx == dy == 0 else max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(px - ax - t * dx, py - ay - t * dy)

def road_clear(x, y):   # distance beyond road edge (negative = on road)
    best = 1e9
    for pts, hw in ROADS:
        for a, b in zip(pts, pts[1:]):
            best = min(best, seg_dist((x, y), a, b) - hw)
    ex = (x - PLAZA[0]) / PLAZA[2]; ey = (y - PLAZA[1]) / PLAZA[3]
    best = min(best, (math.hypot(ex, ey) - 1.0) * min(PLAZA[2], PLAZA[3]))
    return best

RECTS = []   # blocked boxes (x0, y0, x1, y1)
for n, t, s, x, b in BUILD:
    w, h = SZ[t][1]
    RECTS.append((x - w * s / 2 - 60, b - h * s - 20, x + w * s / 2 + 60, b + 90))
MEADOW = (-1170, 815, 1170, 1000)          # open meadow south of the lane, behind the fence
RECTS.append((MEADOW[0], MEADOW[1], MEADOW[2], MEADOW[3]))
RECTS.append((-190, 120, 190, 330))    # keep the plaza clear of trees

def in_rect(x, y, m=0):
    return any(r[0] - m < x < r[2] + m and r[1] - m < y < r[3] + m for r in RECTS)

def in_core(x, y):
    return CORE[0] < x < CORE[2] and CORE[1] < y < CORE[3]

def core_dist(x, y):
    dx = max(CORE[0] - x, 0, x - CORE[2]); dy = max(CORE[1] - y, 0, y - CORE[3])
    return math.hypot(dx, dy)

# ---------------------------------------------------------------- emitters
SHAPES = {}
def shape(w, h):
    key = f"s_{int(round(w))}x{int(round(h))}"
    SHAPES[key] = (round(w, 1), round(h, 1))
    return key

PREVIEW = []   # (rel, x, y_bottom, scale, flip)
def static_sprite(parent_path, rel_key, s, flip, col, col_at):
    rel, (w, h) = SZ[rel_key]
    sw, sh = w * s, h * s
    o = f'[node name="Sprite2D" type="Sprite2D" parent="{parent_path}"]\ntexture_filter = 1\nposition = Vector2({-sw / 2:.2f}, {-sh + 4:.2f})\n'
    if abs(s - 1) > 1e-3:
        o += f"scale = Vector2({s:.3f}, {s:.3f})\n"
    if flip:
        o += "flip_h = true\n"
    o += f'texture = ExtResource("T_{rel_key}")\ncentered = false\n\n'
    if col:
        sid = shape(*col)
        o += (f'[node name="Body" type="StaticBody2D" parent="{parent_path}"]\n\n'
              f'[node name="CollisionShape2D" type="CollisionShape2D" parent="{parent_path}/Body"]\n'
              f'position = Vector2({col_at[0]}, {col_at[1]})\nshape = SubResource("{sid}")\n\n')
    return o

NODES = []
COUNT = {"tree": 0, "prop": 0, "decor": 0}
def prop(name, key, x, y, s, col=None, flip=False, group=""):
    rel, (w, h) = SZ[key]
    NODES.append(f'[node name="{name}" type="Node2D" parent="World"]\nposition = Vector2({x:.1f}, {y:.1f})\n\n')
    NODES.append(static_sprite(f"World/{name}", key, s, flip, col, (0, -8)))
    PREVIEW.append((rel, x, y, s, flip))
    COUNT["prop"] += 1

def prop_reg(key, rel):
    reg(key, rel)

for k, r in {"lantern": "forest/lantern.png", "crate_small": "forest/crate_small.png", "crate_big": "forest/crate_big.png",
             "barrel": "forest/barrel.png", "sign": "forest/sign.png", "log": "forest/log.png",
             "fence_a": "forest/fence_a.png", "fence_b": "forest/fence_b.png", "rock_big": "forest/rock_big.png",
             "rock_1": "forest/rock_1.png", "rock_2": "forest/rock_2.png", "bush_small": "forest/bush_small.png",
             "pine": "forest/pine.png", "tree_big_0": "forest/tree_big_0.png", "tree_big_1": "forest/tree_big_1.png",
             "tree_big_2": "forest/tree_big_2.png", "tree_mid_0": "forest/tree_mid_0.png",
             "bush_tree_0": "forest/bush_tree_0.png", "bush_tree_1": "forest/bush_tree_1.png",
             "well": "village/village_well.png"}.items():
    reg(k, r)
DECOR_KEYS = []
for n in ["flowers_0", "flowers_1", "flowers_2", "flowers_3", "flowers_4", "flowers_5", "tuft_0", "tuft_1", "tuft_2",
          "tuft_3", "tuft_4", "tuft_5", "tuft_6", "grass_a"]:
    reg(n, f"forest/{n}.png"); DECOR_KEYS.append(n)

# ------------------------------------------------------------ buildings
for name, t, s, x, b in BUILD:
    w, h = SZ[t][1]; sw, sh = w * s, h * s
    m = re.search(r'\[node name="%s" type="Node2D" parent="World" groups=\["village_building"\]\]\n(.*?)\n\n' % name, old, re.S).group(1)
    keep = "\n".join(l for l in m.split("\n") if l.startswith(("display_name", "description", "is_guild")))
    NODES.append(f'[node name="{name}" type="Node2D" parent="World" groups=["village_building"]]\n'
                 f'position = Vector2({x:.2f}, {b:.2f})\nscript = ExtResource("building")\n{keep}\n\n')
    NODES.append(static_sprite(f"World/{name}", t, s, False, (sw * 0.72, 38), (0, -18)))
    if name != "GuildHall":
        dn = re.search(r'display_name = "([^"]+)"', keep).group(1)
        NODES.append(f'[node name="NameLabel" type="Label" parent="World/{name}"]\noffset_left = -140.0\noffset_top = {-sh * 0.36:.1f}\n'
                     f'offset_right = 140.0\noffset_bottom = {-sh * 0.36 + 24:.1f}\n'
                     'theme_override_colors/font_color = Color(1, 0.93, 0.72, 1)\ntheme_override_colors/font_outline_color = Color(0.1, 0.06, 0.03, 1)\n'
                     'theme_override_constants/outline_size = 5\ntheme_override_fonts/font = ExtResource("font")\ntheme_override_font_sizes/font_size = 17\n'
                     f'text = "{dn}"\nhorizontal_alignment = 1\nmouse_filter = 2\n\n')
    if name == "GuildHall":
        NODES.append(
            f'[node name="GuildSign" type="Label" parent="World/GuildHall"]\noffset_left = -160.0\noffset_top = {-sh - 34:.1f}\n'
            f'offset_right = 160.0\noffset_bottom = {-sh - 6:.1f}\n'
            'theme_override_colors/font_color = Color(0.98, 0.87, 0.62, 1)\n'
            'theme_override_colors/font_outline_color = Color(0.12, 0.08, 0.04, 1)\n'
            'theme_override_constants/outline_size = 6\ntheme_override_fonts/font = ExtResource("font")\n'
            'theme_override_font_sizes/font_size = 24\ntext = "ADVENTURERS\' GUILD"\nhorizontal_alignment = 1\nmouse_filter = 2\n\n')
    PREVIEW.append((SZ[t][0], x, b, s, False))
    # door stoop connects building to its street
    ROADS.append(([(x, b - 4), (x, 60 if b < 300 else 772)], 30))

# ------------------------------------------------------------- well
WELL_S = 1.6
NODES.append('[node name="VillageWell" type="Node2D" parent="World"]\nposition = Vector2(0, 215)\n\n')
NODES.append(static_sprite("World/VillageWell", "well", WELL_S, False, (104, 44), (0, -20)))
PREVIEW.append((SZ["well"][0], 0, 215, WELL_S, False))

# ------------------------------------------------------------- NPCs
npc_sections = {}
cur = None
for part in re.split(r"\n\n(?=\[node )", old):
    hm = re.match(r'\[node name="([^"]+)" type="[^"]+" parent="([^"]*)"', part)
    if not hm:
        hm2 = re.match(r'\[node name="([^"]+)" parent="([^"]*)"', part)
        if not hm2: continue
        hm = hm2
    nm, par = hm.group(1), hm.group(2)
    if par == "World": cur = nm
    if cur in NPC_POS and (par == "World" or par.startswith(f"World/{cur}")):
        npc_sections.setdefault(cur, []).append(part)
for nm, (x, y) in NPC_POS.items():
    parts = npc_sections[nm]
    parts[0] = re.sub(r"position = Vector2\([^)]*\)", f"position = Vector2({x:.2f}, {y:.2f})", parts[0], count=1)
    NODES.append("\n\n".join(parts) + "\n\n")

# ------------------------------------------------------------ props
n_prop = [0]
def P(key, x, y, s, col=None, flip=False):
    prop(f"Prop{n_prop[0]:02d}", key, x, y, s, col, flip)
    n_prop[0] += 1
    RECTS.append((x - 40, y - 60, x + 40, y + 30))

def lantern(x, y): P("lantern", x, y, 0.95, (20, 12), x > 0)   # art has the lamp on the right: turn it toward the centre road
def crate(x, y, big=False, flip=None): flip = rng.random() < 0.5 if flip is None else flip; P("crate_big" if big else "crate_small", x, y, 0.8, (54 if big else 44, 24), flip)
def barrel(x, y): P("barrel", x, y, 0.85, (34, 18), rng.random() < 0.5)
def sign(x, y, flip=False): P("sign", x, y, 0.95, (20, 12), flip)

# street lights: main street south edge, south lane north edge, plaza, gate
for x in (-1000, -700, -245, 245, 700, 1000): lantern(x, 148)
for x in (-670, -200, 200, 670): lantern(x, 724)
for x in (-250, 250): lantern(x, 340)
for x in (-100, 100): lantern(x, 1010)
# clutter belongs to buildings, not scattered
crate(1100, 42, True); crate(1148, 62); barrel(1066, 70)            # Storehouse
crate(1105, 735, True); barrel(1060, 745); barrel(1100, 790)         # Workshop
barrel(-742, 742); crate(-770, 770)                                  # Inn
barrel(-92, 300); crate(80, 310, True)                               # market corner of the plaza
P("log", 1185, 845, 0.9, (90, 18)); P("log", 1215, 880, 0.9, (90, 18), True)
P("rock_big", -1220, 905, 0.9, (110, 36)); P("rock_1", 1160, 975, 0.8, (80, 26)); P("rock_2", -640, 1040, 0.8, (48, 22))
P("rock_big", 1230, -520, 0.9, (110, 36))

# linear fences beside the paths: one long run along the lane's south side (gap for the gate road),
# short runs framing both ends of the main street, and rocks closing the street ends
def fence_run(x_from, x_to, y, skip=None):
    i = 0
    x = x_from
    while x <= x_to:
        if not (skip and skip[0] < x < skip[1]):
            P("fence_a" if i % 2 else "fence_b", x, y, 0.85, (96, 10))
        x += 100; i += 1
fence_run(-1150, 1150, 842, skip=(-110, 110))
for y in (138, -22):
    fence_run(1110, 1290, y); fence_run(-1290, -1110, y)
for sx in (-1355, 1355):
    P("rock_big", sx, 40, 0.9, (110, 36)); P("rock_big", sx, 118, 0.9, (110, 36), sx < 0)

# sign boards with text (directions)
def board(x, y, text, flip=False):
    nm = f"Prop{n_prop[0]:02d}"
    sign(x, y, flip)
    NODES.append(f'[node name="Label" type="Label" parent="World/{nm}"]\noffset_left = -150.0\noffset_top = -112.0\noffset_right = 150.0\noffset_bottom = -52.0\n'
                 'theme_override_colors/font_color = Color(1, 0.93, 0.72, 1)\ntheme_override_colors/font_outline_color = Color(0.1, 0.06, 0.03, 1)\n'
                 'theme_override_constants/outline_size = 6\ntheme_override_fonts/font = ExtResource("font")\ntheme_override_font_sizes/font_size = 16\n'
                 f'text = "{text}"\nhorizontal_alignment = 1\nvertical_alignment = 2\nmouse_filter = 2\n\n')
board(-365, 160, "WEST\\nWeaver, Miller, Inn", True)
board(365, 160, "EAST\\nPotter, Storehouse, Workshop")
board(100, 420, "NORTH: Adventurers' Guild\\nSOUTH: Gate to the forest")
board(98, 1065, "SOUTH GATE\\nWhispering Woods")

# ------------------------------------------------------------ trees
TREES = [("pine", 0.95, 4), ("tree_big_0", 0.95, 4), ("tree_big_1", 0.95, 4), ("tree_big_2", 0.85, 3),
         ("tree_mid_0", 1.05, 3), ("bush_tree_0", 0.9, 1), ("bush_tree_1", 0.9, 1)]
placed = []
def tree(x, y):
    key, s, _ = rng.choices(TREES, weights=[t[2] for t in TREES])[0]
    s *= rng.uniform(0.92, 1.08)
    w, h = SZ[key][1]
    prop(f"Tree{COUNT['tree']:03d}", key, x, y, s, (max(26, w * s * 0.2), 16), rng.random() < 0.5)
    COUNT["tree"] += 1
    placed.append((x, y))

for x, y in [(1235, 500), (-1235, 480), (-720, 1010), (720, 1040), (-1240, 160 + 90), (1240, 270)]:
    if road_clear(x, y) > 80 and not in_rect(x, y): tree(x, y)

tries = 0
while tries < 14000:
    tries += 1
    x = rng.uniform(MAP[0] + 40, MAP[2] - 40); y = rng.uniform(MAP[1] + 60, MAP[3] - 20)
    if in_core(x, y) or in_rect(x, y, 40): continue
    if road_clear(x, y) < 95: continue
    gap = 170 if core_dist(x, y) < 160 else 112
    if any((x - a) ** 2 + (y - b) ** 2 < gap * gap for a, b in placed): continue
    tree(x, y)

# ---------------------------------------------------------- ground decor
DEC = []
def decor_at(x, y, k=None):
    k = k or rng.choice(DECOR_KEYS)
    if road_clear(x, y) < 14 or in_rect(x, y, -20) and False: return
    for r in RECTS[:len(BUILD)]:
        if r[0] + 40 < x < r[2] - 40 and r[1] < y < r[3] - 70: return
    DEC.append((k, x, y, rng.uniform(0.62, 0.85)))

def cluster(cx, cy, n, spread):
    for _ in range(n):
        a = rng.uniform(0, 6.283); d = rng.uniform(0, spread)
        decor_at(cx + math.cos(a) * d, cy + math.sin(a) * d * 0.6)

for n, t, s, x, b in BUILD:
    w = SZ[t][1][0] * s
    cluster(x - w / 2 - 22, b + 6, 4, 38); cluster(x + w / 2 + 22, b + 6, 4, 38)
for _ in range(46):                               # meadow behind the fence
    decor_at(rng.uniform(MEADOW[0] + 40, MEADOW[2] - 40), rng.uniform(MEADOW[1] + 50, MEADOW[3] - 20), rng.choice(DECOR_KEYS))
for pts, hw in ROADS[:3]:                         # verges
    for a, b in zip(pts, pts[1:]):
        d = math.hypot(b[0] - a[0], b[1] - a[1]); n = int(d / 150)
        for i in range(n):
            t = (i + rng.random()) / max(n, 1)
            px, py = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            side = rng.choice((-1, 1)); off = hw + rng.uniform(22, 70)
            if rng.random() < 0.6: decor_at(px, py + side * off, rng.choice(DECOR_KEYS[6:]))
for _ in range(90):                               # open fields and forest floor
    x = rng.uniform(MAP[0] + 30, MAP[2] - 30); y = rng.uniform(MAP[1] + 60, MAP[3] - 30)
    if road_clear(x, y) > 30 and not in_rect(x, y, 10):
        decor_at(x, y, rng.choice(DECOR_KEYS[6:]))

# ------------------------------------------------------------- assemble
x0, y0, x1, y1 = MAP
mapw, maph = x1 - x0, y1 - y0
head_ext = [l for l in old.split("\n") if l.startswith("[ext_resource") and not re.search(r'id="(house_|forest_)', l)]
for k, (rel, _) in SZ.items():
    if k in ("well",): continue
    if not k.startswith(("flowers", "tuft", "grass_a")) or True:
        head_ext.append(f'[ext_resource type="Texture2D" path="res://assets/{rel}" id="T_{k}"]')
# the old well texture id is "well"; keep an alias for the new naming
head_ext = [l for l in head_ext if 'id="well"' not in l] + ['[ext_resource type="Texture2D" path="res://assets/village/village_well.png" id="T_well"]']
head_ext = list(dict.fromkeys(head_ext))

subs = []
for sid, (w, h) in SHAPES.items():
    subs.append(f'[sub_resource type="RectangleShape2D" id="{sid}"]\nsize = Vector2({w}, {h})\n')
for nm in ("shape_npc",):
    m = re.search(r'\[sub_resource type="RectangleShape2D" id="%s"\]\nsize = [^\n]*\n' % nm, old)
    subs.append(m.group(0))
subs.append(f'[sub_resource type="RectangleShape2D" id="wall_vertical"]\nsize = Vector2(60, {maph})\n')
subs.append(f'[sub_resource type="RectangleShape2D" id="wall_horizontal"]\nsize = Vector2({mapw}, 60)\n')

body = []
body.append('[node name="BrackenfallVillage" type="Node2D"]\nscript = ExtResource("village")\n\n')
body.append('[node name="Ground" type="Node2D" parent="."]\ntexture_filter = 1\ntexture_repeat = 2\nscript = ExtResource("ground")\n\n')
for i, (k, x, y, s) in enumerate(DEC):
    body.append(f'[node name="GroundDecor{i:03d}" type="Sprite2D" parent="Ground"]\nposition = Vector2({x:.1f}, {y:.1f})\n'
                f'scale = Vector2({s:.2f}, {s:.2f})\ntexture = ExtResource("T_{k}")\n\n')
COUNT["decor"] = len(DEC)
body.append('[node name="World" type="Node2D" parent="."]\ny_sort_enabled = true\n\n')
body.append(f'[node name="Player" parent="World" instance=ExtResource("player")]\nposition = Vector2({PLAYER_START[0]}, {PLAYER_START[1]})\n\n')
body.append(f'[node name="VillageCamera" type="Camera2D" parent="World/Player"]\noffset = Vector2(0, -235)\nzoom = Vector2(0.7, 0.7)\n'
            f'limit_left = {x0}\nlimit_top = {y0}\nlimit_right = {x1}\nlimit_bottom = {y1}\n'
            'position_smoothing_enabled = true\nposition_smoothing_speed = 7.0\n\n')
body += NODES
for nm, (px, py, sx) in {"WestWall": (x0, 0, "wall_vertical"), "EastWall": (x1, 0, "wall_vertical"),
                         "NorthWall": (0, y0, "wall_horizontal"), "SouthWall": (0, y1, "wall_horizontal")}.items():
    body.append(f'[node name="{nm}" type="StaticBody2D" parent="World"]\nposition = Vector2({px}, {py})\n\n'
                f'[node name="CollisionShape2D" type="CollisionShape2D" parent="World/{nm}"]\nshape = SubResource("{sx}")\n\n')
tail = old[old.index('[node name="GoldHUD"'):]
out = "[gd_scene format=3]\n\n" + "\n".join(head_ext) + "\n\n" + "\n".join(subs) + "\n" + "".join(body) + tail
open(OLD_PATH, "w").write(out)

# ------------------------------------------------------ ground script
def v(p): return f"Vector2({p[0]}, {p[1]})"
roads_gd = ",\n\t".join("{\"p\": [%s], \"w\": %d}" % (", ".join(v(p) for p in pts), hw) for pts, hw in ROADS)
gd = f'''@tool
extends Node2D
## Generated by tools/make_village.py. Grass, then roads and the plaza drawn from the project's dirt art.
const GRASS: Texture2D = preload("res://assets/forest/grass_0.png")
const DIRT: Texture2D = preload("res://assets/forest/dirt_0.png")
const MAP_RECT := Rect2({x0}, {y0}, {mapw}, {maph})
const PLAZA_C := Vector2({PLAZA[0]}, {PLAZA[1]})
const PLAZA_R := Vector2({PLAZA[2]}, {PLAZA[3]})
var roads: Array = [
\t{roads_gd}
]

func _draw() -> void:
\tdraw_texture_rect(GRASS, MAP_RECT, true, Color(0.91, 0.96, 0.83))
\tvar shapes: Array = []   # [polygon, extra-width]
\tfor r in roads:
\t\tfor poly in Geometry2D.offset_polyline(PackedVector2Array(r["p"]), float(r["w"]), Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
\t\t\tshapes.append(poly)
\tvar plaza := PackedVector2Array()
\tfor i in 56:
\t\tvar a := TAU * i / 56.0
\t\tplaza.append(PLAZA_C + Vector2(cos(a) * PLAZA_R.x, sin(a) * PLAZA_R.y))
\tshapes.append(plaza)
\t# darker rim first (grown outline), then the lighter fill, so overlapping roads merge cleanly
\tfor s in shapes:
\t\tfor g in Geometry2D.offset_polygon(s, 9.0, Geometry2D.JOIN_ROUND):
\t\t\t_dirt(g, Color(0.55, 0.40, 0.28))
\tfor s in shapes:
\t\t_dirt(s, Color(0.98, 0.9, 0.78))

func _dirt(poly: PackedVector2Array, tint: Color) -> void:
\tif poly.size() < 3 or Geometry2D.triangulate_polygon(poly).is_empty():
\t\treturn
\tvar uv := PackedVector2Array()
\tfor p in poly:
\t\tuv.append(p / DIRT.get_size())
\tdraw_colored_polygon(poly, tint, uv, DIRT)
'''
open(f"{ROOT}/scripts/village_ground.gd", "w").write(gd)
print("trees", COUNT["tree"], "props", COUNT["prop"], "decor", COUNT["decor"], "bytes", len(out))

# --------------------------------------------------------------- preview
if "--preview" in sys.argv:
    path = sys.argv[sys.argv.index("--preview") + 1]
    S = 0.5
    W, H = int(mapw * S), int(maph * S)
    img = Image.new("RGBA", (W, H), (70, 140, 60, 255))
    from PIL import ImageDraw
    d = ImageDraw.Draw(img)
    def P_(p): return ((p[0] - x0) * S, (p[1] - y0) * S)
    for pts, hw in ROADS:
        for a, b in zip(pts, pts[1:]):
            d.line([P_(a), P_(b)], fill=(200, 160, 110, 255), width=int(hw * 2 * S))
        for p in pts:
            r = hw * S; c = P_(p); d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], fill=(200, 160, 110, 255))
    c = P_((PLAZA[0], PLAZA[1])); d.ellipse([c[0] - PLAZA[2] * S, c[1] - PLAZA[3] * S, c[0] + PLAZA[2] * S, c[1] + PLAZA[3] * S], fill=(190, 150, 105, 255))
    for k, x, y, s in DEC:
        im = Image.open(f"{ROOT}/assets/{SZ[k][0]}").convert("RGBA"); im = im.resize((max(1, int(im.width * s * S)), max(1, int(im.height * s * S))))
        img.alpha_composite(im, (int((x - x0) * S - im.width / 2), int((y - y0) * S - im.height / 2)))
    for rel, x, y, s, flip in sorted(PREVIEW, key=lambda t: t[2]):
        im = Image.open(f"{ROOT}/assets/{rel}").convert("RGBA")
        im = im.resize((max(1, int(im.width * s * S)), max(1, int(im.height * s * S))))
        if flip: im = im.transpose(Image.FLIP_LEFT_RIGHT)
        img.alpha_composite(im, (int((x - x0) * S - im.width / 2), int((y - y0) * S - im.height + 4 * S)))
    for nm, (x, y) in NPC_POS.items():
        c = P_((x, y)); d.ellipse([c[0] - 6, c[1] - 14, c[0] + 6, c[1]], fill=(255, 255, 0, 255))
    c = P_(PLAYER_START); d.ellipse([c[0] - 7, c[1] - 16, c[0] + 7, c[1]], fill=(255, 0, 0, 255))
    c = P_(GATE_POS); d.ellipse([c[0] - 60 * S, c[1] - 60 * S, c[0] + 60 * S, c[1] + 60 * S], outline=(0, 0, 255, 255), width=2)
    img.convert("RGB").save(path)
