extends Node
## Global settings and audio (autoload name: GameSettings).
##
## - Creates the "Music" and "SFX" audio buses at runtime (both feed Master).
## - Saves / loads player settings from user://settings.cfg.
## - Plays looping music that survives scene changes, with fades.
## - Plays small UI sounds.
##
## Usage from any scene:
##   GameSettings.play_music(GameSettings.MENU_MUSIC)
##   GameSettings.stop_music(1.0)
##   GameSettings.play_ui(GameSettings.UI_CONFIRM)
##   var p := GameSettings.play_sfx(GameSettings.AWAKENING_REVEAL)
##   GameSettings.fade_out_player(p, 0.5)

const SETTINGS_PATH := "user://settings.cfg"

const MENU_MUSIC := "res://assets/audio/music/main_menu_theme.ogg"
const UI_HOVER := "res://assets/audio/sfx/ui_hover.wav"
const UI_CONFIRM := "res://assets/audio/sfx/ui_confirm.wav"

const CINEMATIC_MUSIC := "res://assets/audio/music/cinematic_rain_thunder.ogg"
const AWAKENING_CHARGE := "res://assets/audio/sfx/awakening_charge.ogg"
const AWAKENING_WARNING := "res://assets/audio/sfx/awakening_warning.wav"
const AWAKENING_REVEAL := "res://assets/audio/sfx/awakening_reveal.wav"

const BUS_MASTER := "Master"
const BUS_MUSIC := "Music"
const BUS_SFX := "SFX"
const MUSIC_TRIM_DB := -8.0  # keeps looping music under the sound effects, whatever the saved slider says

const DEFAULTS := {
	"master": 0.8,
	"music": 0.3,
	"sfx": 1.0,
	"fullscreen": false,
}

var master_volume: float = DEFAULTS["master"]
var music_volume: float = DEFAULTS["music"]
var sfx_volume: float = DEFAULTS["sfx"]
var fullscreen: bool = DEFAULTS["fullscreen"]

var _music_player: AudioStreamPlayer

## Set when the prince walks back into the main hall from the throne room (see hall_exit.gd).
var returning_to_hall: bool = false
## Set by the village south exit; the forest then spawns the player at the village gate.
var returning_from_village: bool = false
var returning_from_cemetery: bool = false
var returning_from_castle: bool = false
## Set by dungeon.gd so the village puts the knight back by the west rift.
var returning_from_playbox: bool = false
var _ui_player: AudioStreamPlayer
var _music_path: String = ""
var _music_tween: Tween


func _ready() -> void:
	# Keep running even if a scene pauses the tree.
	process_mode = Node.PROCESS_MODE_ALWAYS

	_ensure_bus(BUS_MUSIC)
	_ensure_bus(BUS_SFX)

	_music_player = AudioStreamPlayer.new()
	_music_player.name = "MusicPlayer"
	_music_player.bus = BUS_MUSIC
	add_child(_music_player)

	_ui_player = AudioStreamPlayer.new()
	_ui_player.name = "UIPlayer"
	_ui_player.bus = BUS_SFX
	add_child(_ui_player)

	load_settings()
	apply_all()


# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------

func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_apply_volume(BUS_MASTER, master_volume)


func set_music_volume(value: float) -> void:
	music_volume = clampf(value, 0.0, 1.0)
	_apply_volume(BUS_MUSIC, music_volume)


func set_sfx_volume(value: float) -> void:
	sfx_volume = clampf(value, 0.0, 1.0)
	_apply_volume(BUS_SFX, sfx_volume)


func set_fullscreen(enabled: bool) -> void:
	fullscreen = enabled
	if enabled:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


func reset_to_defaults() -> void:
	set_master_volume(DEFAULTS["master"])
	set_music_volume(DEFAULTS["music"])
	set_sfx_volume(DEFAULTS["sfx"])
	set_fullscreen(DEFAULTS["fullscreen"])
	save_settings()


func apply_all() -> void:
	set_master_volume(master_volume)
	set_music_volume(music_volume)
	set_sfx_volume(sfx_volume)
	set_fullscreen(fullscreen)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return  # First launch: keep the defaults.
	master_volume = clampf(float(cfg.get_value("audio", "master", DEFAULTS["master"])), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music", DEFAULTS["music"])), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx", DEFAULTS["sfx"])), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("display", "fullscreen", DEFAULTS["fullscreen"]))


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master", master_volume)
	cfg.set_value("audio", "music", music_volume)
	cfg.set_value("audio", "sfx", sfx_volume)
	cfg.set_value("display", "fullscreen", fullscreen)
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Could not save settings (error %d)." % err)


func _notification(what: int) -> void:
	# Make sure nothing is lost if the window is closed from the menu.
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_settings()


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) != -1:
		return
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, BUS_MASTER)


func _apply_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))


# ---------------------------------------------------------------------------
# Music
# ---------------------------------------------------------------------------

func play_music(path: String, fade_in: float = 2.0) -> void:
	# Already playing this track: leave it alone (e.g. coming back to the menu).
	if _music_player.playing and _music_path == path:
		return
	if not ResourceLoader.exists(path):
		push_warning("Music file not found: " + path)
		return

	var stream := load(path) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamWAV:
		# A generated .wav bed (e.g. the dungeon ambience) must loop too, even if
		# its import settings were never configured for it.
		var wav := stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			var bytes_per_frame := 0
			if wav.format == AudioStreamWAV.FORMAT_16_BITS:
				bytes_per_frame = 2
			elif wav.format == AudioStreamWAV.FORMAT_8_BITS:
				bytes_per_frame = 1
			if bytes_per_frame > 0:
				wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
				wav.loop_begin = 0
				wav.loop_end = wav.data.size() / (bytes_per_frame * (2 if wav.stereo else 1))

	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()

	_music_path = path
	_music_player.stream = stream
	_music_player.volume_db = -60.0
	_music_player.play()

	_music_tween = create_tween()
	_music_tween.tween_property(_music_player, "volume_db", MUSIC_TRIM_DB, fade_in)


func stop_music(fade_out: float = 1.0) -> void:
	if not _music_player.playing:
		return
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()

	_music_tween = create_tween()
	_music_tween.tween_property(_music_player, "volume_db", -60.0, fade_out)
	_music_tween.tween_callback(_on_music_faded_out)


func _on_music_faded_out() -> void:
	_music_player.stop()
	_music_path = ""


# ---------------------------------------------------------------------------
# UI sounds
# ---------------------------------------------------------------------------

func play_ui(path: String) -> void:
	if not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStream
	if stream == null:
		return
	_ui_player.stream = stream
	_ui_player.play()


## Plays a one-shot sound effect on the SFX bus and returns its player
## (or null if the file is missing). The player frees itself when finished.
func play_sfx(path: String, volume_db: float = 0.0) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path):
		push_warning("Sound file not found: " + path)
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_SFX
	player.volume_db = volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player


## Plays a non-looping music track (e.g. a cinematic score) on the Music bus.
## Independent of the looping background music, so both can coexist.
func play_music_once(path: String, volume_db: float = 0.0) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path):
		push_warning("Music file not found: " + path)
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.bus = BUS_MUSIC
	player.volume_db = volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player


## Fades a player made by play_sfx / play_music_once to silence, then frees it.
## Safe to call with null or with a player that already finished and freed itself.
func fade_out_player(player: Variant, duration: float = 0.6) -> void:
	if player == null or not is_instance_valid(player):
		return
	var p := player as AudioStreamPlayer
	if p == null:
		return
	var t := create_tween()
	t.tween_property(p, "volume_db", -60.0, duration)
	t.tween_callback(p.queue_free)
