class_name DengeMinigame
extends MiniGameBase

signal leave_lobby_requested

const ACTION_START: int = 0x01
const ACTION_STATE: int = 0x02
const ACTION_FELL: int = 0x03
const ACTION_RESULT: int = 0x04
const ACTION_RESULT_ACK: int = 0x05
const ACTION_READY: int = 6
const ACTION_STANDING: int = 7
const TIE_ID: int = 255
const MAX_SURVIVAL: float = 35.0
const TIE_WINDOW: float = 0.24

const TARGET_BROADCAST: int = 0xFF
const COUNTDOWN_SEC: float = 3.0
const STATE_SYNC_INTERVAL: float = 0.1
const TILT_SENSITIVITY: float = 1.65
const DAMPING: float = 2.4

@onready var main_margin: MarginContainer = %MarginContainer
@onready var artwork: DengeArtwork = %Artwork
@onready var local_player: Label = %LocalPlayer
@onready var peer_player: Label = %PeerPlayer
@onready var local_score: Label = %LocalScore
@onready var peer_score: Label = %PeerScore
@onready var round_label: Label = %RoundLabel
@onready var stage_status: Label = %StageStatus
@onready var timer_label: Label = %TimerLabel
@onready var footer_label: Label = %FooterLabel
@onready var hint_label: Label = %HintLabel
@onready var start_button: Button = %StartButton
@onready var menu_button: Button = %MenuButton

var lobby_tag: int = 0
var lobby_local_name: String = ""
var lobby_peer_name: String = ""
var show_menu_button: bool = false
var prefer_reduced_motion: bool = false

var _scores: Array[int] = [0, 0, 0, 0]
var _round_number: int = 0
var _winner_id: int = -1
var _fallen: int = 0
var _resolve_at: float = 0.0
var _result_pending: bool = false
var _network_timer: float = 0.0
var _participant_mask: int
var _ready_mask: int
var _result_checks: int
var _remaining_time: float
var _room_positions: Dictionary[int, Vector2] = {}
var _countdown: float = 0.0
var _elapsed: float = 0.0
var _state_timer: float = 0.0

var _ball_pos: Vector2 = Vector2.ZERO
var _ball_vel: Vector2 = Vector2.ZERO
var _raw_tilt: Vector2 = Vector2.ZERO
var _base_tilt: Vector2 = Vector2.ZERO
var _has_calibrated: bool = false
var _wind: Vector2 = Vector2.ZERO
var _wind_target: Vector2 = Vector2.ZERO
var _wind_timer: float = 0.0
var _touch_anchor: Vector2 = Vector2.ZERO
var _touch_tilt: Vector2 = Vector2.ZERO
var _is_dragging: bool = false

func _ready() -> void:
	game_id = 2
	game_title = "Denge"
	super._ready()
	_participant_mask = roster_bits()
	artwork.prefer_reduced_motion = prefer_reduced_motion
	start_button.pressed.connect(_on_start_button_pressed)
	menu_button.accessibility_name = "Lobiden ayrıl"
	PartyBackButton.style(menu_button)
	menu_button.pressed.connect(func() -> void: leave_lobby_requested.emit())
	menu_button.visible = show_menu_button or lobby_tag != 0
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	_refresh_ui()

