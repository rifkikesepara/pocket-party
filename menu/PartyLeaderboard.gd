class_name PartyLeaderboard
extends PartyGameScreen

signal advance_requested
signal lobby_requested

const BOARD_SECONDS: float = 8.0

var series: PartySeries
var wait_for_connection: bool = false
var can_continue: Callable
var _advance: Button
var _back_to_room: Button
var _waiting_text: Label
var _seconds: float = BOARD_SECONDS

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var finished: bool = series.phase == PartySeries.Phase.COMPLETE
	var host: bool = PartyNetworkBridge.local_player_id == 0
	_make_screen("SONUÇLAR" if finished else "SKOR TABLOSU", GOLD)
	score_row.hide()
	timer_bar.hide()
	var winner: int = series.winner
	var title: String = "Bu tur puan yok"
	if roster.has(winner):
		title = "%s  +1" % roster[winner]
	if finished:
		title = _final_title()
	var game_name: String = PartySeries.GAME_NAMES[series.current_game() - 1]
	var info: String = "Tur %d / %d  ·  %s" % [series.round_index, series.total_rounds(), game_name]
	if finished and roster.has(winner):
		info += "\nSon tur: %s +1" % roster[winner]
	_set_stage(title, info, GOLD)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 7)
	body.add_child(rows)
	body.move_child(rows, actions.get_index())
	var ranked: Array[int] = roster.keys()
	ranked.sort_custom(func(left: int, right: int) -> bool:
		return series.scores[left] > series.scores[right] if series.scores[left] != series.scores[right] else left < right
	)
	var rank: int = 0
	var previous: int = -1
	for index: int in range(ranked.size()):
		var id: int = ranked[index]
		var points: int = series.scores[id]
		if points != previous:
			rank = index + 1
		previous = points
		_add_row(rows, rank, id, points)

	_waiting_text = _label("", 20, CREAM)
	_waiting_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	actions.add_child(_waiting_text)
	if finished:
		_waiting_text.text = "Parti tamamlandı." if host else "Liderin lobiye dönmesi bekleniyor."
		if host:
			_back_to_room = _button("Lobiye dön →", GOLD)
			_back_to_room.disabled = true
			_back_to_room.pressed.connect(func() -> void: lobby_requested.emit())
			actions.add_child(_back_to_room)
	else:
		if host:
			_advance = _button("Sonraki tur →", GOLD)
			_advance.pressed.connect(_advance_once)
			actions.add_child(_advance)
		_update_waiting()

func _process(delta: float) -> void:
	var ready: bool = not can_continue.is_valid() or bool(can_continue.call())
	if series.phase == PartySeries.Phase.COMPLETE:
		if _back_to_room != null:
			_back_to_room.disabled = not ready
		return
	if not wait_for_connection and ready:
		_seconds = maxf(0.0, _seconds - delta)
	_update_waiting()
	if _seconds == 0.0 and _advance != null and not wait_for_connection and ready:
		_advance_once()

func _advance_once() -> void:
	if wait_for_connection or not is_processing() or (can_continue.is_valid() and not bool(can_continue.call())):
		return
	set_process(false)
	advance_requested.emit()

func _update_waiting() -> void:
	var next: String = PartySeries.GAME_NAMES[series.game_for_round(series.round_index + 1) - 1]
	if wait_for_connection:
		_waiting_text.text = "Bluetooth bağlantısı bekleniyor…"
	elif can_continue.is_valid() and not bool(can_continue.call()):
		_waiting_text.text = "Skorlar eşitleniyor…"
	elif _seconds > 0.0:
		_waiting_text.text = "Sıradaki: %s  ·  %d sn" % [next, ceili(_seconds)]
	else:
		_waiting_text.text = "%s hazırlanıyor…" % next
	if _advance != null:
		_advance.disabled = wait_for_connection or (can_continue.is_valid() and not bool(can_continue.call()))

func _final_title() -> String:
	var top: int = -1
	var leaders: Array[String] = []
	for id: int in roster:
		var points: int = series.scores[id]
		if points > top:
			top = points
			leaders = [roster[id]]
		elif points == top:
			leaders.append(roster[id])
	if leaders.size() != 1:
		return "Parti berabere bitti"
	return "%s kazandı!" % leaders[0]

func _add_row(rows: VBoxContainer, rank: int, id: int, points: int) -> void:
	var panel: PanelContainer = PanelContainer.new()
	var local: bool = id == PartyNetworkBridge.local_player_id
	panel.add_theme_stylebox_override("panel", _box(MINT if local else CREAM, 14, 9))
	rows.add_child(panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var rank_label: Label = _label(str(rank), 25, INK, true)
	rank_label.custom_minimum_size.x = 29
	rank_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(rank_label)
	var player_label: Label = _label(roster[id], 24, INK)
	player_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	player_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	player_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(player_label)
	var point_label: Label = _label("%d puan" % points, 24, INK, true)
	point_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	point_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(point_label)


