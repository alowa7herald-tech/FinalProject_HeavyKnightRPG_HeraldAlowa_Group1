class_name Ceremony
extends Node2D
## Morning ceremony dressing for the awakening scene: sunbeams through the
## main-hall windows, the King on his dais and a court watching the ritual.
## People are drawn from code (no art files needed); swap make_person() for
## real sprites whenever you have them.

const KING_TEX := preload("res://assets/characters/king_sheet.png")
const KING_CELL := Vector2(76, 134) # 4 breathing frames side by side (tools/make_court_sprites.py)

# Positions follow the MainHall layout (scenes/main_hall.gd). Tweak here if something looks off in-game.
const KING_POS := Vector2(160, 153) # on the left dais, under the first window
const CROWD_CENTER_X := 640.0 # same axis as the magic circle and the wizard
## Half-width of the clear strip around the ritual. The circle, sparks, burst and flash all stay
## inside it (awakening.gd asserts that) and nobody from the court may stand in it (asserted below).
const RITUAL_HALF_W := 230.0
const WING_DIST := [400.0, 455.0, 510.0] # crowd columns, distance from the centre line
# SpriteCook sheet: 3x2 grid on a white background (guard is the 3rd figure).
# Missing file = the code-drawn placeholder people are used instead.
const SHEET := "res://assets/characters/spectators.png"
const SHEET_GRID := Vector2i(3, 2)
const PERSON_H := 108.0 # on-screen height of everyone, in pixels
# Pillars cut from castle.png by tools/cut_pillars.py: [file, centre x, base y] on screen.
# They are standalone sprites so people can stand behind or in front of them (y-sort).
const PILLARS := [["pillar_l1", 365, 320], ["pillar_l2", 365, 510], ["pillar_r1", 915, 320], ["pillar_r2", 915, 510]]
const PILLAR_SCALE := 0.85
const PILLAR_PATH := "res://assets/characters/%s.png"
const SUN := Color(1.0, 0.88, 0.55)

# Scattered court: the prince comes back to the hall after the audience (see `scattered`).
# court_walk.png: one row per figure of the crowd sheet, columns 0-3 = walk, 4-7 = talk.
const WALK_SHEET := "res://assets/characters/court_walk.png"
const WALK_CELL := Vector2i(62, 128)
const FIG_H := [109, 107, 124, 116, 111, 112] # figure heights in that sheet (the guard is row 2)
const ROAM := Rect2(70, 290, 1140, 360) # floor the court may use
const WIZARD_SPOT := Rect2(560, 215, 160, 175) # kept clear, the Royal Wizard stands here
const WALK_SPEED := 34.0
const GROUP_SIZES := [2, 3, 2, 3, 2] # talking groups
const LONERS := 7 # civilians strolling alone
# The two guards never roam: they stand either side of the throne-room door (door spans x 576-704, wall base y 160).
const DOOR_GUARDS := [Vector2(532, 192), Vector2(748, 192)] # feet
const GUARD_TEX := ["res://assets/characters/guard_left.png", "res://assets/characters/guard_right.png"] # SpriteCook
const GROUP_OFFSETS := {
	2: [Vector2(-26, 0), Vector2(26, 0)],
	3: [Vector2(-34, 4), Vector2(34, 4), Vector2(0, -24)],
}
const CHATTER := [
	"A Heavy Knight, truly?", "Did you see the circle turn red?", "The prince looked so shaken.",
	"His Majesty will not be pleased.", "Even the Wizard was stunned.", "Such a strange omen...",
	"Keep your voice down!", "What will the King do?", "I have never seen the like.",
	"Poor boy... a Heavy Knight.", "A dark day for the crown.", "Hush, the guards are near.",
]
# Recolours robes: hue-shifts saturated pixels but leaves skin, hair, gold trim, brown and grey/white alone.
const RECOLOR := """
shader_type canvas_item;
uniform float shift = 0.0;
vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}
vec3 hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 h = rgb2hsv(c.rgb);
	if (h.y > 0.3 && (h.x < 0.03 || h.x > 0.17)) h.x = fract(h.x + shift);
	COLOR = vec4(hsv2rgb(h), c.a);
}
"""
const HUE_SHIFTS := [0.0, 0.12, 0.25, 0.4, 0.55, 0.7, 0.85]

