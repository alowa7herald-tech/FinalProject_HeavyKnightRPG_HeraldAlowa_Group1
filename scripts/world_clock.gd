class_name WorldClock
extends RefCounted
## A shared day/night clock, saved with the campaign.
##
## Every field area calls WorldClock.advance(delta) in _process and tints its
## CanvasModulate from WorldClock.tint(). Twelve real minutes make a full day,
## which is slow enough to read as a day cycle and fast enough to see nightfall
## in a session. Night changes the village (lanterns, villagers indoors) and
## gives the cemetery its reason to be awake.

const DAY_LENGTH_SECONDS := 720.0   # 12 real minutes per in-game day
const START_MINUTES := 8.0 * 60.0

const NIGHT := Color(0.52, 0.60, 0.86)
const DUSK := Color(1.0, 0.80, 0.64)
const DAY := Color(1.0, 1.0, 1.0)
const DAWN := Color(1.0, 0.88, 0.78)

static var minutes := START_MINUTES
static var paused: bool = false
static var speed_mult: float = 1.0


static func advance(delta: float) -> void:
	if paused:
		return
	minutes = fposmod(minutes + delta * speed_mult * (1440.0 / DAY_LENGTH_SECONDS), 1440.0)


static func set_hour(h: float) -> void:
	minutes = fposmod(h * 60.0, 1440.0)


static func phase_name() -> String:
	if is_night():
		return "Night"
	if is_dusk():
		return "Dusk"
	if hour() < 8:
		return "Dawn"
	return "Day"


static func reset() -> void:
	minutes = START_MINUTES


static func restore(snapshot: Dictionary) -> void:
	if snapshot.has("minutes"):
		minutes = clampf(float(snapshot.get("minutes", START_MINUTES)), 0.0, 1439.9)


static func snapshot() -> Dictionary:
	return {"minutes": minutes}


static func hour() -> int:
	return int(minutes / 60.0) % 24


static func is_night() -> bool:
	return hour() >= 20 or hour() < 6


static func is_dusk() -> bool:
	return hour() == 19


static func clock_text() -> String:
	return "%02d:%02d" % [hour(), int(minutes) % 60]


## Daylight tint. Dawn and dusk are warmer; night is moonlit blue.
static func tint() -> Color:
	var h := minutes / 60.0
	if h < 5.0:
		return NIGHT
	if h < 6.5:
		return NIGHT.lerp(DAWN, (h - 5.0) / 1.5)
	if h < 8.0:
		return DAWN.lerp(DAY, (h - 6.5) / 1.5)
	if h < 17.0:
		return DAY
	if h < 19.0:
		return DAY.lerp(DUSK, (h - 17.0) / 2.0)
	if h < 20.5:
		return DUSK.lerp(NIGHT, (h - 19.0) / 1.5)
	return NIGHT