func _process(delta: float) -> void:
	_network_timer -= delta
	var local: int = PartyNetworkBridge.local_player_id
	if _result_pending and _network_timer <= 0.0:
		_network_timer = 0.22
		send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_RESULT, _winner_id]))
	if not is_round_active:
		return
	if local == 0 and _resolve_at > 0.0:
		_resolve_at = maxf(0.0, _resolve_at - delta)
		if _resolve_at == 0.0:
			_resolve()
			return
	if _network_timer <= 0.0:
		_network_timer = 0.20
		if local == 0:
			if _ready_mask != _participant_mask:
				send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_START]))
			if _fallen != 0:
				send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_STANDING, _fallen]))
		elif local != 0 and (_fallen & (1 << local)) != 0:
			send_game_action(0, PackedByteArray([ACTION_FELL, local]))
	if _countdown > 0.0:
		_countdown = maxf(0.0, _countdown - delta)
		update_timer_tick(_countdown, 3)
		if _countdown <= 0.0:
			_base_tilt = _raw_tilt
			_has_calibrated = true
			PartyAudio.play("ready")
		_refresh_ui()
		return

	_remaining_time = maxf(0.0, _remaining_time - delta)
	if party_mode:
		update_timer_tick(_remaining_time)
		timer_label.text = "%d sn" % ceili(_remaining_time)
		if local == 0 and _remaining_time == 0.0:
			_resolve()
			return
	if (_fallen & (1 << local)) != 0:
		return

	_elapsed += delta
	_wind_timer -= delta
	if _wind_timer <= 0.0:
		_wind_timer = rng.randf_range(1.4, 2.6)
		var angle: float = rng.randf_range(0.0, TAU)
		var strength: float = minf(0.95, 0.28 + _elapsed * 0.025)
		_wind_target = Vector2(cos(angle), sin(angle)) * strength
	_wind = _wind.lerp(_wind_target, minf(1.0, delta * 2.5))

	var rel_tilt: Vector2 = Vector2.ZERO
	if _is_dragging:
		rel_tilt = _touch_tilt
	elif _has_calibrated:
		rel_tilt = Vector2(
			clampf((_raw_tilt.x - _base_tilt.x) * TILT_SENSITIVITY, -1.0, 1.0),
			clampf((_raw_tilt.y - _base_tilt.y) * TILT_SENSITIVITY, -1.0, 1.0)
		)

	_ball_vel += (rel_tilt * 1.45 + _wind) * delta
	_ball_vel -= _ball_vel * DAMPING * delta
	_ball_pos += _ball_vel * delta

	artwork.local_ball = _ball_pos
	artwork.peer_balls.assign(_room_positions.values())
	artwork.wind_vec = _wind
	artwork.danger_ratio = _ball_pos.length()
	artwork.is_active = true
	artwork.is_countdown = false
	artwork.queue_redraw()
	if not party_mode:
		timer_label.text = "%.1f sn" % _elapsed

	if _ball_pos.length() >= 1.0:
		_ball_pos = _ball_pos.normalized()
		artwork.local_ball = _ball_pos
		var loser_id: int = PartyNetworkBridge.local_player_id
		if loser_id != 0:
			send_game_action(0, PackedByteArray([ACTION_FELL, loser_id]))
		_handle_fall(loser_id)
		return

	_state_timer -= delta
	if _state_timer <= 0.0:
		_state_timer = STATE_SYNC_INTERVAL
		var qx: int = clampi(int(roundf(_ball_pos.x * 127.0)), -127, 127) + 128
		var qy: int = clampi(int(roundf(_ball_pos.y * 127.0)), -127, 127) + 128
		send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_STATE, qx, qy]))

func _unhandled_input(event: InputEvent) -> void:
	if not is_round_active or _countdown > 0.0:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event as InputEventScreenTouch
		if touch.pressed:
			_touch_anchor = touch.position
			_is_dragging = true
		else:
			_is_dragging = false
			_touch_tilt = Vector2.ZERO
	elif event is InputEventScreenDrag and _is_dragging:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		_touch_tilt = ((drag.position - _touch_anchor) / 90.0).limit_length(1.0)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_touch_anchor = mb.position
				_is_dragging = true
			else:
				_is_dragging = false
				_touch_tilt = Vector2.ZERO
	elif event is InputEventMouseMotion and _is_dragging:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_touch_tilt = ((mm.position - _touch_anchor) / 90.0).limit_length(1.0)

func _on_tilt(pitch: float, roll: float) -> void:
	_raw_tilt = Vector2(roll, -pitch)
	if not _has_calibrated and _countdown > 0.0:
		_base_tilt = _raw_tilt

func begin_party_round() -> void:
	_on_start_button_pressed()

func _on_start_button_pressed() -> void:
	if is_round_active or _result_pending or PartyNetworkBridge.local_player_id != 0:
		return
	var base_seed: int = randi()
	var new_seed: int = (base_seed & ~0xFFFF) | (lobby_tag & 0xFFFF) if lobby_tag != 0 else base_seed
	_begin_round(new_seed)
	send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_START]))

func _begin_round(seed_val: int) -> void:
	_round_number += 1
	_fallen = 0
	_resolve_at = 0.0
	_result_pending = false
	_ready_mask = 1
	_result_checks = 1
	_remaining_time = MAX_SURVIVAL
	_room_positions.clear()
	_reset_timer_tick()
	_winner_id = -1
	_countdown = COUNTDOWN_SEC
	_elapsed = 0.0
	_state_timer = 0.0
	_ball_pos = Vector2.ZERO
	_ball_vel = Vector2.ZERO
	_wind = Vector2.ZERO
	_wind_target = Vector2.ZERO
	_wind_timer = 0.8
	_has_calibrated = false
	_is_dragging = false
	_touch_tilt = Vector2.ZERO
	artwork.reset_motion()
	start_round(seed_val)

