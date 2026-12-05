extends PartyGameScreen

const STATE := 1
const INPUT := 2
const SHOT := 3
const POINTS := 4
const END := 5
const AIM := 6
const TURN_SECONDS := 9.0
const RESULT_SECONDS := 2.2
var team_mode := false
var ids: Array[int] = []
var points: Array[int] = [0,0,0,0]
var position_by_id: Array[Vector2] = [Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO]
var turn := 0
var remaining := 0.0
var result := 0
var pending := false
var finished := false
var until_send := 0.0
var north_zero := 0.0
var north_ready := false
var baseline := Vector2.ZERO
var calibrated := false
var touch_offset := Vector2.ZERO
var arena := Control.new()
var fire: Button
var center_button: Button
var roles: Label

func _ready() -> void:
	game_id = 5
	super._ready()
	ids.assign(roster.keys())
	ids.sort()
	team_mode = team_mode and ids.size() == 4
	current_seed = lobby_tag
	_make_screen("YAY MEYDANI", MINT)
	roles = _label("",19,CREAM)
	roles.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stage_content.add_child(roles)
	arena.custom_minimum_size.y = 185
	arena.mouse_filter = Control.MOUSE_FILTER_STOP
	arena.draw.connect(_draw_field)
	arena.gui_input.connect(_drag)
	stage_content.add_child(arena)
	fire = _button("Oku bırak", GOLD)
	fire.pressed.connect(_shoot)
	actions.add_child(fire)
	fire.hide()
	center_button=_button("Nişanı ortala",CREAM,20)
	actions.add_child(center_button)
	center_button.hide()
	center_button.pressed.connect(func() -> void:
		calibrated=false
		north_ready=false
		touch_offset=Vector2.ZERO
		position_by_id[PartyNetworkBridge.local_player_id]=Vector2.ZERO
	)
	_set_stage("YAY MEYDANI", "Telefonunu rahat tut. Nişangâhı veya hedefi hareket ettirmek için eğ ya da sahada sürükle.", MINT)
	_show_scores(points)

func begin_party_round() -> void:
	if _host() and turn == 0 and ids.size() >= 2:
		_next_turn()

func _host() -> bool:
	return PartyNetworkBridge.local_player_id == 0

func _archer() -> int:
	return ids[(turn-1)%ids.size()]

func _target() -> int:
	var offset := 1
	if not team_mode and turn > ids.size() and ids.size() > 2:
		offset = 2
	return ids[(turn-1+offset)%ids.size()]

func _next_turn() -> void:
	if turn == ids.size()*2:
		_finish()
		return
	turn += 1
	result = 0
	remaining = TURN_SECONDS
	position_by_id.fill(Vector2.ZERO)
	_reset_input()
	_present()
	_broadcast()

func _reset_input() -> void:
	pending = false
	calibrated = false
	north_ready = false
	var spawn := Vector2(0.46 if turn%2 else -0.46,0.28 if turn%3 else -0.28)
	position_by_id[_target()] = spawn
	touch_offset = spawn if PartyNetworkBridge.local_player_id == _target() else Vector2.ZERO
	_reset_timer_tick()

func _present() -> void:
	var a := _archer()
	var b := _target()
	var me := PartyNetworkBridge.local_player_id
	var message := "Telefonunu eğ veya sahada sürükle."
	if me == a:
		message = "Halkayı hedefin merkezine getir, sonra oku bırak."
	elif me == b:
		message = "Telefonunu eğerek veya sürükleyerek hedeften kaç."
	else:
		message = "Atışı izliyorsun. Roller sırayla değişir."
	_set_stage(("İSABET!" if result == 1 else "HEDEF KAÇTI!") if result else ("YAY SENDE" if me == a else ("HEDEF SENSİN" if me == b else "ATIŞ SIRASI")), message if result == 0 else "%s +1" % roster[a if result == 1 else b], MINT if result != 2 else PEACH)
	roles.text = "%d/%d  ·  %s → %s" % [turn,2*ids.size(),roster[a],roster[b]]
	if team_mode:
		roles.text += "\n%s + %s  /  %s + %s" % [roster[0],roster[2],roster[1],roster[3]]
	center_button.visible=result==0 and me in [a,b]
	if result:
		PartyAudio.play("answer" if result==1 else "pass")
	fire.visible = me == a and result == 0
	fire.disabled = pending or remaining > TURN_SECONDS-0.75
	arena.queue_redraw()

