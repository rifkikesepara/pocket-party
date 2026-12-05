extends PartyGameScreen

const QUESTION_FILE: String = "res://minigames/kim_bilir/questions.txt"
const CHOICE: int = 1
const ESTIMATE: int = 2
const RESULT: int = 3
const MATCH_END: int = 4
const SCORES: int = 5
const SUBMIT_CHOICE: int = 6
const SUBMIT_ESTIMATE: int = 7
const ACKNOWLEDGE: int = 8
const TIME_REVEAL:=24
const GUESS_REVEAL: int = 16
const CHOICE_SECONDS: float = 24.0
const ESTIMATE_SECONDS: float = 22.0
const RESULT_SECONDS: float = 8.0
const WIN_GOAL: int = 20
const WIN_POINTS: int = 2
const MAX_GUESS: int = 1000000000
const NO_WINNER: int = 255
const TIED: int = 254
const LETTERS: Array[String] = ["A", "B", "C", "D"]

class Question:
	var category: String
	var prompt: String
	var options: PackedStringArray
	var value: int
	var difficulty: int = 2

var short_party_round: bool = false
var category_mask: int = 31
var difficulty_filter: int = 0

var _choices: Array[Question] = []
var _estimates: Array[Question] = []
var _decks: Dictionary[String, Array] = {}
var _categories: Array[String] = []
var _round: int
var _phase: int
var _eligible: int
var _choice_id: int
var _estimate_id: int
var _winner: int = NO_WINNER
var _answer_ms:Dictionary[int,int]={}
var _estimate_shown:=0
var _submit_ms:=0
var _arrival:Dictionary[int,int]={}
var _revealed: Dictionary[int, int] = {}
var _answer_rows: VBoxContainer
var _answer_labels: Dictionary[int, Label] = {}
var _closes_at: int
var _timed_out: bool
var _scores: Array[int] = [0, 0, 0, 0]
var _responses: Dictionary[int, int] = {}
var _remaining: float
var _next_send: float
var _submitted: int = -1
var _submission_received: bool
var _guess_input: LineEdit
var _submit_button: Button
var _option_buttons: Array[Button] = []
var _stage_tag: Label
var _next_button: Button
var _status: Label
var _timer_seconds: Label

func _ready() -> void:
	game_id = 4
	super._ready()
	_make_screen("KİM BİLİR?", GOLD)
	_stage_tag = _label("",18,CREAM)
	_stage_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_content.add_child(_stage_tag)
	stage_content.move_child(_stage_tag, 0)
	_status = _label("", 18, CREAM)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(_status)
	_timer_seconds = _label("", 17, CREAM)
	_timer_seconds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	body.add_child(_timer_seconds)
	body.move_child(_timer_seconds, timer_bar.get_index())
	_next_button = _button("Bilgi yarışmasını başlat →", GOLD)
	_next_button.pressed.connect(_begin_match)
	actions.add_child(_next_button)
	_next_button.visible = _host() and not party_mode
	for index: int in range(4):
		var option: Button = _button("", CREAM, 21)
		option.alignment = HORIZONTAL_ALIGNMENT_LEFT
		option.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		option.pressed.connect(_submit_choice.bind(index))
		actions.add_child(option)
		option.hide()
		_option_buttons.append(option)
	var input_row: HBoxContainer = HBoxContainer.new()
	input_row.add_theme_constant_override("separation", 8)
	actions.add_child(input_row)
	_guess_input = LineEdit.new()
	_guess_input.placeholder_text = "Sayısal tahminin"
	_guess_input.accessibility_name = "Sayısal tahmin"
	_guess_input.max_length = 10
	_guess_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_guess_input.add_theme_font_override("font", BOLD)
	_guess_input.add_theme_font_size_override("font_size", 24)
	_guess_input.custom_minimum_size.y = 48
	_guess_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guess_input.text_submitted.connect(func(_text: String) -> void: _submit_estimate())
	input_row.add_child(_guess_input)
	_submit_button = _button("Gönder", MINT)
	_submit_button.pressed.connect(_submit_estimate)
	input_row.add_child(_submit_button)
	input_row.hide()
	_add_answer_rows()
	_show_scores(_scores)
	timer_bar.hide()
	_load_bank()
	_stage_tag.text = "PARTİ TURU" if short_party_round else "2–4 OYUNCU  ·  HEDEF 20"
	if _choices.is_empty() or _estimates.is_empty() or _categories.is_empty():
		_set_stage("Sorular yüklenemedi", "Oyun dosyalarını kontrol et.", PEACH)
		_next_button.disabled = true
	else:
		_set_stage("ÖNCE BİL, SONRA YAKLAŞ", "Testi doğru yanıtlayanlar sayısal soruya geçer. En yakın tahmin puan alır. Eşit uzaklıkta puan verilmez.", GOLD)
		_status.text = "Hazırsanız ev sahibi başlatabilir." if _host() else "Ev sahibinin başlatması bekleniyor."