func _on_round_started() -> void:
	start_button.visible = false
	artwork.is_active = true
	artwork.is_countdown = true
	_refresh_ui()

func _on_round_ended(winner_id: int) -> void:
	_winner_id = winner_id
	if winner_id in [0, 1, 2, 3]:
		_scores[winner_id] += 1
		PartyAudio.play("win" if winner_id == PartyNetworkBridge.local_player_id else "lose")
	artwork.is_active = false
	artwork.is_countdown = false
	artwork.play_fall()
	_refresh_ui()

func _on_network_packet(sender_id: int, target_id: int, p_game_id: int, _heading: int, seed_val: int, payload: PackedByteArray) -> void:
	if p_game_id != game_id or (_participant_mask & (1 << sender_id)) == 0 or (lobby_tag != 0 and (seed_val & 65535) != lobby_tag):
		return
	var local: int = PartyNetworkBridge.local_player_id
	var action: int = payload[0]
	if action == ACTION_START and sender_id == 0 and target_id == TARGET_BROADCAST:
		if not is_round_active and (_round_number == 0 or (not party_mode and seed_val != current_seed)):
			_begin_round(seed_val)
		if seed_val == current_seed:
			send_game_action(0, PackedByteArray([ACTION_READY]))
		return
	if seed_val != current_seed:
		return
	match action:
		ACTION_RESULT:
			if sender_id == 0 and target_id == TARGET_BROADCAST and payload[1] in [0, 1, 2, 3, TIE_ID]:
				send_game_action(0, PackedByteArray([ACTION_RESULT_ACK]))
				end_round(payload[1])
		ACTION_RESULT_ACK:
			if local == 0 and target_id == 0:
				_result_checks |= 1 << sender_id
				_result_pending = _result_checks != _participant_mask
				_refresh_ui()
		ACTION_READY:
			if local == 0 and target_id == 0:
				_ready_mask |= 1 << sender_id
		ACTION_STANDING:
			if sender_id == 0 and target_id == TARGET_BROADCAST and is_round_active:
				if (payload[1] & _participant_mask & ~_fallen) != 0:
					PartyAudio.play("roll")
				_fallen |= payload[1] & _participant_mask
				for id: int in _room_positions.keys():
					if (_fallen & (1 << id)) != 0:
						_room_positions.erase(id)
				artwork.peer_balls.assign(_room_positions.values())
				artwork.queue_redraw()
				_refresh_ui()
		ACTION_STATE:
			if is_round_active and target_id == TARGET_BROADCAST and (_fallen & (1 << sender_id)) == 0:
				_ready_mask |= 1 << sender_id
				_room_positions[sender_id] = Vector2(float(payload[1] - 128) / 127.0, float(payload[2] - 128) / 127.0)
		ACTION_FELL:
			if is_round_active and local == 0 and target_id == 0 and payload[1] == sender_id:
				_handle_fall(sender_id)

func _handle_fall(loser_id: int) -> void:
	if not is_round_active or (_fallen & (1 << loser_id)) != 0:
		return
	PartyAudio.play("roll")
	_fallen |= 1 << loser_id
	_room_positions.erase(loser_id)
	if loser_id == PartyNetworkBridge.local_player_id:
		Input.vibrate_handheld(450, 0.75)
		artwork.play_fall()
	_refresh_ui()
	if PartyNetworkBridge.local_player_id != 0:
		return
	send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_STANDING, _fallen]))
	var alive: int = _participant_mask & ~_fallen
	if alive == 0:
		_resolve()
	elif alone_in_mask(alive) and _resolve_at == 0.0:
		_resolve_at = TIE_WINDOW

func _resolve() -> void:
	if not is_round_active:
		return
	var alive: int = _participant_mask & ~_fallen
	var winner: int = TIE_ID
	if alone_in_mask(alive):
		winner = player_from_mask(alive)
	elif alive != 0 and _remaining_time == 0.0:
		winner = _closest_to_center(alive)
	_resolve_at = 0.0
	_result_pending = lobby_tag != 0 or PartyNetworkBridge.is_mock_mode
	_network_timer = 0.22
	end_round(winner)
	send_game_action(TARGET_BROADCAST, PackedByteArray([ACTION_RESULT, winner]))

