extends RefCounted
## Shared sci-fi frame and text sizing for System notifications and tutorials.

const FRAME_TEXTURE: Texture2D = preload("res://assets/ui/system_frame.png")
const FONT: Font = preload("res://assets/Fonts/Cinzel-VariableFont_wght.ttf")
const TEXT_COLOR := Color(0.92, 0.95, 0.99)
const ACCENT := Color(0.35, 0.88, 1.0)
const TYPE_CPS := 70.0   # typing speed, characters per second
const LOAD_PAUSE := 2.0  # seconds typing holds after an ellipsis (loading state)
const PAUSE_LINES := ["Welcome, Player."]   # greeting lines that hold the same way


## The art's dark area is uneven (top-right and bottom-left corners are notched),
## so content margins are larger than the 28px nine-patch corners.
static func panel_style() -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = FRAME_TEXTURE
	style.texture_margin_left = 28.0
	style.texture_margin_right = 28.0
	style.texture_margin_top = 28.0
	style.texture_margin_bottom = 28.0
	style.content_margin_left = 32.0
	style.content_margin_right = 32.0
	style.content_margin_top = 40.0
	style.content_margin_bottom = 44.0
	return style


static func apply_panel(panel: PanelContainer) -> void:
	panel.add_theme_stylebox_override("panel", panel_style())


static func style_label(label: Label, font_size: int, color := TEXT_COLOR) -> void:
	label.add_theme_font_override("font", FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.015, 0.04, 0.9))
	label.add_theme_constant_override("outline_size", 2)


## Word-wraps `text` to `max_width` by measuring the font. Done by hand because an
## autowrap Label reports its height before layout (tall/thin or oversized panels).
static func wrap_text(text: String, font_size: int, max_width: float) -> String:
	var out := PackedStringArray()
	for line in text.split("\n", true):
		var cur := ""
		for word in line.split(" ", true):
			var trial := word if cur.is_empty() else cur + " " + word
			if not cur.is_empty() and FONT.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > max_width:
				out.append(cur)
				cur = word
			else:
				cur = trial
		out.append(cur)
	return "\n".join(out)


## Wraps and sets the label text; its minimum size is then exact. Returns that size.
static func fit_label_to_text(label: Label, text: String, font_size: int, max_width: float) -> Vector2:
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.text = wrap_text(text, font_size, max_width)
	return label.get_minimum_size()


## Typewriter reveal. Pass an existing tween to chain it after other steps.
## Typing holds for LOAD_PAUSE (2 s) after every ellipsis, so "Initializing..." reads as
## the System loading. Works for every caller (toasts, windows, objective tracker).
static func type_text(label: Label, tween: Tween = null) -> Tween:
	label.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING   # layout stays at full-text size
	var t := tween if tween != null else label.create_tween()
	var text := label.text
	# Count characters exactly the way this Label does, so pauses land on the ellipsis.
	var label_total := label.get_total_character_count()
	var all := label_total == text.length()
	var all_but_nl := label_total == text.length() - text.count("\n")
	var total := 0
	var marks: Array = []   # character counts where typing pauses
	for i in text.length():
		var c := text[i]
		if (all_but_nl and c == "\n") or (not all and not all_but_nl and c.strip_edges().is_empty()):
			continue
		total += 1
		if c == "\u2026" or (c == "." and i >= 2 and text.substr(i - 2, 3) == "..." and text.substr(i + 1, 1) != "."):
			marks.append(total)
	for line: String in PAUSE_LINES:
		var at := text.find(line)
		if at >= 0:
			var n := 0
			for c in text.substr(0, at + line.length()):
				if not ((all_but_nl and c == "\n") or (not all and not all_but_nl and c.strip_edges().is_empty())):
					n += 1
			marks.append(n)
	marks.sort()
	label.visible_characters = 0
	marks = marks.filter(func(m) -> bool: return m < total)   # no pause after the last character
	marks.append(total)
	var shown := 0
	for m: int in marks:
		t.tween_property(label, "visible_characters", m, maxf(0.05, (m - shown) / TYPE_CPS))
		if m < total:
			t.tween_interval(LOAD_PAUSE)
		shown = m
	return t


static func fit_top_right_panel(panel: PanelContainer, right_gap := 20.0, top_gap := 20.0) -> void:
	var s := panel.get_combined_minimum_size()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE)
	panel.offset_left = -right_gap - s.x
	panel.offset_right = -right_gap
	panel.offset_top = top_gap
	panel.offset_bottom = top_gap + s.y
