class_name TutorialState
extends RefCounted
## Persistent story flags (user://tutorial.cfg). Since save version 2 the whole
## block is mirrored into the campaign save (see SaveManager), so one file
## carries the story with the character. This file stays the runtime store so
## every existing call site keeps working.
##
##   TutorialState.is_done("forest_intro")     -> bool
##   TutorialState.mark_done("forest_intro")
##   TutorialState.get_checkpoint("forest")    -> int  (resume point, 0 = start)
##   TutorialState.set_checkpoint("forest", 2)
##   TutorialState.reset()                      -> replay everything
##   TutorialState.export_state() / import_state(dict)  (used by SaveManager)

const PATH := "user://tutorial.cfg"


static func _load() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(PATH)   # a missing file is fine: everything reads as "not done"
	return cfg


static func is_done(id: String) -> bool:
	return bool(_load().get_value("done", id, false))


static func mark_done(id: String) -> void:
	var cfg := _load()
	cfg.set_value("done", id, true)
	cfg.save(PATH)


static func clear_flag(id: String) -> void:
	var cfg := _load()
	if cfg.has_section_key("done", id):
		cfg.erase_section_key("done", id)
		cfg.save(PATH)


static func get_checkpoint(id: String) -> int:
	return int(_load().get_value("checkpoint", id, 0))


static func set_checkpoint(id: String, value: int) -> void:
	var cfg := _load()
	cfg.set_value("checkpoint", id, value)
	cfg.save(PATH)


static func reset() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


## Everything the campaign save needs to reproduce the story state.
static func export_state() -> Dictionary:
	var cfg := _load()
	var out := {"done": {}, "checkpoint": {}}
	if cfg.has_section("done"):
		for key in cfg.get_section_keys("done"):
			out["done"][key] = bool(cfg.get_value("done", key, false))
	if cfg.has_section("checkpoint"):
		for key in cfg.get_section_keys("checkpoint"):
			out["checkpoint"][key] = int(cfg.get_value("checkpoint", key, 0))
	return out


## Restores flags from a save. Existing keys not in the save are left alone so
## a hand-edited or partial save cannot wipe unrelated progress silently.
static func import_state(state: Dictionary) -> void:
	if state.is_empty():
		return
	var cfg := _load()
	var done: Dictionary = state.get("done", {})
	for key in done.keys():
		cfg.set_value("done", str(key), bool(done[key]))
	var checkpoints: Dictionary = state.get("checkpoint", {})
	for key in checkpoints.keys():
		cfg.set_value("checkpoint", str(key), int(checkpoints[key]))
	cfg.save(PATH)
