extends PrivateTableGame

var goal := 752
var phase := 0
var started := 0
var times := [65535,65535,65535,65535]
var locked := false
var stop: Button
var winner := 255

func _ready() -> void:
	game_id = 6
	super._ready()
	_make_screen("İÇİNDEN SAY",GOLD)
	score_row.hide()
	timer_bar.hide()
	stop = _button("DUR",CREAM,36)
	stop.custom_minimum_size=Vector2(148,148)
	stop.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
	for state in ["normal","hover","pressed","focus"]:
		var face:=_box(Color("#bd263e") if state=="pressed" else Color("#db344c"),74,8)
		face.shadow_size=3 if state=="pressed" else 6
		face.shadow_color=Color("#811e39")
		stop.add_theme_stylebox_override(state,face)
	for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color"]:
		stop.add_theme_color_override(state,CREAM)
	stop.pressed.connect(_press)
	stage_content.add_child(stop)
	stop.hide()
	_set_stage("İÇİNDEN SAY","Hedef süreyi aklında tut. Geri sayım bitince içinden say ve düğmeye bas.",GOLD)

func begin_party_round() -> void:
	goal = randi_range(450,1099)
	phase = 1
	publish()

func state_for(_id:int) -> PackedByteArray:
	var data := PackedByteArray([phase,goal&255,goal>>8,winner])
	for value:int in times:
		data.append(value&255)
		data.append(value>>8)
	return data

func present(data:PackedByteArray) -> void:
	phase = data[0]
	goal = data.decode_u16(1)
	winner = data[3]
	started = Time.get_ticks_msec()
	if phase == 1:
		_set_stage("%.2f sn" % (goal/100.0),"Bu süreyi aklında tut.",GOLD)
	else:
		stop.hide()
		var lines := PackedStringArray()
		for id in ids:
			var value := data.decode_u16(4+2*id)
			lines.append("%s   %s" % [roster[id],("%.2f sn  ·  fark %.2f" % [value/100.0,absi(value-goal)/100.0]) if value!=65535 else "Süre doldu"])
		_set_stage("%s en yakın!" % roster[winner] if winner in ids else "Berabere / puan yok","Hedef %.2f sn\n%s" % [goal/100.0,"\n".join(lines)],MINT)

func _press() -> void:
	var elapsed := Time.get_ticks_msec()-started-5500
	if phase != 1 or locked or elapsed < 0:
		return
	locked = true
	stop.hide()
	var value := clampi(roundi(elapsed/10.0),0,6000)
	_set_stage("Süren kaydedildi","Diğer oyuncular bekleniyor.",MINT)
	submit(1,value&255,value>>8)

func act(sender:int,data:PackedByteArray) -> void:
	if phase==1 and data[0]==1 and times[sender]==65535 and Time.get_ticks_msec()-started>=5500 and data.decode_u16(1)<=6000:
		times[sender]=data.decode_u16(1)

func tick_game(_delta:float) -> void:
	if phase != 1:
		return
	var elapsed := Time.get_ticks_msec()-started
	if not locked and elapsed >= 2500:
		var number := ceili((5500-elapsed)/1000.0)
		if number>0:
			update_timer_tick(number,3)
		var title := str(number) if number>0 else "İçinden say…"
		if headline.text != title:
			_set_stage(title,"Hedef %.2f sn" % (goal/100.0),GOLD if number>0 else MINT)
		stop.visible = number <= 0
	if me()!=0:
		return
	for id in ids:
		if times[id]==65535 and elapsed < 5500+goal*10+12000:
			return
	var best := 65535
	for id in ids:
		if times[id]==65535:
			continue
		var diff := absi(times[id]-goal)
		if diff<best:
			winner=id
			best=diff
		elif diff==best:
			winner=255
	phase=2
	publish()
	finish_party_round(winner)