var _all_answered_at := 0

func _process(delta: float) -> void:
	_sync_keyboard_inset()
	if _phase == 0:
		return
	var duration: float = CHOICE_SECONDS if _phase == CHOICE else (ESTIMATE_SECONDS if _phase == ESTIMATE else RESULT_SECONDS)
	_remaining = maxf(0.0, float(_closes_at - Time.get_ticks_msec()) / 1000.0)
	if _phase in [CHOICE, ESTIMATE]:
		if _submitted < 0 and (_phase == CHOICE or (_eligible & (1 << PartyNetworkBridge.local_player_id)) != 0):
			update_timer_tick(_remaining)
		if _remaining == 0.0:
			_lock_expired_inputs()
	timer_bar.visible = _phase in [CHOICE, ESTIMATE]
	timer_bar.value = clampf(_remaining / duration, 0.0, 1.0)
	_timer_seconds.text = "%d sn" % ceili(_remaining) if timer_bar.visible else ""
	if _host():
		var all_in := (_phase == CHOICE and _responses.size() == roster.size()) or (_phase == ESTIMATE and _responses.size() == _bit_count(_eligible))
		if all_in and _all_answered_at == 0:
			_all_answered_at = Time.get_ticks_msec()
		var settled := all_in and Time.get_ticks_msec()-_all_answered_at >= 1300
		if _phase == CHOICE and (_remaining <= 0.0 or (settled and _remaining <= CHOICE_SECONDS-5.0)):
			_grade_choices()
		elif _phase == ESTIMATE and (_remaining <= 0.0 or (settled and _remaining <= ESTIMATE_SECONDS-5.0)):
			_grade_estimates()
		elif _phase == RESULT and _remaining <= 0.0:
			_new_round()
	_next_send -= delta
	if _next_send <= 0.0:
		_next_send = 0.32
		if _host():
			_send_snapshot()
		elif _submitted >= 0 and not _submission_received and _phase in [CHOICE, ESTIMATE]:
			_send_submission()

func _host() -> bool:
	return PartyNetworkBridge.local_player_id == 0

func begin_party_round() -> void:
	_begin_match()

func _begin_match() -> void:
	if not _host() or _categories.is_empty() or _phase not in [0, MATCH_END]:
		return
	_scores = [0, 0, 0, 0]
	_show_scores(_scores)
	_new_round()

func _new_round() -> void:
	var category: String = _categories[(_round + lobby_tag) % _categories.size()]
	_round += 1
	start_round((_round << 16) | lobby_tag)
	_choice_id = _draw_question(category, false)
	_estimate_id = _draw_question(category, true)
	_eligible = 0
	_revealed.clear()
	_arrival.clear()
	_answer_ms.clear()
	_winner = NO_WINNER
	_enter_phase(CHOICE, CHOICE_SECONDS)
	_send_snapshot()

func _draw_question(category: String, numeric: bool) -> int:
	var key: String = ("%s%s:%d" % ["#" if numeric else "?", category, difficulty_filter])
	if not _decks.has(key) or _decks[key].is_empty():
		var source: Array[Question] = _estimates if numeric else _choices
		var deck: Array[int] = []
		for index: int in range(source.size()):
			if source[index].category == category and (difficulty_filter == 0 or source[index].difficulty == difficulty_filter):
				deck.append(index)
		deck.shuffle()
		_decks[key] = deck
	return _decks[key].pop_back()

