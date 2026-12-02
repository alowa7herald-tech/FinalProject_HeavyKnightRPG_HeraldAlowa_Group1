class_name Codex
extends RefCounted
## The "Magic World" record: everything the knight has inspected.
##
## Inspecting an enemy (I) writes it here, and the knowledge pays out: every
## kill of a recorded species adds a small damage bonus against that species.
## This is the anime's actual advantage - Elymas wins because he knows the
## encounter before it starts - so the System's inspect verb is now load-bearing.
##
## Stored inside the campaign save (SaveManager.data["codex"]).

const PER_KILL := 0.04
const MAX_BONUS := 0.20
const MAX_TIER := 5


static func all() -> Dictionary:
	var stored: Variant = SaveManager.data.get("codex", {})
	return stored if stored is Dictionary else {}


static func knows(mob_name: String) -> bool:
	return all().has(mob_name)


static func kills(mob_name: String) -> int:
	var entry: Variant = all().get(mob_name, {})
	if not entry is Dictionary:
		return 0
	return int((entry as Dictionary).get("kills", 0))


## Records an inspected enemy. Returns true the first time a species is met.
static func record(info: Dictionary) -> bool:
	var mob_name := str(info.get("name", "")).strip_edges()
	if mob_name.is_empty():
		return false
	var entries := all()
	var first_time := not entries.has(mob_name)
	var entry: Dictionary = entries.get(mob_name, {}) if not first_time else {}
	entry["name"] = mob_name
	entry["classification"] = str(info.get("classification", entry.get("classification", "Unknown")))
	entry["level"] = int(info.get("level", entry.get("level", 1)))
	entry["threat"] = str(info.get("threat", entry.get("threat", "Unknown")))
	entry["tactics"] = tactics(info)
	entry["kills"] = int(entry.get("kills", 0))
	entries[mob_name] = entry
	SaveManager.data["codex"] = entries
	if first_time:
		SaveManager.save_game()
	return first_time


static func add_kill(mob_name: String) -> void:
	var entries := all()
	if not entries.has(mob_name):
		return   # only recorded species earn knowledge; inspect first
	var entry: Dictionary = entries[mob_name]
	entry["kills"] = int(entry.get("kills", 0)) + 1
	entries[mob_name] = entry
	SaveManager.data["codex"] = entries


## 1.00 until the species is recorded, then +4% per kill up to +20%.
static func damage_multiplier(mob_name: String) -> float:
	if not knows(mob_name):
		return 1.0
	return 1.0 + float(mini(kills(mob_name), MAX_TIER)) * PER_KILL


static func bonus_percent(mob_name: String) -> int:
	return int(round((damage_multiplier(mob_name) - 1.0) * 100.0))


## Practical advice derived from the real numbers, never hand-written per mob.
static func tactics(info: Dictionary) -> String:
	var lines: PackedStringArray = []
	var defense := int(info.get("defense", 0))
	var windup := float(info.get("windup", 0.6))
	var level := int(info.get("level", 1))
	if windup >= 0.8:
		lines.append("Long wind-up: Perfect Guard it, then counter with Heavy Swing.")
	elif windup >= 0.55:
		lines.append("Guard the red \"!\" or step out of range; the strike lands late.")
	if defense >= 4:
		lines.append("Heavy hide: Shield Bash interrupts and Ground Slam ignores the shuffle.")
	elif defense > 0:
		lines.append("Light armor: repeated Heavy Swing is enough.")
	if level >= 8:
		lines.append("Above your rank: fight it after a level or with a Risk buff.")
	lines.append("It learns repeated skills: alternate Swing, Bash and Slam.")
	return " ".join(lines)


## Rows for the codex window: [{title, body}] in discovery order.
static func entries() -> Array:
	var rows: Array = []
	for key in all().keys():
		var entry: Dictionary = all()[key]
		rows.append({
			"title": "%s   Lv %d   %s" % [str(entry.get("name", key)), int(entry.get("level", 1)),
				str(entry.get("classification", ""))],
			"body": "%s\nDefeated: %d   Knowledge bonus: +%d%% damage" % [
				str(entry.get("tactics", "")), int(entry.get("kills", 0)),
				bonus_percent(str(key))],
		})
	return rows