const SKIN := [Color("f1c9a0"), Color("d9a577"), Color("a8714a"), Color("6e4630")]
const ROBES := [Color("8c1c2b"), Color("27407a"), Color("2f6b46"), Color("5b2f7d"), Color("b8862b"), Color("55606b")]
const HAIR := [Color("2a1b12"), Color("5a3a22"), Color("c9a24a"), Color("b9b9b9")]

var rng := RandomNumberGenerator.new()
var people: Array[Sprite2D] = []
var sheet: Array[Texture2D] = []
var shadow_tex: GradientTexture2D
var recolor_shader: Shader

## Set before add_child: the court is scattered over the hall (groups chatting, the rest strolling), no King.
var scattered := false
var walk_tex: Texture2D
var walkers: Array[Dictionary] = []
var groups: Array[Dictionary] = []


func _ready() -> void:
	rng.seed = 7 # fixed so the court looks the same every run
	y_sort_enabled = true
	shadow_tex = _radial_texture()
	recolor_shader = Shader.new()
	recolor_shader.code = RECOLOR
	sheet = _load_sheet()
	if not scattered:
		_add_king()
	_add_pillars()
	if scattered:
		rng.randomize() # a different scatter every visit
		_add_scattered_court()
	else:
		_add_court()
	_add_door_guards()
	_add_sunbeams()


func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for p in people:
		p.position.y = p.get_meta("base_y") + sin(t * 1.6 + p.get_meta("phase")) * 0.8
	for w in walkers:
		_step_walker(w, delta, t)
	for g in groups:
		_step_group(g, delta, t)


## The court reacts (gasp and hop) when the ritual goes wrong / reveals the class.
func gasp() -> void:
	for p in people:
		var tw := create_tween()
		tw.tween_interval(rng.randf() * 0.3)
		var feet: float = -p.texture.get_height()
		tw.tween_property(p, "offset:y", feet - p.get_meta("hop"), 0.1)
		tw.tween_property(p, "offset:y", feet, 0.18)


# ---------------------------------------------------------------------------

func _add_king() -> void:
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", 5)
	for i in 4:
		var a := AtlasTexture.new()
		a.atlas = KING_TEX
		a.region = Rect2(i * KING_CELL.x, 0, KING_CELL.x, KING_CELL.y)
		frames.add_frame("default", a)
	var king := AnimatedSprite2D.new()
	king.sprite_frames = frames
	king.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	king.position = KING_POS
	add_child(king)
	king.play("default")


func _add_pillars() -> void:
	var hall := get_parent().get_node("Hall") as TileMapLayer
	for d in PILLARS:
		var tex := load(PILLAR_PATH % d[0]) as Texture2D
		var s := Sprite2D.new()
		s.texture = tex
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.centered = false
		s.offset = Vector2(-tex.get_width() / 2.0, -tex.get_height())
		s.scale = Vector2.ONE * PILLAR_SCALE
		s.modulate = hall.modulate # same morning tint
		s.position = Vector2(d[1], d[2]) # base of the pillar
		add_child(s)
		block(s.position, 60.0)


func _add_court() -> void:
	# The court stands in two wings, outside the ritual strip: some tucked beside the pillars (the guards stand at the door).
	# Mirrored around the ritual axis.
	for side in [-1, 1]:
		for row in 4:
			for col in 3:
				var dist: float = WING_DIST[col] - (row % 2) * 22.0 + rng.randf_range(-4, 4)
				_add_person(Vector2(CROWD_CENTER_X + side * dist, 300.0 + row * 62.0 + rng.randf_range(-4, 4)), false, side)
		for y in [350.0, 430.0, 525.0]: # beside the pillars: the pillar hides part of them
			_add_person(Vector2(PILLARS[0 if side < 0 else 2][1] + side * 46.0, y), false, side)


