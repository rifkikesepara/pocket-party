extends PartyGameScreen

const STATE: int = 1
const PASS: int = 2
const MIN_FUSE: float = 8.0
const MAX_FUSE: float = 15.0
const COUNTDOWN: float = 3.0

var _alive: int
var _holder: int
var _eliminated: int = 255
var _sequence: int
var _counting_down: bool = true
var _has_state: bool
var _finished: bool
var _pending_pass: bool
var _fuse_window := MAX_FUSE
var _remaining: float
var _send_in: float
var _arena: DinamitArtwork
var _pass_button: Button
var _turn_status: Label

func _ready() -> void:
	game_id = 1
	super._ready()
	_make_screen("DİNAMİT", PEACH)
	score_row.hide()
	_arena = DinamitArtwork.new()
	_arena.custom_minimum_size.y = 175
	_arena.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arena.reduced_motion = prefer_reduced_motion
	stage_content.add_child(_arena)
	stage_content.move_child(_arena, 0)
	_turn_status = _label("", 20, CREAM)
	_turn_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(_turn_status)
	body.move_child(_turn_status, timer_bar.get_index())
	_pass_button = _button("Dinamit pasla →", GOLD)
	_pass_button.accessibility_name = "Dinamiti sıradaki oyuncuya pasla"
	_pass_button.pressed.connect(_pass)
	actions.add_child(_pass_button)
	_pass_button.hide()
	timer_bar.hide()
	_set_stage("SIRADAKİNE PASLA", "Fitil biterken dinamiti tutan elenir. Masada son kalan turu kazanır.", PEACH)

func begin_party_round() -> void:
	if PartyNetworkBridge.local_player_id != 0 or _has_state:
		return
	_has_state = true
	start_round(lobby_tag)
	_alive = roster_bits()
	var ids: Array[int] = roster.keys()
	_holder = ids.pick_random()
	_remaining = COUNTDOWN
	_update_turn()
	_send_state()

func _process(delta: float) -> void:
	if not _has_state:
		return
	var host: bool = PartyNetworkBridge.local_player_id == 0
	if not _finished:
		_remaining = maxf(0.0, _remaining - delta)
		var seconds: int = ceili(_remaining)
		_turn_status.text = "Hazırlan · %d sn" % seconds if _counting_down else "Fitil  ·  %d sn" % seconds
		update_timer_tick(_remaining, 3 if _counting_down else 5)
		_arena.countdown = seconds if _counting_down else 0
		_arena.fuse_fraction = clampf(_remaining / _fuse_window, 0.0, 1.0)
		_arena.danger = 1.0 - clampf(_remaining / 5.0, 0.0, 1.0) if not _counting_down else 0.0
		_arena.queue_redraw()
		timer_bar.value = _remaining / (COUNTDOWN if _counting_down else _fuse_window)
		if host and _remaining == 0.0:
			_next_phase()
	_send_in -= delta
	if _send_in <= 0.0:
		_send_in = 0.20
		if host:
			_send_state()
		elif _pending_pass:
			send_game_action(0, PackedByteArray([PASS, _sequence]))

func _next_phase() -> void:
	_sequence = (_sequence + 1) & 255
	if _counting_down:
		_counting_down = false
		_fuse_window = randf_range(MIN_FUSE, MAX_FUSE)
		_remaining = _fuse_window
		PartyAudio.play("ready")
	else:
		_eliminated = _holder
		_alive &= ~(1 << _eliminated)
		_holder = _next_seat(_holder)
		PartyAudio.play("boom")
		if alone_in_mask(_alive):
			_finished = true
			end_round(_holder)
		else:
			_counting_down = true
			_remaining = COUNTDOWN
		_arena.play_explosion()
	_reset_timer_tick()
	_update_turn()
	_send_state()

func _pass() -> void:
	var local: int = PartyNetworkBridge.local_player_id
	if not _has_state or _finished or _counting_down or _remaining <= 0.0 or local != _holder or _pending_pass:
		return
	if local == 0:
		_advance_holder(local, _sequence)
	else:
		_pending_pass = true
		_pass_button.disabled = true
		send_game_action(0, PackedByteArray([PASS, _sequence]))

