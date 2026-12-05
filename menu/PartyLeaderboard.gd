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
var _cards: Dictionary[int, PanelContainer] = {}
var _seconds: float = BOARD_SECONDS

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prefer_reduced_motion = PartyAudio.reduced_motion
	var finished: bool = series.phase == PartySeries.Phase.COMPLETE
	var host: bool = PartyNetworkBridge.local_player_id == 0
	_make_screen("SONUÇLAR" if finished else "SKOR TABLOSU", GOLD)
	stage.size_flags_vertical = Control.SIZE_FILL
	stage.custom_minimum_size.y = 164 if finished else 126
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
	var team := series.team_archery and series.current_game() == 5 and roster.size() == 4 and roster.has(winner)
	if team:
		var duo := "%s ve %s +1" % [roster[winner],roster[(winner+2)%4]]
		_set_stage(title if finished else duo, "Son tur: "+duo if finished else info, GOLD)
	if series.current_game() in [7,9] and series.village_winners:
		var names:=PackedStringArray()
		for id:int in roster:
			if series.village_winners & (1<<id):
				names.append(roster[id])
		var result_text:=" ve ".join(names)+" +1"
		_set_stage(title if finished else result_text,info+"\n"+result_text if finished else info,GOLD)
	var previous_scores := series.scores.duplicate()
	var animate := roster.has(winner) and not PartyAudio.reduced_motion
	if animate and not team:
		previous_scores[winner] -= 1
	var initial := _ranking(previous_scores)
	for id in initial:
		_add_row(rows, _place(id,previous_scores), id, previous_scores[id])
	if animate and not team:
		_animate_board(rows, winner)
	if finished:
		var medal := Control.new()
		medal.custom_minimum_size.y = 48
		medal.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage_content.add_child(medal)
		stage_content.move_child(medal,0)
		medal.draw.connect(_draw_medal.bind(medal))
		if not PartyAudio.reduced_motion:
			medal.modulate.a = 0
			medal.create_tween().tween_property(medal,"modulate:a",1.0,0.55)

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

func _draw_medal(medal: Control) -> void:
	var c := medal.size * 0.5
	for i in range(8):
		var dir := Vector2.from_angle(TAU*i/8.0)
		medal.draw_line(c+dir*19,c+dir*23,INK,2,true)
	medal.draw_circle(c,15,INK,true,-1,true)
	var star := PackedVector2Array()
	for i in range(10):
		star.append(c+Vector2.from_angle(-PI/2+TAU*i/10.0)*(10 if i%2==0 else 5))
	medal.draw_colored_polygon(star,CREAM)

func _ranking(points: Array[int]) -> Array[int]:
	var ids: Array[int] = roster.keys()
	ids.sort_custom(func(a: int,b: int) -> bool:
		return points[a] > points[b] if points[a] != points[b] else a < b
	)
	return ids

func _place(id: int, points: Array[int]) -> int:
	var place := 1
	for other: int in roster:
		if points[other] > points[id]:
			place += 1
	return place

func _animate_board(rows: VBoxContainer, winner: int) -> void:
	var score := _cards[winner].get_node("Row/Points") as Label
	var sequence := create_tween()
	sequence.tween_interval(0.42)
	sequence.tween_callback(func() -> void: score.text = "+1  ·  %d puan" % series.scores[winner])
	sequence.tween_interval(0.38)
	sequence.tween_callback(_reorder.bind(rows))
	sequence.tween_interval(0.5)
	sequence.tween_callback(func() -> void: score.text = "%d puan" % series.scores[winner])

func _reorder(rows: VBoxContainer) -> void:
	var previous_y := {}
	for id: int in _cards:
		previous_y[id] = _cards[id].position.y
	var final_order := _ranking(series.scores)
	for index in range(final_order.size()):
		var id := final_order[index]
		rows.move_child(_cards[id],index)
		(_cards[id].get_node("Row/Rank") as Label).text = str(_place(id,series.scores))
	rows.sort_children.connect(_slide_cards.bind(previous_y), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	rows.queue_sort()

func _slide_cards(previous_y: Dictionary) -> void:
	for id: int in _cards:
		var item := _cards[id]
		var target := item.position.y
		if not is_equal_approx(target,previous_y[id]):
			item.position.y = previous_y[id]
			item.create_tween().tween_property(item,"position:y",target,0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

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
	if series.team_archery and roster.size() == 4 and series.playlist.size() == 1 and series.playlist[0] == 5 and leaders.size() == 2:
		return "%s ve %s kazandı!" % [leaders[0],leaders[1]]
	if leaders.size() != 1:
		return "Parti berabere bitti"
	return "%s kazandı!" % leaders[0]

func _add_row(rows: VBoxContainer, rank: int, id: int, points: int) -> void:
	var panel: PanelContainer = PanelContainer.new()
	var local: bool = id == PartyNetworkBridge.local_player_id
	panel.add_theme_stylebox_override("panel", _box(MINT if local else CREAM, 14, 9))
	rows.add_child(panel)
	_cards[id] = panel
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var rank_label: Label = _label(str(rank), 25, INK, true)
	rank_label.name = "Rank"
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
	point_label.name = "Points"
	point_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	point_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(point_label)