func _add_person(foot: Vector2, guard: bool, side: int) -> void:
	var tex: Texture2D
	if sheet.is_empty():
		tex = make_person(guard)
	elif guard:
		tex = sheet[mini(2, sheet.size() - 1)]
	else:
		tex = sheet[[0, 1, 3, 4, 5][rng.randi() % 5] % sheet.size()]

	var w := float(tex.get_width())
	var h := float(tex.get_height())
	var k := PERSON_H / h
	assert(absf(foot.x - CROWD_CENTER_X) - w * k / 2.0 >= RITUAL_HALF_W, "court member stands inside the ritual strip")
	var s := Sprite2D.new()
	s.texture = tex
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.centered = false
	s.offset = Vector2(-w / 2.0, -h) # feet sit on the position, so y-sort is by feet
	s.scale = Vector2(-k if side > 0 else k, k) # right-hand crowd is mirrored to face the left
	if not guard and not sheet.is_empty():
		var mat := ShaderMaterial.new()
		mat.shader = recolor_shader
		mat.set_shader_parameter("shift", HUE_SHIFTS[rng.randi() % HUE_SHIFTS.size()])
		s.material = mat
	s.position = foot
	s.set_meta("base_y", foot.y)
	s.set_meta("phase", rng.randf() * TAU)
	s.set_meta("hop", 9.0 / k) # a 9 px screen hop, in sprite pixels

	var shadow := Sprite2D.new()
	shadow.texture = shadow_tex
	shadow.modulate = Color(0, 0, 0, 0.4)
	shadow.show_behind_parent = true
	shadow.position = Vector2(0, -1)
	shadow.scale = Vector2(w * 0.9, w * 0.3) / 128.0 # glow texture is 128 px
	s.add_child(shadow)

	add_child(s)
	block(foot, 30.0)
	people.append(s)


func make_person(guard: bool) -> ImageTexture:
	var img := Image.create_empty(16, 24, false, Image.FORMAT_RGBA8) # transparent
	var skin: Color = SKIN[rng.randi() % SKIN.size()]
	var hair: Color = HAIR[rng.randi() % HAIR.size()]
	var body: Color = Color("8d97a3") if guard else ROBES[rng.randi() % ROBES.size()]
	var dark := body.darkened(0.35)
	var gold := Color("e0b84a")

	img.fill_rect(Rect2i(5, 21, 6, 3), Color("20161a")) # feet
	img.fill_rect(Rect2i(3, 10, 10, 11), body) # robe / armour
	img.fill_rect(Rect2i(2, 12, 2, 7), dark) # arms
	img.fill_rect(Rect2i(12, 12, 2, 7), dark)
	img.fill_rect(Rect2i(3, 15, 10, 1), gold if not guard else dark) # belt
	img.fill_rect(Rect2i(5, 3, 6, 7), skin) # head
	img.fill_rect(Rect2i(6, 6, 1, 1), Color("1a1216")) # eyes
	img.fill_rect(Rect2i(9, 6, 1, 1), Color("1a1216"))

	if guard:
		img.fill_rect(Rect2i(4, 1, 8, 5), Color("aab3bd")) # helmet
		img.fill_rect(Rect2i(14, 2, 1, 21), Color("5a3a22")) # spear shaft
		img.fill_rect(Rect2i(14, 0, 1, 3), Color("dfe5ea")) # spear tip
	else:
		img.fill_rect(Rect2i(5, 2, 6, 3), hair)
		if rng.randf() < 0.4:
			img.fill_rect(Rect2i(5, 1, 6, 1), gold) # circlet

	return ImageTexture.create_from_image(img)


