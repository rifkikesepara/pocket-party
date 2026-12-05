extends PartyGameScreen

const START: int = 1
const REPORT: int = 2
const RESULT: int = 3
const RECORDED: int = 4
const NO_RESULT: int = 65535
const WINDOW: float = 3.0
const TARGET: int = 5

var _round_number: int
var _cue_after: float
var _elapsed: float
var _resend: float
var _turned: bool
var _cue_shown: bool
var _match_finished: bool
var _scores: Array[int] = [0, 0, 0, 0]
var _times: Array[int] = [NO_RESULT, NO_RESULT, NO_RESULT, NO_RESULT]
var _set: Array[bool] = [false, false, false, false]
var _start_button: Button
var _confirmed_at:=0
var _flip_button: Button
var _phone: Control
var _result_pending: bool
var _acknowledged: int
var _result_winner: int = 255
var _last_result_seed: int = -1

func _ready() -> void:
	game_id = 3
	super._ready()
	if roster.is_empty():
		roster = {0: "Oyuncu 1", 1: "Oyuncu 2"}
	_make_screen("ÇEVİR", PEACH)
	_phone = preload("res://menu/PartyMenuArt.gd").new()
	_phone.set("artwork",5)
	_phone.custom_minimum_size.y = 96
	stage_content.add_child(_phone)
	stage_content.move_child(_phone, 0)
	_start_button = _button("Turu başlat →", GOLD, 28)
	_start_button.pressed.connect(_start)
	_start_button.visible = _host() and not party_mode
	actions.add_child(_start_button)
	_flip_button = _button("Çevir · Space", CREAM)
	_flip_button.pressed.connect(_simulate_flip)
	_flip_button.visible = false
	actions.add_child(_flip_button)
	timer_bar.hide()
	_show_scores(_scores)
	_set_stage("İŞARETİ BEKLE", "Yeşil işareti görünce telefonu yüzüstü çevirip geri getir. Erken davranırsan turu kaybedersin.", PEACH)

func _host() -> bool:
	return PartyNetworkBridge.local_player_id == 0

func begin_party_round() -> void:
	_start()

func _start() -> void:
	if not _host() or is_round_active or _result_pending:
		return
	if _match_finished:
		_scores = [0, 0, 0, 0]
		_match_finished = false
		_show_scores(_scores)
	_round_number += 1
	var wait_ms: int = randi_range(2600, 4350)
	_begin((_round_number << 16) | lobby_tag, wait_ms)
	_send_start()

func _begin(seed_value: int, wait_ms: int) -> void:
	start_round(seed_value)
	_round_number = seed_value >> 16
	_cue_after = wait_ms / 1000.0
	_elapsed = 0.0
	_resend = 0.0
	_acknowledged = 1
	_reset_timer_tick()
	_set = [false, false, false, false]
	_times = [NO_RESULT, NO_RESULT, NO_RESULT, NO_RESULT]
	_turned = false
	_cue_shown = false
	_result_pending = false
	_start_button.hide()
	_flip_button.visible = not OS.has_feature("mobile")
	timer_bar.show()
	if _match_finished:
		_match_finished = false
		_scores = [0, 0, 0, 0]
		_show_scores(_scores)
	_phone.rotation = 0
	_phone.modulate = Color.WHITE
	_set_stage("BEKLE…", "Telefonu ekranı sana bakacak şekilde tut.", PEACH)

func _process(delta: float) -> void:
	_resend -= delta
	if _result_pending and _resend <= 0.0:
		_resend = 0.25
		_send_result()
	if not is_round_active:
		return
	_elapsed += delta
	var local: int = PartyNetworkBridge.local_player_id
	if not _cue_shown and _elapsed >= _cue_after and not _set[local]:
		_cue_shown = true
		if not PartyAudio.reduced_motion:
			_phone.pivot_offset = _phone.size * 0.5
			var turn := create_tween()
			turn.tween_property(_phone,"rotation",PI,0.36).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_set_stage("ŞİMDİ ÇEVİR!", "Yüzüstü çevir, sonra ekranı tekrar sana döndür.", MINT)
		PartyAudio.play("ready")
	timer_bar.value = clampf((_cue_after + WINDOW - _elapsed) / (_cue_after + WINDOW), 0.0, 1.0)
	if _cue_shown and not _set[local]:
		update_timer_tick(_cue_after + WINDOW - _elapsed, 3)
	if _elapsed >= _cue_after + WINDOW and not _set[local]:
		_record(NO_RESULT)
	if _host() and _elapsed >= _cue_after + WINDOW + 1.6:
		_finalize()
	elif _resend <= 0.0:
		_resend = 0.24
		if _host():
			if _elapsed < _cue_after:
				_send_start()
		elif _set[local]:
			_send_report()

func _on_flipped(face_down: bool) -> void:
	if not is_round_active or _elapsed >= _cue_after + WINDOW or _set[PartyNetworkBridge.local_player_id]:
		return
	if _elapsed < _cue_after:
		if face_down:
			_record(NO_RESULT)
		return
	if face_down:
		_turned = true
		_phone.modulate = MINT
	elif _turned:
		_record(clampi(roundi((_elapsed - _cue_after) * 1000.0), 0, roundi(WINDOW * 1000.0)))