func _on_tilt(pitch: float, roll: float) -> void:
	if turn == 0 or result != 0 or finished or pending:
		return
	var sample := Vector2(roll,pitch)
	if not calibrated:
		baseline = sample
		calibrated = true
	var delta_pitch := wrapf(sample.y-baseline.y,-PI,PI)
	var horizontal := sample.x-baseline.x
	var gravity := Input.get_accelerometer().normalized()
	var magnetic := Input.get_magnetometer()
	var forward := Vector3.FORWARD-gravity*Vector3.FORWARD.dot(gravity)
	var north := magnetic-gravity*magnetic.dot(gravity)
	if gravity.length_squared() > 0.5 and forward.length() > 0.28 and north.length() > 3:
		var bearing := forward.signed_angle_to(north,gravity)
		if not north_ready:
			north_zero = bearing
			north_ready = true
		horizontal += wrapf(bearing-north_zero,-PI,PI)
	var pos := (Vector2(horizontal,delta_pitch)*1.8+touch_offset).clamp(Vector2(-1,-1),Vector2.ONE)
	var me := PartyNetworkBridge.local_player_id
	position_by_id[me] = position_by_id[me].lerp(pos,0.45)

func _drag(event: InputEvent) -> void:
	if event is InputEventScreenDrag or (event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0):
		touch_offset = (touch_offset+event.relative/Vector2(maxf(arena.size.x*0.42,1),maxf(arena.size.y*0.42,1))).clamp(Vector2(-1,-1),Vector2.ONE)

		if turn>0 and result==0 and not pending:
			position_by_id[PartyNetworkBridge.local_player_id]=touch_offset

func _shoot() -> void:
	if finished or turn == 0 or result or pending or remaining > TURN_SECONDS-0.75 or PartyNetworkBridge.local_player_id != _archer():
		return
	pending = true
	fire.disabled = true
	if _host():
		_judge()
	else:
		_send_input()

func _judge() -> void:
	_score(1 if position_by_id[_archer()].distance_to(position_by_id[_target()]) <= 0.24 else 2)

func _score(outcome: int) -> void:
	result = outcome
	points[_archer() if outcome == 1 else _target()] += 1
	remaining = RESULT_SECONDS
	_show_scores(points)
	_present()
	_broadcast()

func _finish() -> void:
	var winners: Array[int] = []
	var top := -1
	for id in ids:
		var count := points[id]+points[(id+2)%4] if team_mode else points[id]
		if count > top:
			top = count
			winners.clear()
		if count == top:
			winners.append(id)
	var winner := winners[0] if winners.size() == (2 if team_mode else 1) else 255
	_end_screen(winner)
	finish_party_round(winner)

func _end_screen(winner: int) -> void:
	finished = true
	fire.hide()
	center_button.hide()
	timer_bar.hide()
	var title := "BERABERE"
	if winner in ids:
		title = "%s kazandı!" % roster[winner]
		if team_mode:
			title = "%s ve %s kazandı!" % [roster[winner],roster[(winner+2)%4]]
	_set_stage(title,"Atışlar tamamlandı.",GOLD)
	result = winner
	arena.hide()

func _process(delta: float) -> void:
	if turn == 0:
		return
	until_send -= delta
	if until_send <= 0:
		until_send = 0.10
		if _host():
			_broadcast()
		elif not finished:
			_send_input()
	if finished:
		return
	remaining = maxf(0,remaining-delta)
	timer_bar.value = remaining/(TURN_SECONDS if result == 0 else RESULT_SECONDS)
	if result == 0:
		fire.disabled = pending or remaining > TURN_SECONDS-0.75
		update_timer_tick(remaining,3)
	if _host() and remaining == 0:
		if result == 0:
			_score(2)
		else:
			_next_turn()
	arena.queue_redraw()

func _coords(cmd: int,id: int) -> PackedByteArray:
	var p := position_by_id[id]
	return PackedByteArray([cmd,turn,id,roundi(127+p.x*120),roundi(127+p.y*120)])

func _send_input() -> void:
	var me := PartyNetworkBridge.local_player_id
	if result == 0 and me in [_archer(),_target()]:
		send_game_action(0,_coords(SHOT if pending else INPUT,me))

