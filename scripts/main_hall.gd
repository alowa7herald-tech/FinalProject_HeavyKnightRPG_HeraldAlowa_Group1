class_name MainHall
extends TileMapLayer
## Castle main hall for the awakening scene (40 x 23 tiles of 32 px = the 1280 x 720 screen).
## Tiles come from assets/tilesets/main_hall.tres (drawn by tools/make_hall_tileset.py);
## the layout is built here so it is easy to tweak. Atlas coords must match that script.

const COLS := 40
const ROWS := 23
const FLOOR_TOP := 5 # first floor row: rows 0-1 wall cap, 2-4 wall face
const RUNNER := [18, 21] # carpet columns (centred on screen x = 640)
const MOTIF_ROWS := [7, 18]
const DAIS := Rect2i(3, 5, 4, 3) # the King's platform: 2 rows of top + 1 row of front

const FLOOR := [Vector2i(0, 0), Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 0), Vector2i(2, 0)]
const FLOOR_SHADE_N := Vector2i(3, 0)
const FLOOR_SHADE_W := Vector2i(4, 0)
const FLOOR_SHADE_E := Vector2i(5, 0)
const CARPET_L := Vector2i(0, 1)
const CARPET_C := Vector2i(1, 1)
const CARPET_R := Vector2i(2, 1)
const CARPET_M := Vector2i(3, 1)
const DAIS_TOP := Vector2i(4, 1)
const DAIS_FRONT := Vector2i(5, 1)
const CAP := Vector2i(0, 2)
const CAP_EDGE := Vector2i(1, 2)
const FACE := [Vector2i(2, 2), Vector2i(3, 2), Vector2i(5, 2)] # top, brick, base
const BRICK_B := Vector2i(4, 2)
const SIDE_W := Vector2i(6, 2)
const SIDE_E := Vector2i(7, 2)
const TORCH := Vector2i(8, 2)

# Windows and banners are mirrored left/right; the door sits on the centre line.
const WINDOW_COLS := [4, 8]
const BANNER_COL := 15
const DOOR_COL := 18
const TORCH_COL := 13

## Screen x of each window's centre; the sunbeams in ceremony.gd start here.
static func window_xs() -> Array[float]:
	var xs: Array[float] = []
	for c in WINDOW_COLS:
		xs.append((c + 1) * 32.0)
		xs.append((COLS - 1 - c) * 32.0)
	return xs


func _ready() -> void:
	for y in ROWS:
		for x in COLS:
			set_cell(Vector2i(x, y), 0, _tile_at(x, y))
	for y in DAIS.size.y:
		for x in DAIS.size.x:
			set_cell(DAIS.position + Vector2i(x, y), 0, DAIS_FRONT if y == DAIS.size.y - 1 else DAIS_TOP)
	for c in WINDOW_COLS:
		_stamp(Vector2i(c, 2), Vector2i(0, 3), Vector2i(2, 3))
		_stamp(Vector2i(COLS - 2 - c, 2), Vector2i(0, 3), Vector2i(2, 3))
	_stamp(Vector2i(BANNER_COL, 2), Vector2i(2, 3), Vector2i(2, 3))
	_stamp(Vector2i(COLS - 2 - BANNER_COL, 2), Vector2i(2, 3), Vector2i(2, 3))
	_stamp(Vector2i(DOOR_COL, 2), Vector2i(4, 3), Vector2i(4, 3))
	set_cell(Vector2i(TORCH_COL, 3), 0, TORCH)
	set_cell(Vector2i(COLS - 1 - TORCH_COL, 3), 0, TORCH)


func _tile_at(x: int, y: int) -> Vector2i:
	if x == 0 or x == COLS - 1:
		return CAP
	if y < 2:
		return CAP if y == 0 else CAP_EDGE
	if y < FLOOR_TOP:
		if y == 3:
			return FACE[1] if x % 2 == 0 else BRICK_B
		return FACE[0] if y == 2 else FACE[2]
	if x >= RUNNER[0] and x <= RUNNER[1]:
		if x == RUNNER[0]:
			return CARPET_L
		if x == RUNNER[1]:
			return CARPET_R
		return CARPET_M if y in MOTIF_ROWS else CARPET_C
	if y >= ROWS - 2:
		return CAP
	if x == 1:
		return SIDE_W
	if x == COLS - 2:
		return SIDE_E
	if y == FLOOR_TOP:
		return FLOOR_SHADE_N
	if x == 2:
		return FLOOR_SHADE_W
	if x == COLS - 3:
		return FLOOR_SHADE_E
	return FLOOR[(x * 7 + y * 13) % FLOOR.size()]


## Places a block of 1x1 tiles that together make one big prop (window, banner, door).
func _stamp(cell: Vector2i, atlas: Vector2i, size: Vector2i) -> void:
	for dy in size.y:
		for dx in size.x:
			set_cell(cell + Vector2i(dx, dy), 0, atlas + Vector2i(dx, dy))