func _grade_choices() -> void:
	var correct: int = _correct_position()
	for id: int in _responses:
		if _responses[id] == correct:
			_eligible |= 1 << id
	if _eligible == 0:
		_winner = NO_WINNER
		_show_question_result()
	else:
		_enter_phase(ESTIMATE, ESTIMATE_SECONDS)
		_send_snapshot()

func _grade_estimates() -> void:
	_revealed.assign(_responses)
	var by_time:=_responses.keys()
	by_time.sort_custom(func(a:int,b:int)->bool:
		var ta:int=_answer_ms.get(a,65535)
		var tb:int=_answer_ms.get(b,65535)
		return ta<tb if ta!=tb else int(_arrival.get(a,a))<int(_arrival.get(b,b))
	)
	for rank in range(by_time.size()):
		_arrival[by_time[rank]]=rank
	var answer: int = _estimates[_estimate_id].value
	var best_distance: int = 9223372036854775807
	_winner = NO_WINNER
	for id: int in _responses:
		var difference: int = absi(_responses[id] - answer)
		if difference < best_distance:
			_winner = id
			best_distance = difference
		elif difference == best_distance and _arrival.get(id,99)<_arrival.get(_winner,99):
			_winner = id
	if _winner in roster:
		_scores[_winner] += WIN_POINTS
		_show_scores(_scores)
	_show_question_result()

func _show_question_result() -> void:
	var finished: bool = short_party_round or (_winner in roster and _scores[_winner] >= WIN_GOAL)
	_enter_phase(MATCH_END if finished else RESULT, RESULT_SECONDS)
	_send_snapshot()
	if finished:
		finish_party_round(_winner)

func _enter_phase(phase: int, seconds: float) -> void:
	_phase = phase
	_all_answered_at = 0
	is_round_active = phase in [CHOICE, ESTIMATE]
	_remaining = seconds
	_closes_at = Time.get_ticks_msec() + roundi(seconds * 1000.0)
	_timed_out = false
	_reset_timer_tick()
	_next_send = 0.0
	_responses.clear()
	_submitted = -1
	_submission_received = false
	_guess_input.release_focus()
	_guess_input.text = ""
	_guess_input.editable = true
	_submit_button.disabled = false
	_guess_input.get_parent().hide()
	_next_button.visible = phase == MATCH_END and _host() and not party_mode
	_answer_rows.visible = phase in [RESULT, MATCH_END] and _eligible != 0
	_next_button.text = "Yeniden oyna →"
	for option: Button in _option_buttons:
		option.hide()
		option.disabled = false
	_status.text = ""
	var local: int = PartyNetworkBridge.local_player_id
	var shown_question: Question = _estimates[_estimate_id] if phase == ESTIMATE else _choices[_choice_id]
	var category: String = shown_question.category.replace("i", "İ").to_upper()
	_stage_tag.text = "%s  ·  %s" % [category, ["Karışık", "Kolay", "Orta", "Zor"][shown_question.difficulty]] if short_party_round else "%s  ·  TUR %d" % [category, _round]
	match phase:
		CHOICE:
			_set_stage(_choices[_choice_id].prompt, "Doğru seçeneği işaretle.", GOLD)
			for index: int in range(4):
				var button: Button = _option_buttons[index]
				button.remove_theme_stylebox_override("disabled")
				button.text = "%s   %s" % [LETTERS[index], _choices[_choice_id].options[posmod(index - _correct_position(), 4)]]
				button.show()
		ESTIMATE:
			_estimate_shown=Time.get_ticks_msec()
			var qualified: bool = (_eligible & (1 << local)) != 0
			_set_stage(_estimates[_estimate_id].prompt, "En yakın sayı kazanır." if qualified else "Bu tur elendin. Sayısal tahminleri bekliyorsun.", MINT if qualified else CREAM)
			_status.text = "Doğru seçenek: %s" % _choices[_choice_id].options[0]
			_guess_input.get_parent().visible = qualified
			if qualified:
				PartyAudio.play("ready")
		RESULT, MATCH_END:
			var title: String = "PUAN YOK"
			if _winner in roster:
				title = "%s turu kazandı!" % roster[_winner] if short_party_round else ("%s maçı kazandı!" % roster[_winner] if phase == MATCH_END else "%s +%d" % [roster[_winner], WIN_POINTS])
			elif _winner == TIED:
				title = "EŞİT UZAKLIK"
			var note: String = "Doğru seçenek: %s" % _choices[_choice_id].options[0]
			if _eligible != 0:
				note += "\nSayısal cevap: %d" % _estimates[_estimate_id].value
			if _answer_rows.visible:
				_update_answer_rows()
				_set_stage("Doğru cevap  ·  %d" % _estimates[_estimate_id].value,title,MINT)
			else:
				_set_stage(title,note,PEACH)
			_status.text = "Skor tablosu açılıyor…" if short_party_round else (("Maç tamamlandı · hedef %d puan" % WIN_GOAL) if phase == MATCH_END else "Yeni soru birazdan…")
			if _winner in roster:
				PartyAudio.play("win" if _winner == local else "lose")