func _add_sunbeams() -> void:
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for x in MainHall.window_xs():
		var w := 20.0
		var lean := signf(x - CROWD_CENTER_X) * 80.0 # leans away from the ritual, so light never crosses it
		var top := Color(SUN.r, SUN.g, SUN.b, 0.32)
		var bottom := Color(SUN.r, SUN.g, SUN.b, 0.0)
		var beam := Polygon2D.new()
		beam.polygon = PackedVector2Array([
			Vector2(x - w, 70), Vector2(x + w, 70),
			Vector2(x + w + lean, 470), Vector2(x - w + lean, 470)])
		beam.vertex_colors = PackedColorArray([top, top, bottom, bottom])
		beam.material = add_mat
		beam.z_index = 10 # light falls over the people
		add_child(beam)

		# Slow shimmer, each beam on its own timing.
		var tw := create_tween().set_loops()
		tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		var dur := rng.randf_range(2.5, 4.0)
		tw.tween_property(beam, "modulate:a", 0.6, dur)
		tw.tween_property(beam, "modulate:a", 1.0, dur)


func _radial_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 128
	t.height = 128
	return t


## Cuts the SpriteCook sheet into one trimmed texture per figure.
func _load_sheet() -> Array[Texture2D]:
	var out: Array[Texture2D] = []
	if not ResourceLoader.exists(SHEET):
		return out
	var img: Image = (load(SHEET) as Texture2D).get_image()
	img.convert(Image.FORMAT_RGBA8)
	_key_out_white(img)
	var tex := ImageTexture.create_from_image(img)
	@warning_ignore("integer_division") # whole-pixel cells on purpose
	var cell := Vector2i(img.get_width() / SHEET_GRID.x, img.get_height() / SHEET_GRID.y)
	for gy in SHEET_GRID.y:
		for gx in SHEET_GRID.x:
			var origin := Vector2i(gx * cell.x, gy * cell.y)
			var used := img.get_region(Rect2i(origin, cell)).get_used_rect()
			if used.size.x == 0:
				continue
			var a := AtlasTexture.new()
			a.atlas = tex
			a.region = Rect2(used.position + origin, used.size)
			out.append(a)
	return out


## Makes the white (or already transparent) background see-through. Flood-filling from the border keeps
## white clothes (the priestess) intact.
func _key_out_white(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack: Array[Vector2i] = []
	for x in w:
		stack.append(Vector2i(x, 0))
		stack.append(Vector2i(x, h - 1))
	for y in h:
		stack.append(Vector2i(0, y))
		stack.append(Vector2i(w - 1, y))
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h or seen[p.y * w + p.x] == 1:
			continue
		var c := img.get_pixel(p.x, p.y)
		if c.a > 0.5 and (c.r < 0.92 or c.g < 0.92 or c.b < 0.92): # transparent or white = background
			continue
		seen[p.y * w + p.x] = 1
		img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))


# ---------------------------------------------------------------------------
# Scattered court
# ---------------------------------------------------------------------------

## A solid foot-sized box so the prince cannot walk through whoever stands (or strolls) here.
func block(foot: Vector2, width: float) -> AnimatableBody2D:
	var body := AnimatableBody2D.new()
	var box := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(width, 14.0)
	box.shape = rect
	box.position = Vector2(0, -7)
	body.add_child(box)
	body.position = foot
	add_child(body)
	return body


func _add_door_guards() -> void:
	for i in DOOR_GUARDS.size():
		var tex := load(GUARD_TEX[i]) as Texture2D
		var w := float(tex.get_width())
		var h := float(tex.get_height())
		var k := PERSON_H / h
		var g := Sprite2D.new()
		g.texture = tex
		g.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		g.centered = false
		g.offset = Vector2(-w / 2.0, -h) # feet on the position
		g.scale = Vector2(k, k)
		g.position = DOOR_GUARDS[i]
		var shadow := Sprite2D.new()
		shadow.texture = shadow_tex
		shadow.modulate = Color(0, 0, 0, 0.4)
		shadow.show_behind_parent = true
		shadow.position = Vector2(0, -1)
		shadow.scale = Vector2(w * 0.9, w * 0.3) / 128.0
		g.add_child(shadow)
		add_child(g)
		block(DOOR_GUARDS[i], 30.0)