func _on_flick(_heading: float, _force: float) -> void:
	if not OS.has_feature("mobile") and Input.is_key_pressed(KEY_SPACE):
		_simulate_flip()

func _simulate_flip() -> void:
	if not OS.has_feature("mobile"):
		_on_flipped(true)
		_on_flipped(false)

func _record(milliseconds: int) -> void:
	var local: int = PartyNetworkBridge.local_player_id
	if milliseconds != NO_RESULT:
		PartyAudio.play("flip")
		_confirmed_at=Time.get_ticks_msec()
		if OS.has_feature("mobile"):
			Input.vibrate_handheld(40,0.4)
	_set[local] = true
	_times[local] = milliseconds
	_flip_button.hide()
	_set_stage("✓  ÇEVİRME TAMAM" if milliseconds != NO_RESULT else "GEÇERSİZ HAMLE", "Rakibin bekleniyor." if milliseconds != NO_RESULT else "İşareti bekle ve süre dolmadan hareketi tamamla.", CREAM)
	if not _host():
		_send_report()
	elif _all_reported():
		_finalize()

func _send_start() -> void:
	var packet: PackedByteArray = PackedByteArray([START, 0, 0])
	packet.encode_u16(1, roundi(_cue_after * 1000.0))
	send_game_action(255, packet)

func _send_report() -> void:
	var packet: PackedByteArray = PackedByteArray([REPORT, 0, 0])
	packet.encode_u16(1, _times[PartyNetworkBridge.local_player_id])
	send_game_action(0, packet)

func _send_result() -> void:
	var packet: PackedByteArray = PackedByteArray([RESULT, _result_winner, 0, 0])
	var packed: int = 0
	for id: int in range(4):
		packed |= _scores[id] << (id * 4)
	packet.encode_u16(2, packed)
	send_game_action(255, packet)

func _finalize() -> void:
	if not is_round_active:
		return
	var winner: int = 255
	var best: int = NO_RESULT
	var runner_up: int = NO_RESULT
	for id: int in roster:
		var elapsed: int = _times[id]
		if elapsed < best:
			runner_up = best
			best = elapsed
			winner = id
		elif elapsed < runner_up:
			runner_up = elapsed
	if runner_up - best <= 25:
		winner = 255
	if winner != 255:
		_scores[winner] += 1
	_result_winner = winner
	_result_pending = true
	_show_result(winner)
	_send_result()
	finish_party_round(winner)

func _all_reported() -> bool:
	for id: int in roster:
		if not _set[id]:
			return false
	return true


func _show_result(winner: int) -> void:
	var seed_at_finish:=current_seed
	_last_result_seed=current_seed
	is_round_active=false
	if _confirmed_at>0:
		var delay:=0.65-(Time.get_ticks_msec()-_confirmed_at)/1000.0
		if delay>0:
			_confirmed_at=0
			await get_tree().create_timer(delay).timeout
			if not is_inside_tree() or current_seed!=seed_at_finish:
				return
	_result_winner = winner
	_match_finished = not party_mode and int(_scores.max()) >= TARGET
	_show_scores(_scores)
	timer_bar.hide()
	_flip_button.hide()
	_phone.modulate = CREAM
	var title: String = "BERABERE" if winner == 255 else ("%s KAZANDI" % roster.get(winner, "Oyuncu"))
	var subtitle: String = "Skor tablosu açılıyor…" if party_mode else "5 puana ilk ulaşan maçı alır."
	if _match_finished:
		subtitle = "Maç tamamlandı. %d – %d" % [_scores[0], _scores[1]]
	_set_stage(title, subtitle, MINT if winner == PartyNetworkBridge.local_player_id else PEACH)
	_start_button.visible = _host() and not party_mode
	_start_button.disabled = _result_pending
	_start_button.text = "Yeniden oyna →" if _match_finished else "Sonraki tur →"
	PartyAudio.play("win" if winner == PartyNetworkBridge.local_player_id else "lose")

func _on_network_packet(sender: int, target: int, incoming_game: int, _heading: int, seed: int, data: PackedByteArray) -> void:
	if incoming_game != game_id or (seed & 65535) != lobby_tag:
		return
	if sender == 0 and target == 255 and not _host():
		if data[0] == START and seed >> 16 > _round_number:
			var wait_ms: int = data.decode_u16(1)
			if wait_ms in range(2600, 4351):
				_begin(seed, wait_ms)
		elif seed == current_seed and data[0] == RESULT and data[1] in [0, 1, 2, 3, 255]:
			send_game_action(0, PackedByteArray([RECORDED]))
			if _last_result_seed != seed:
				var packed: int = data.decode_u16(2)
				for id: int in range(4):
					_scores[id] = (packed >> (id * 4)) & 15
				_show_result(data[1])
	elif _host() and sender != 0 and roster.has(sender) and target == 0 and seed == current_seed:
		if data[0] == REPORT and is_round_active and not _set[sender]:
			var elapsed_ms: int = data.decode_u16(1)
			if elapsed_ms <= roundi(WINDOW * 1000.0) or elapsed_ms == NO_RESULT:
				_set[sender] = true
				_times[sender] = elapsed_ms
				if _all_reported():
					_finalize()
		elif data[0] == RECORDED:
			_acknowledged |= 1 << sender
			_result_pending = _acknowledged != roster_bits()
			_start_button.disabled = _result_pending