func _advance_holder(sender: int, sequence: int) -> void:
	if _finished or _counting_down or _remaining <= 0.0 or sender != _holder or sequence != _sequence:
		return
	_holder = _next_seat(_holder)
	_sequence = (_sequence + 1) & 255
	PartyAudio.play("pass")
	_arena.play_pass(_holder == 0)
	_update_turn()
	_send_state()

func _next_seat(from: int) -> int:
	for step: int in range(1, 5):
		var candidate: int = (from + step) % 4
		if (_alive & (1 << candidate)) != 0:
			return candidate
	return from

func _on_flick(_heading: float, _force: float) -> void:
	_pass()

func _send_state() -> void:
	var marker: int = _alive | (_holder << 4) | (64 if _counting_down else 0) | (128 if _finished else 0)
	send_game_action(255, PackedByteArray([STATE, marker, clampi(ceili(_remaining * 10), 0, 255), _sequence, _eliminated]))

func _on_network_packet(sender: int, target: int, p_game: int, _heading: int, seed: int, data: PackedByteArray) -> void:
	if p_game != game_id or seed != lobby_tag or not roster.has(sender):
		return
	var local: int = PartyNetworkBridge.local_player_id
	if local == 0 and data[0] == PASS and target == 0:
		_advance_holder(sender, data[1])
		return
	if sender != 0 or data[0] != STATE or target != 255:
		return
	var marker: int = data[1]
	var incoming: int = data[3]
	var ahead: int = (incoming - _sequence) & 255
	if _has_state and ahead >= 128:
		return
	var clock: float = data[2] / 10.0
	if _has_state and incoming == _sequence:
		if absf(_remaining - clock) > 0.24:
			_remaining = clock
		return
	var previous_alive: int = _alive
	var previous_holder: int = _holder
	var first: bool = not _has_state
	if first:
		_has_state = true
		start_round(seed)
	_sequence = incoming
	_pending_pass = false
	_alive = marker & 15
	_holder = (marker >> 4) & 3
	if (first or _counting_down) and (marker & 64) == 0:
		_fuse_window = maxf(0.1, clock)
	_counting_down = (marker & 64) != 0
	_finished = (marker & 128) != 0
	_remaining = clock
	_eliminated = data[4]
	if not first and _alive != previous_alive:
		_arena.play_explosion()
		PartyAudio.play("boom")
		_reset_timer_tick()
	elif not first and _holder != previous_holder:
		_arena.play_pass(_holder == local)
		PartyAudio.play("pass")
	if _finished:
		end_round(_holder)
	_update_turn()

func _update_turn() -> void:
	var local: int = PartyNetworkBridge.local_player_id
	var holds: bool = local == _holder and not _counting_down and not _finished
	_pass_button.visible = holds
	_pass_button.disabled = false
	_arena.show_swipe = holds
	_arena.fuse_lit = not _counting_down and not _finished
	timer_bar.visible = not _finished
	var count: int = 0
	for id: int in roster:
		count += int((_alive & (1 << id)) != 0)
	if _finished:
		_turn_status.text = ""
		_set_stage("%s son kalan!" % roster[_holder], "Tur puanını aldı.", MINT)
		PartyAudio.play("win" if holds or local == _holder else "lose")
	elif _counting_down:
		var title: String = "HAZIRLAN" if _eliminated == 255 else ("%s elendi" % roster.get(_eliminated, "Oyuncu"))
		_set_stage(title, "Kalan oyuncu: %d" % count, PEACH)
	elif holds:
		Input.vibrate_handheld(95, 0.45)
		_set_stage("DİNAMİT SENDE!", "%s oyuncusuna pasla." % roster[_next_seat(local)], GOLD)
	elif (_alive & (1 << local)) == 0:
		_set_stage("ELENDİN", "%s dinamiti tutuyor · %d oyuncu kaldı" % [roster[_holder], count], CREAM)
	else:
		_set_stage("%s TUTUYOR" % roster[_holder], "Pas sırası sana gelebilir.", PEACH)