func _broadcast() -> void:
	send_game_action(255,PackedByteArray([POINTS,points[0],points[1],points[2],points[3]]))
	if finished:
		send_game_action(255,PackedByteArray([END,turn,result]))
		return
	send_game_action(255,PackedByteArray([STATE,turn,result,ceili(remaining*10)]))
	for id in [_archer(),_target()]:
		send_game_action(255,_coords(AIM,id))

func _on_network_packet(sender:int,target:int,game:int,_heading:int,seed_value:int,data:PackedByteArray) -> void:
	if game != 5 or seed_value != lobby_tag or data.size() < 5 or sender not in ids:
		return
	var cmd := data[0]
	if _host():
		if finished or turn == 0 or result or target != 0 or data[1] != turn or sender != data[2] or sender not in [_archer(),_target()] or cmd not in [INPUT,SHOT]:
			return
		position_by_id[sender] = _decode(data)
		if cmd == SHOT and sender == _archer() and remaining <= TURN_SECONDS-0.75:
			_judge()
	elif sender == 0 and target == 255:
		if cmd == POINTS:
			for id in ids:
				points[id] = maxi(points[id],data[id+1])
			_show_scores(points)
		elif not finished and cmd == END:
			_end_screen(data[2])
		elif not finished and cmd == STATE and data[1] >= maxi(turn,1) and data[1] <= ids.size()*2:
			if data[1] == turn and data[2] < result:
				return
			var changed := turn != data[1] or result != data[2]
			if turn != data[1]:
				position_by_id.fill(Vector2.ZERO)
				turn=data[1]
				_reset_input()
			turn = data[1]
			result = data[2]
			remaining = data[3]/10.0
			if changed:
				_present()
		elif not finished and cmd == AIM and data[1] == turn and data[2] in ids and data[2] != PartyNetworkBridge.local_player_id:
			position_by_id[data[2]] = _decode(data)

func _decode(data:PackedByteArray) -> Vector2:
	return ((Vector2(data[3],data[4])-Vector2(127,127))/120).clamp(Vector2(-1,-1),Vector2.ONE)

func _draw_field() -> void:
	if turn == 0:
		return
	var c := arena.size*0.5
	var extent := c-Vector2(23,23)
	arena.draw_rect(Rect2(Vector2.ZERO,arena.size),Color("#253b74"))
	for column in range(1,8):
		var x := arena.size.x*column/8.0
		arena.draw_line(Vector2(x,0),Vector2(x,arena.size.y),Color(1,1,1,0.055),1)
	for row in range(1,4):
		var y := arena.size.y*row/4.0
		arena.draw_line(Vector2(0,y),Vector2(arena.size.x,y),Color(1,1,1,0.055),1)
	var t := c+position_by_id[_target()]*extent
	var a := c+position_by_id[_archer()]*extent
	arena.draw_set_transform(t,0,extent*0.24)
	arena.draw_arc(Vector2.ZERO,1,0,TAU,48,Color("#ffbc85"),0.06,true)
	arena.draw_set_transform(Vector2.ZERO)
	for radius in [12,8,4]:
		arena.draw_circle(t,radius,PEACH if radius!=8 else CREAM,true,-1,true)
	arena.draw_arc(a,13,0,TAU,32,MINT,2,true)
	arena.draw_line(a-Vector2(19,0),a+Vector2(19,0),MINT,1,true)
	arena.draw_line(a-Vector2(0,19),a+Vector2(0,19),MINT,1,true)
	if result and not prefer_reduced_motion:
		var progress:=clampf((RESULT_SECONDS-remaining)*3.0,0,1)
		var tail:=Vector2(c.x,arena.size.y-15).lerp(a,progress)
		arena.draw_line(tail,tail+Vector2(0,-16),GOLD,3,true)
	if PartyNetworkBridge.local_player_id == _archer():
		var bow := Vector2(c.x,arena.size.y-12)
		arena.draw_arc(bow,22,PI,TAU,22,GOLD,3,true)
		arena.draw_line(bow-Vector2(22,0),bow+Vector2(22,0),CREAM,1,true)
		arena.draw_line(bow,bow+Vector2(0,-26),CREAM,2,true)

