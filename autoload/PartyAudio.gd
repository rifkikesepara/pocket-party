extends Node

const FILE: String = "user://party_audio.cfg"
const MUSIC: String = "res://assets/audio/night_table.wav"
const SOUNDS: Dictionary[String, String] = {
	"card_draw": "res://assets/audio/card_draw.wav",
	"card_place": "res://assets/audio/card_place.wav",
	"tap": "res://assets/audio/tap.wav",
	"tick": "res://assets/audio/tick.wav",
	"boom": "res://assets/audio/boom.wav",
	"roll": "res://assets/audio/roll.wav",
	"flip": "res://assets/audio/flip.wav",
	"answer": "res://assets/audio/answer.wav",
	"pass": "res://assets/audio/pass.wav",
	"ready": "res://assets/audio/ready.wav",
	"win": "res://assets/audio/win.wav",
	"lose": "res://assets/audio/lose.wav",
}

var music_enabled: bool = true
var effects_enabled: bool = true
var reduced_motion: bool = false
var _music: AudioStreamPlayer
var _effects: Dictionary[String, AudioStreamPlayer] = {}

func _ready() -> void:
	var config: ConfigFile = ConfigFile.new()
	if config.load(FILE) == OK:
		music_enabled = bool(config.get_value("audio", "music", true))
		effects_enabled = bool(config.get_value("audio", "effects", true))
	if config.load(PartyProfile.CONFIG_PATH) == OK:
		reduced_motion = bool(config.get_value("profile", "reduced_motion", false))
	_music = AudioStreamPlayer.new()
	var stream: AudioStreamWAV = load(MUSIC) as AudioStreamWAV
	var loop: AudioStreamWAV = stream.duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = int(roundf(loop.get_length() * loop.mix_rate))
	_music.stream = loop
	_music.volume_db = -18.0
	add_child(_music)
	for key: String in SOUNDS:
		var player: AudioStreamPlayer = AudioStreamPlayer.new()
		player.stream = load(SOUNDS[key]) as AudioStream
		player.volume_db = -19.0 if key in ["tap", "tick"] else -13.0
		add_child(player)
		_effects[key] = player
	get_tree().node_added.connect(_register_node)

func begin_music() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if music_enabled and not _music.playing:
		_music.play()

func set_music_enabled(enabled: bool) -> void:
	music_enabled = enabled
	if enabled:
		begin_music()
	else:
		_music.stop()
	_save()

func set_effects_enabled(enabled: bool) -> void:
	effects_enabled = enabled
	if not enabled:
		for player: AudioStreamPlayer in _effects.values():
			player.stop()
	_save()

func play(effect: String) -> void:
	if effects_enabled and _effects.has(effect) and DisplayServer.get_name() != "headless":
		_effects[effect].play()

func _save() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.set_value("audio", "music", music_enabled)
	config.set_value("audio", "effects", effects_enabled)
	if config.save(FILE) != OK:
		push_warning("Ses tercihleri kaydedilemedi.")

func _register_node(node: Node) -> void:
	var button: BaseButton = node as BaseButton
	if button == null:
		return
	var callback: Callable = _button_pressed.bind(button)
	if not button.pressed.is_connected(callback):
		button.pressed.connect(callback)

func _button_pressed(button: BaseButton) -> void:
	play("tap")
	if reduced_motion or not button.is_visible_in_tree():
		return
	var previous: Tween = button.get_meta("party_press") if button.has_meta("party_press") else null
	if previous != null and previous.is_valid():
		previous.kill()
	button.pivot_offset = button.size * 0.5
	button.scale = Vector2.ONE * 0.975
	var motion: Tween = button.create_tween()
	motion.tween_property(button, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	button.set_meta("party_press", motion)