func _add_scattered_court() -> void:
	walk_tex = load(WALK_SHEET) as Texture2D
	var taken: Array[Vector2] = []
	for n in GROUP_SIZES:
		var centre := _free_spot(taken, 170.0)
		var offsets: Array = GROUP_OFFSETS[n]
		var members: Array[Sprite2D] = []
		for o in offsets:
			var m := _make_actor([0, 1, 3, 4, 5][rng.randi() % 5], centre + o, true)
			_face(m, (o.x < 0.0) if o.x != 0.0 else rng.randf() < 0.5) # everyone looks at the middle of the group
			members.append(m)
			block(m.position, 30.0)
		groups.append({"members": members, "speaker": 0, "talking": false, "t": rng.randf_range(0.2, 2.0), "bubble": _make_bubble()})
	for i in LONERS:
		var a := _make_actor([0, 1, 3, 4, 5][rng.randi() % 5], _free_spot(taken, 90.0), true)
		walkers.append({"s": a, "body": block(a.position, 30.0), "target": _roam_point(), "wait": rng.randf_range(0.0, 2.0)})


func _roam_point() -> Vector2:
	var p := ROAM.get_center()
	for i in 30:
		p = Vector2(rng.randf_range(ROAM.position.x, ROAM.end.x), rng.randf_range(ROAM.position.y, ROAM.end.y))
		var ok := not WIZARD_SPOT.has_point(p)
		for d in PILLARS: # not behind or on a pillar
			if absf(p.x - d[1]) < 60.0 and p.y > d[2] - 250.0 and p.y < d[2] + 30.0:
				ok = false
		if ok:
			break
	return p


func _free_spot(taken: Array[Vector2], gap: float) -> Vector2:
	var p := _roam_point()
	for i in 40:
		var ok := true
		for q in taken:
			if p.distance_to(q) < gap:
				ok = false
		if ok:
			break
		p = _roam_point()
	taken.append(p)
	return p


func _make_actor(type: int, foot: Vector2, recolor: bool) -> Sprite2D:
	var k := PERSON_H / float(FIG_H[type])
	var s := Sprite2D.new()
	s.texture = walk_tex
	s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	s.centered = false
	s.offset = Vector2(-WALK_CELL.x / 2.0, -WALK_CELL.y) # feet on the position, so y-sort is by feet
	s.region_enabled = true
	s.scale = Vector2(k, k)
	s.position = foot
	s.set_meta("type", type)
	s.set_meta("k", k)
	s.set_meta("base_y", foot.y)
	s.set_meta("phase", rng.randf() * TAU)
	if recolor:
		var mat := ShaderMaterial.new()
		mat.shader = recolor_shader
		mat.set_shader_parameter("shift", HUE_SHIFTS[rng.randi() % HUE_SHIFTS.size()])
		s.material = mat
	var shadow := Sprite2D.new()
	shadow.texture = shadow_tex
	shadow.modulate = Color(0, 0, 0, 0.4)
	shadow.show_behind_parent = true
	shadow.position = Vector2(0, -1)
	shadow.scale = Vector2(WALK_CELL.x * 0.9, WALK_CELL.x * 0.3) / 128.0
	s.add_child(shadow)
	add_child(s)
	_set_frame(s, 0)
	return s


func _set_frame(s: Sprite2D, frame: int) -> void:
	s.region_rect = Rect2(frame * WALK_CELL.x, int(s.get_meta("type")) * WALK_CELL.y, WALK_CELL.x, WALK_CELL.y)