func _correct_position() -> int:
	var mixed: int = ((_round + 1) * 1664525 + (lobby_tag + 3) * 1013904223) ^ ((_choice_id + 1) * 1103515245)
	return (mixed >> 13) & 3

func _submit_choice(index: int) -> void:
	if _phase != CHOICE or _submitted >= 0 or Time.get_ticks_msec() >= _closes_at:
		return
	PartyAudio.play("win" if index==_correct_position() else "lose")
	_submitted = index
	for button: Button in _option_buttons:
		button.disabled = true
	var correct:=_correct_position()
	_option_buttons[correct].add_theme_stylebox_override("disabled",_box(MINT,14,8))
	_option_buttons[correct].text="✓ "+_option_buttons[correct].text
	if index!=correct:
		_option_buttons[index].add_theme_stylebox_override("disabled",_box(Color("#ff9288"),14,8))
		_option_buttons[index].text="× "+_option_buttons[index].text
	_status.text="Doğru cevap!" if index==correct else "Doğru seçenek: "+LETTERS[correct]
	_send_submission()

func _submit_estimate() -> void:
	if _phase != ESTIMATE or _submitted >= 0 or Time.get_ticks_msec() >= _closes_at or (_eligible & (1 << PartyNetworkBridge.local_player_id)) == 0:
		return
	var value: String = _guess_input.text.strip_edges()
	if not value.is_valid_int() or value.to_int() < 0 or value.to_int() > MAX_GUESS:
		_status.text = "0 ile 1.000.000.000 arasında bir tam sayı yaz."
		return
	PartyAudio.play("answer")
	_submitted = value.to_int()
	_submit_ms=clampi(Time.get_ticks_msec()-_estimate_shown,0,int(ESTIMATE_SECONDS*1000))
	_guess_input.release_focus()
	DisplayServer.virtual_keyboard_hide()
	_guess_input.editable = false
	_submit_button.disabled = true
	_status.text = "Tahminin: %d · Diğer oyuncular bekleniyor." % _submitted
	_send_submission()

func _send_submission() -> void:
	if _host():
		_store_answer(0, _phase, _submitted,_submit_ms)
		return
	var payload: PackedByteArray = PackedByteArray([SUBMIT_CHOICE if _phase == CHOICE else SUBMIT_ESTIMATE, 0, 0, 0, 0])
	payload.encode_u32(1, _submitted)
	PartyNetworkBridge.send_packet(PartyNetworkBridge.PacketType.GAME_ACTION,0,game_id,0,current_seed,payload,_submit_ms if _phase==ESTIMATE else -1)