func _closest_to_center(alive: int) -> int:
	var best: float = 2.0
	var winner: int = TIE_ID
	for id: int in range(4):
		if (alive & (1 << id)) == 0:
			continue
		var spot: Vector2 = _ball_pos if id == 0 else _room_positions.get(id, Vector2(2.0, 0.0))
		var distance: float = spot.length()
		if distance < best - 0.035:
			best = distance
			winner = id
		elif absf(distance - best) <= 0.035:
			winner = TIE_ID
	return winner

func _opponent_id() -> int:
	return player_from_mask(_participant_mask & ~(1 << PartyNetworkBridge.local_player_id)) & 3

func _player_name(id: int) -> String:
	return roster.get(id, ("Sen" if id == PartyNetworkBridge.local_player_id else "Rakip"))

func _players_left() -> int:
	var count: int = 0
	for id: int in range(4):
		count += int(((_participant_mask & ~_fallen) & (1 << id)) != 0)
	return count


func _refresh_ui() -> void:
	var local_id: int = PartyNetworkBridge.local_player_id
	var opp_id: int = _opponent_id()
	local_player.text = _player_name(local_id)
	peer_player.text = "Masada" if roster.size() > 2 else _player_name(opp_id)
	local_score.text = str(_scores[local_id])
	peer_score.text = str(_players_left()) if roster.size() > 2 else str(_scores[opp_id])
	round_label.text = "TUR %d" % maxi(_round_number, 1)

	if not is_round_active:
		start_button.visible = not party_mode and PartyNetworkBridge.local_player_id == 0
		start_button.text = "TEKRAR OYNA" if _round_number > 0 else "TURU BAŞLAT"
		start_button.disabled = _result_pending
		if _winner_id == -1:
			stage_status.text = "HAZIR"
			timer_label.text = "0.0 sn"
			footer_label.text = "Telefonu sabit tut"
			hint_label.text = "Eğerek veya sürükleyerek topu çemberde tut"
		elif _winner_id == TIE_ID:
			stage_status.text = "BERABERE"
			footer_label.text = "Bu tur eşit bitti"
			hint_label.text = "Bu tur puan yok"
		elif _winner_id == local_id:
			stage_status.text = "KAZANDIN!"
			footer_label.text = "Tur puanını aldın"
			hint_label.text = "%.1f sn dayandın" % _elapsed
		else:
			stage_status.text = "%s kazandı" % _player_name(_winner_id)
			footer_label.text = "Tur tamamlandı"
			hint_label.text = "%.1f sn dayandın" % _elapsed
		return

	if _countdown > 0.0:
		stage_status.text = "HAZIRLAN"
		timer_label.text = str(ceili(_countdown))
		footer_label.text = "Telefonu rahat tuttuğun açıda sabitle"
		hint_label.text = "Başlıyor..."
	else:
		stage_status.text = "ELENDİN" if (_fallen & (1 << local_id)) != 0 else "DENGEDE TUT!"
		footer_label.text = "Süre biterse merkeze en yakın top kazanır." if party_mode else "Yeşil nokta: %s" % _player_name(opp_id)
		hint_label.text = "Eğ veya sürükle · WASD / Ok tuşları"

func _apply_safe_area() -> void:
	if not OS.has_feature("mobile"):
		return
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var win_size: Vector2i = DisplayServer.window_get_size()
	if not safe.has_area() or win_size.x <= 0 or win_size.y <= 0:
		return
	var vp_size: Vector2 = get_viewport_rect().size
	var ratio: Vector2 = vp_size / Vector2(win_size)
	var trailing: Vector2i = win_size - safe.end
	main_margin.add_theme_constant_override("margin_left", maxi(20, roundi(safe.position.x * ratio.x) + 14))
	main_margin.add_theme_constant_override("margin_top", maxi(24, roundi(safe.position.y * ratio.y) + 14))
	main_margin.add_theme_constant_override("margin_right", maxi(20, roundi(trailing.x * ratio.x) + 14))
	main_margin.add_theme_constant_override("margin_bottom", maxi(24, roundi(trailing.y * ratio.y) + 14))