## The art faces right; mirrored it faces left.
func _face(s: Sprite2D, right: bool) -> void:
	var k: float = s.get_meta("k")
	s.scale.x = k if right else -k


func _step_walker(w: Dictionary, delta: float, t: float) -> void:
	var s: Sprite2D = w["s"]
	if w["wait"] > 0.0:
		w["wait"] -= delta
		_set_frame(s, 0)
		return
	var prince := get_node_or_null("Player") as Node2D
	if prince != null and s.position.distance_to(prince.position + Vector2(0, 41)) < 50.0:
		_set_frame(s, 0) # stop and let the prince pass
		return
	var to: Vector2 = w["target"] - s.position
	var step := WALK_SPEED * delta
	if to.length() <= step:
		s.position = w["target"]
		w["target"] = _roam_point()
		w["wait"] = rng.randf_range(0.8, 2.5)
		return
	s.position += to.normalized() * step
	(w["body"] as Node2D).position = s.position
	if absf(to.x) > 2.0:
		_face(s, to.x > 0.0)
	_set_frame(s, int(t * 6.0 + float(s.get_meta("phase"))) % 4)


func _step_group(g: Dictionary, delta: float, t: float) -> void:
	var members: Array = g["members"]
	g["t"] -= delta
	if g["t"] <= 0.0:
		g["talking"] = not g["talking"]
		if g["talking"]:
			g["t"] = rng.randf_range(2.0, 3.0)
			g["speaker"] = (g["speaker"] + 1 + rng.randi() % (members.size() - 1)) % members.size() # somebody new
			_say(g)
		else:
			g["t"] = rng.randf_range(0.4, 1.0)
			(g["bubble"] as Label).visible = false
	for i in members.size():
		var s: Sprite2D = members[i]
		var base_y: float = s.get_meta("base_y")
		if g["talking"] and i == g["speaker"]:
			# talking: head nods and leans between frames, plus a hop and a sway
			_set_frame(s, 4 + int(t * 7.0) % 4)
			s.position.y = base_y - absf(sin(t * 9.0)) * 3.0
			s.rotation = sin(t * 7.0) * 0.05
		else:
			_set_frame(s, 0)
			s.position.y = base_y + sin(t * 1.6 + float(s.get_meta("phase"))) * 0.8
			s.rotation = 0.0


func _make_bubble() -> Label:
	var b := Label.new()
	b.visible = false
	b.z_index = 50
	b.add_theme_font_size_override("font_size", 14)
	b.add_theme_color_override("font_color", Color("2a1b12"))
	var box := StyleBoxFlat.new()
	box.bg_color = Color("f6ecd2")
	box.set_corner_radius_all(6)
	box.set_content_margin_all(5)
	box.shadow_color = Color(0, 0, 0, 0.35)
	box.shadow_size = 2
	b.add_theme_stylebox_override("normal", box)
	var tail := Polygon2D.new()
	tail.color = box.bg_color
	b.add_child(tail)
	add_child(b)
	return b


func _say(g: Dictionary) -> void:
	var b: Label = g["bubble"]
	var s: Sprite2D = g["members"][g["speaker"]]
	b.text = CHATTER[rng.randi() % CHATTER.size()]
	b.reset_size()
	var sz := b.size
	var left := clampf(s.position.x - sz.x / 2.0, 4.0, 1276.0 - sz.x)
	b.position = Vector2(left, float(s.get_meta("base_y")) - PERSON_H - sz.y - 10.0)
	var tx := clampf(s.position.x - left, 10.0, sz.x - 10.0)
	(b.get_child(0) as Polygon2D).polygon = PackedVector2Array([
		Vector2(tx - 5.0, sz.y - 1.0), Vector2(tx + 5.0, sz.y - 1.0), Vector2(tx, sz.y + 6.0)])
	b.visible = true