func _store_answer(id: int, phase: int, value: int, elapsed_ms:int=65535) -> void:
	if phase != _phase or Time.get_ticks_msec() >= _closes_at or id not in roster:
		return
	if (phase == CHOICE and value not in [0, 1, 2, 3]) or (phase == ESTIMATE and ((_eligible & (1 << id)) == 0 or value > MAX_GUESS)):
		return
	if not _responses.has(id):
		if phase==ESTIMATE:
			_arrival[id]=_responses.size()
			_answer_ms[id]=elapsed_ms
		_responses[id] = value
	if id != 0:
		send_game_action(id, PackedByteArray([ACKNOWLEDGE, phase]))

func _send_snapshot() -> void:
	if _phase in [CHOICE, ESTIMATE]:
		send_game_action(255, PackedByteArray([_phase, _choice_id, _estimate_id, clampi(floori(_remaining * 10.0), 0, 255), _eligible]))
	else:
		send_game_action(255, PackedByteArray([_phase, _choice_id, _estimate_id, _winner, _eligible]))
	if _phase in [RESULT, MATCH_END]:
		for pair in range(2):
			var timing:=PackedByteArray([TIME_REVEAL+pair,0,0,0,0])
			timing.encode_u16(1,_answer_ms.get(pair*2,65535))
			timing.encode_u16(3,_answer_ms.get(pair*2+1,65535))
			send_game_action(255,timing)
		for id: int in _revealed:
			var guess: PackedByteArray = PackedByteArray([GUESS_REVEAL + id, 0, 0, 0, 0])
			guess.encode_u32(1, _revealed[id] | (int(_arrival.get(id,0))<<30))
			send_game_action(255, guess)
	var scores: PackedByteArray = PackedByteArray([SCORES, _scores[0], _scores[1], _scores[2], _scores[3]])
	send_game_action(255, scores)

func _on_network_packet(sender: int, target: int, incoming_game: int, _heading: int, seed: int, data: PackedByteArray) -> void:
	if incoming_game != game_id or (seed & 65535) != lobby_tag:
		return
	if _host():
		if target == 0 and seed == current_seed:
			if data[0] == SUBMIT_CHOICE:
				_store_answer(sender, CHOICE, data.decode_u32(1))
			elif data[0] == SUBMIT_ESTIMATE:
				_store_answer(sender, ESTIMATE, data.decode_u32(1),_heading)
		return
	if sender != 0 or target not in [255, PartyNetworkBridge.local_player_id]:
		return
	if data[0] == ACKNOWLEDGE and seed == current_seed and data[1] == _phase:
		_submission_received = true
	elif data[0] == SCORES and seed == current_seed:
		for id: int in range(4):
			_scores[id] = data[id + 1]
		_show_scores(_scores)
	elif data[0] in [TIME_REVEAL,TIME_REVEAL+1] and seed==current_seed and _phase in [RESULT,MATCH_END]:
		for j in range(2):
			var elapsed:=data.decode_u16(1+2*j)
			if elapsed!=65535:
				_answer_ms[(data[0]-TIME_REVEAL)*2+j]=elapsed
		_update_answer_rows()
	elif data[0] >= GUESS_REVEAL and data[0] < GUESS_REVEAL + 4 and seed == current_seed and _phase in [RESULT, MATCH_END]:
		var id: int = data[0] - GUESS_REVEAL
		if roster.has(id) and not _revealed.has(id):
			_revealed[id] = data.decode_u32(1) & 0x3fffffff
			_arrival[id]=data.decode_u32(1)>>30
			_update_answer_rows()
	elif data[0] in [CHOICE, ESTIMATE, RESULT, MATCH_END]:
		var number: int = seed >> 16
		if number < _round or (number == _round and data[0] < _phase) or data[1] >= _choices.size() or data[2] >= _estimates.size():
			return
		if number == _round and data[0] == _phase:
			if _phase in [CHOICE, ESTIMATE]:
				_closes_at = mini(_closes_at, Time.get_ticks_msec() + data[3] * 100)
			return
		if number!=_round:
			_answer_ms.clear()
		_round = number
		_revealed.clear()
		current_seed = seed
		_choice_id = data[1]
		_estimate_id = data[2]
		_eligible = data[4]
		_winner = data[3] if data[0] in [RESULT, MATCH_END] else NO_WINNER
		var duration: float = data[3] / 10.0 if data[0] in [CHOICE, ESTIMATE] else RESULT_SECONDS
		_enter_phase(data[0], duration)

func _load_bank() -> void:
	var category: String = ""
	var seen: Dictionary[String, bool] = {}
	for raw: String in FileAccess.get_file_as_string(QUESTION_FILE).split("\n", false):
		var line: String = raw.strip_edges()
		if line.begins_with("[") and line.ends_with("]"):
			category = line.substr(1, line.length() - 2)
			var topic: int = PartySeries.CATEGORY_NAMES.find(category)
			if topic >= 0 and (category_mask & (1 << topic)) != 0 and category not in _categories:
				_categories.append(category)
			continue
		if category.is_empty() or not (line.begins_with("?") or line.begins_with("#")) or line.length() < 4:
			continue
		var explicit_level: int = int(line[1]) if line[1] in ["1", "2", "3"] else 2
		var start: int = 2 if line[1] == " " else 3
		var parts: PackedStringArray = line.substr(start).split("|")
		var numeric: bool = line.begins_with("#")
		if (numeric and (parts.size() != 2 or not parts[1].is_valid_int())) or (not numeric and parts.size() != 5) or seen.has(parts[0]):
			continue
		seen[parts[0]] = true
		var question: Question = Question.new()
		question.category = category
		question.prompt = parts[0]
		question.difficulty = explicit_level
		if numeric:
			question.value = parts[1].to_int()
			_estimates.append(question)
		else:
			question.options = parts.slice(1)
			_choices.append(question)

func _lock_expired_inputs() -> void:
	if _timed_out:
		return
	_timed_out = true
	for option: Button in _option_buttons:
		option.disabled = true
	_guess_input.release_focus()
	_guess_input.editable = false
	_submit_button.disabled = true
	if _submitted < 0 and (_phase == CHOICE or (_eligible & (1 << PartyNetworkBridge.local_player_id)) != 0):
		_status.text = "Süre doldu · Cevap verilmedi."


func _add_answer_rows() -> void:
	_answer_rows = VBoxContainer.new()
	_answer_rows.add_theme_constant_override("separation", 4)
	stage_content.add_child(_answer_rows)
	_answer_rows.hide()
	var ids: Array[int] = roster.keys()
	ids.sort()
	for id: int in ids:
		var entry: Label = _label("", 19, CREAM)
		entry.add_theme_stylebox_override("normal", _box(DARK, 8, 6))
		_answer_rows.add_child(entry)
		_answer_labels[id] = entry

func _update_answer_rows() -> void:
	var answer: int = _estimates[_estimate_id].value
	var order:Array=_answer_labels.keys()
	order.sort_custom(func(a:int,b:int)->bool:
		var da:=absi(_revealed[a]-answer) if _revealed.has(a) else MAX_GUESS+1
		var db:=absi(_revealed[b]-answer) if _revealed.has(b) else MAX_GUESS+1
		if da!=db: return da<db
		return int(_arrival.get(a,10+a))<int(_arrival.get(b,10+b))
	)
	for index in range(order.size()):
		var id:int=order[index]
		var row:=_answer_labels[id]
		_answer_rows.move_child(row,index)
		var detail_text:="Cevap yok" if _eligible & (1<<id) else "Elendi"
		if _revealed.has(id):
			detail_text="%d   ·   fark %d" % [_revealed[id],absi(_revealed[id]-answer)]
			if _answer_ms.has(id):
				detail_text+="   ·   %.2f sn" % (_answer_ms[id]/1000.0)
		row.text="%s   %s   ·   %s" % [str(index+1)+"." if _revealed.has(id) else "—",roster[id],detail_text]
		row.add_theme_color_override("font_color",MINT if id==_winner else CREAM)


func _bit_count(mask: int) -> int:
	var total: int = 0
	for id: int in range(4):
		total += int((mask & (1 << id)) != 0)
	return total




