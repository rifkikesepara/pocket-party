extends PrivateTableGame

const CardFace := preload("res://minigames/renk/PrintedCard.gd")
const COLORS := ["Mercan","Bal","Nane","Mavi"]
const TINT := [Color("#ffa68f"),GOLD,MINT,Color("#b1caff")]
const PLAY := 1
const DRAW := 2
const PASS := 3
const ACCEPT := 4
const CHALLENGE := 5
const CATCH := 6
const NONE := 255
var deck: Array = []
var pile: Array = []
var hands := {}
var turn_id := 0
var direction := 1
var color_id := 0
var drawn := NONE
var accused := NONE
var illegal_four := false
var vulnerable := NONE
var initial_hand:=7
var full_match:=false
var totals: Array[int]=[0,0,0,0]
var next_hand_at:=0
var dealer:=0
var won := NONE
var event := 0
var actor := 0
var view := PackedByteArray()
var selected := -1
var pointer_id:=-2
var picked:=-1
var pointer_start:=Vector2.ZERO
var initial_scroll:=0
var sliding:=false
var ghost:CardFace
var drop_origin:=Vector2.INF
var declare := false
var hand_row := Control.new()
var hand_scroll:=ScrollContainer.new()
var flights:=Control.new()
var hand_caption:Label
var controls := VBoxContainer.new()
var seats := Control.new()
var deck_face: CardFace
var spots := {}
var last_counts := PackedByteArray()
var landing_sequence:Tween
var table_card: CardFace

func _ready() -> void:
	game_id=8
	super._ready()
	_make_screen("RENK MASASI",CREAM)
	score_row.hide()
	timer_bar.hide()
	var felt:=ColorRect.new()
	felt.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var felt_material:=ShaderMaterial.new()
	felt_material.shader=preload("res://minigames/renk/Felt.gdshader")
	felt.material=felt_material
	stage.add_child(felt)
	stage.move_child(felt,0)
	headline.add_theme_color_override("font_color",CREAM)
	detail.add_theme_color_override("font_color",MINT)
	stage_content.add_child(seats)
	seats.custom_minimum_size.y=220
	for i in range(2):
		var bottom:=_face(-1)
		seats.add_child(bottom)
		bottom.set_meta("permanent",true)
		_place(bottom,Vector2(0.34,0.63+i*0.012),Vector2(75,110))
	deck_face=_face(-1)
	seats.add_child(deck_face)
	_place(deck_face,Vector2(0.34,0.62),Vector2(75,110))
	table_card=_face(-1)
	seats.add_child(table_card)
	_place(table_card,Vector2(0.66,0.62),Vector2(83,122))
	hand_caption=_label("ELİN",18,MINT)
	actions.add_child(hand_caption)
	hand_scroll.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	hand_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	hand_scroll.custom_minimum_size.y=160
	actions.add_child(hand_scroll)
	hand_scroll.add_child(hand_row)
	hand_row.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	hand_row.size_flags_vertical=Control.SIZE_EXPAND_FILL
	hand_scroll.resized.connect(_arrange_hand)
	actions.add_child(controls)
	add_child(flights)
	flights.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flights.mouse_filter=Control.MOUSE_FILTER_IGNORE
	flights.z_index=12
	_set_stage("Kartlar dağıtılıyor","Rengi veya işareti eşleştir. Elini ilk bitiren turu kazanır.",CREAM)

func begin_party_round() -> void:
	dealer=ids.pick_random()
	_deal()

func _deal() -> void:
	deck.clear()
	pile.clear()
	hands.clear()
	direction=1
	won=NONE
	accused=NONE
	drawn=NONE
	vulnerable=NONE
	event=0
	for suit in range(4):
		for rank in range(13):
			deck.append(suit*13+rank)
			if rank>0:
				deck.append(suit*13+rank)
	for i in range(4):
		deck.append(52)
		deck.append(53)
	deck.shuffle()
	for id in ids:
		hands[id]=[]
		_take(id,initial_hand)
	while deck.back()==53:
		deck.shuffle()
	var first:int=deck.pop_back()
	pile.append(first)
	color_id=int(first/13.0) if first<52 else NONE
	turn_id=_next(dealer)
	if first<52:
		match first%13:
			10: turn_id=_next(turn_id)
			11:
				direction=-1
				turn_id=dealer
			12:
				_take(turn_id,2)
				turn_id=_next(turn_id)
	publish()

func _next(id:int, steps:=1) -> int:
	return ids[posmod(ids.find(id)+direction*steps,ids.size())]

func _take(id:int,count:int) -> void:
	for i in range(count):
		if deck.is_empty():
			if pile.size()<2:
				return
			var top:int=pile.pop_back()
			deck.assign(pile)
			deck.shuffle()
			pile.assign([top])
		hands[id].append(deck.pop_back())

func _fits(card:int,top:int,suit:int) -> bool:
	return card>=52 or int(card/13.0)==suit or (top<52 and card%13==top%13)

func _title(card:int) -> String:
	if card>=52:
		return "Renk seç" if card==52 else "+4"
	var rank:=card%13
	return str(rank) if rank<10 else ["Atla","Yön","+2"][rank-10]

func act(sender:int,p:PackedByteArray) -> void:
	if won!=NONE:
		return
	var cmd:=p[0]
	if cmd==CATCH and vulnerable!=NONE and sender!=vulnerable:
		_take(vulnerable,2)
		vulnerable=NONE
	elif sender!=turn_id:
		return
	elif color_id==NONE:
		if cmd!=PLAY or p[2]>3:
			return
		color_id=p[2]
	elif accused!=NONE:
		if cmd not in [ACCEPT,CHALLENGE]:
			return
		if cmd==CHALLENGE and illegal_four:
			_take(accused,4)
		else:
			_take(sender,6 if cmd==CHALLENGE else 4)
			turn_id=_next(sender)
		if hands[accused].is_empty():
			won=accused
		accused=NONE
		vulnerable=NONE
	elif cmd==DRAW and drawn==NONE:
		vulnerable=NONE
		var size_before:int=hands[sender].size()
		_take(sender,1)
		if hands[sender].size()>size_before and _fits(hands[sender].back(),pile.back(),color_id):
			drawn=size_before
		else:
			turn_id=_next(sender)
	elif cmd==PASS and drawn!=NONE:
		drawn=NONE
		turn_id=_next(sender)
	elif cmd==PLAY:
		var index:=p[1]
		if index>=hands[sender].size() or (drawn!=NONE and drawn!=index):
			return
		var card:int=hands[sender][index]
		if not _fits(card,pile.back(),color_id) or p[2]>3:
			return
		illegal_four=false
		if card==53:
			for held:int in hands[sender]:
				if held<52 and int(held/13.0)==color_id:
					illegal_four=true
		hands[sender].remove_at(index)
		vulnerable=sender if hands[sender].size()==1 and p[3]==0 else NONE
		drawn=NONE
		color_id=p[2] if card>=52 else int(card/13.0)
		pile.append(card)
		var steps:=1
		if card<52:
			match card%13:
				10: steps=2
				11:
					direction= -direction
					steps=2 if ids.size()==2 else 1
				12:
					_take(_next(sender),2)
					steps=2
		if card==53:
			accused=sender
		elif hands[sender].is_empty():
			won=sender
		turn_id=_next(sender,steps)
	else:
		return
	event=cmd
	actor=sender
	if won!=NONE:
		for seat in ids:
			for card:int in hands[seat]:
				totals[won]+=50 if card>=52 else (20 if card%13>=10 else card%13)
	publish()
	if won!=NONE:
		if full_match and totals[won]<500:
			next_hand_at=Time.get_ticks_msec()+6000
		else:
			finish_party_round(won)

func tick_game(_delta:float) -> void:
	if me()==0 and next_hand_at>0 and Time.get_ticks_msec()>=next_hand_at:
		next_hand_at=0
		dealer=ids[(ids.find(dealer)+1)%ids.size()]
		_deal()

func state_for(id:int) -> PackedByteArray:
	var data:=PackedByteArray([turn_id,pile.back(),color_id,int(direction>0),drawn if turn_id==id else NONE,accused,vulnerable,won,event,actor])
	for seat in range(4):
		data.append(hands.get(seat,[]).size())
	data.append_array(PackedByteArray(hands[id]))
	for total in totals:
		data.append(total&255)
		data.append(total>>8)
	return data

func _clear(row:Control) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()

func _face(value:int) -> CardFace:
	var face:=CardFace.new()
	face.card=value
	face.reduced=prefer_reduced_motion
	return face

func _arrange_hand() -> void:
	var count:=hand_row.get_child_count()
	if count==0:
		return
	var width:=clampf(hand_scroll.size.x*0.23,72,91)
	var step:=clampf((hand_scroll.size.x-width-10)/maxf(1,count-1),39,width+5)
	var spread:=width+step*(count-1)
	hand_row.custom_minimum_size=Vector2(spread+10,146)
	var left:=maxf(5,(hand_scroll.size.x-spread)/2)
	for i in range(count):
		var slot:=hand_row.get_child(i) as Button
		var side:float=(i-(count-1)/2.0)/maxf(1,(count-1)/2.0)
		slot.size=Vector2(width,width*1.48)
		slot.position=Vector2(left+step*i,16+6*side*side)
		slot.z_index=count+1 if i==selected else i
		var face:=slot.get_child(0) as CardFace
		face.pose(i==selected,0 if selected==i else side*0.065,true)

func _place(item:Control,spot:Vector2,extent:Vector2) -> void:
	item.anchor_left=spot.x
	item.anchor_right=spot.x
	item.anchor_top=spot.y
	item.anchor_bottom=spot.y
	item.offset_left=-extent.x/2
	item.offset_right=extent.x/2
	item.offset_top=-extent.y/2
	item.offset_bottom=extent.y/2

func _fly(start:Vector2, end:Vector2, delay:float, value:int, reveal:bool) -> Tween:
	var tile:=_face(-1 if reveal else value)
	flights.add_child(tile)
	tile.size=Vector2(74,109)
	tile.pivot_offset=tile.size*0.5
	tile.hide()
	var motion:=tile.create_tween()
	motion.tween_interval(delay)
	motion.tween_callback(tile.show)
	motion.tween_method(_travel.bind(tile,start,end,value,reveal),0.0,1.0,0.48)
	motion.tween_callback(tile.queue_free)
	return motion

func _travel(t:float,tile:CardFace,start:Vector2,end:Vector2,value:int,reveal:bool) -> void:
	var progress:=smoothstep(0,1,t)
	var arc:=sin(t*PI)
	tile.position=start.lerp(end,progress)-tile.pivot_offset-Vector2(0,36*arc)
	tile.rotation=lerpf(-0.18,0.05,progress)+0.32*arc
	var width:=absf(cos(PI*t)) if reveal else 1.0
	tile.scale=Vector2(maxf(0.04,width),1)*(0.82+0.28*arc+0.12*t)
	if reveal and t>=0.5 and tile.card!=value:
		tile.card=value
		tile.queue_redraw()

func present(data:PackedByteArray) -> void:
	_cancel_pointer()
	view=data.slice(0,data.size()-8)
	for id in range(4):
		totals[id]=data.decode_u16(data.size()-8+id*2)
	selected= -1
	declare=false
	for old in seats.get_children():
		if old!=deck_face and old!=table_card and not old.has_meta("permanent"):
			seats.remove_child(old)
			old.queue_free()
	spots[me()]=Vector2(0.5,0.98)
	for i in range(1,ids.size()):
		var seat:=ids[(ids.find(me())+i)%ids.size()]
		var label:=_label("%s\n%d kart" % [roster[seat],view[10+seat]],18,CREAM)
		label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size",16)
		label.add_theme_stylebox_override("normal",_box(Color("#233951") if view[0]!=seat else Color("#31675e"),10,2))
		label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
		label.max_lines_visible=2
		label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		var spot:=Vector2(0.5,0.13)
		if ids.size()>2 and i==1:
			spot=Vector2(0.17,0.24)
		elif ids.size()>2 and i==ids.size()-1:
			spot=Vector2(0.83,0.24)
		spots[seat]=spot
		for mini in range(3):
			var sleeve:=_face(-1)
			seats.add_child(sleeve)
			sleeve.lean=(mini-1)*0.18
			_place(sleeve,spot,Vector2(15,21))
			sleeve.offset_left+=mini*6-6
			sleeve.offset_right+=mini*6-6
			sleeve.offset_top-=23
			sleeve.offset_bottom-=23
		seats.add_child(label)
		_place(label,spot,Vector2(84,42))
	var suit:=view[2]
	var accent:=Color("#105056")
	var title: String = "Sıra sende" if view[0]==me() else "Sıra %s oyuncusunda" % roster[view[0]]
	var note:= ("%s  ·  " % COLORS[suit] if suit<4 else "")+("Saat yönünde" if view[3] else "Saat yönünün tersine")
	if view[7]!=NONE:
		title="%s kazandı!" % roster[view[7]]
		note="Elini bitirdi · +1 parti puanı"
		if full_match:
			note="%d / 500 puan · %s" % [totals[view[7]],"Yeni el geliyor" if totals[view[7]]<500 else "Maç tamamlandı"]
	elif full_match and view[5]==NONE and view[6]==NONE:
		note+=" · Puanın %d / 500" % totals[me()]
	elif view[5]!=NONE:
		note="+4 oynandı. Sıradaki oyuncu kabul edebilir veya itiraz edebilir."
	elif view[6]!=NONE:
		note="%s son kartını söylemedi!" % roster[view[6]]
	_set_stage(title,note,accent)
	if landing_sequence and landing_sequence.is_valid():
		landing_sequence.kill()
	table_card.modulate.a=1.0
	table_card.scale=Vector2.ONE
	table_card.card=view[1]
	table_card.lean=0.055
	table_card.queue_redraw()
	hand_caption.text="ELİN  ·  %d KART" % (view.size()-14)
	if view[0]==me() and view[7]==NONE and view[5]==NONE:
		hand_caption.text+="   ·   Ortaya sürükle"
	_clear(hand_row)
	for i in range(14,view.size()):
		var value:=view[i]
		var index:=i-14
		var button:=Button.new()
		button.flat=true
		button.clip_contents=false
		for state in ["normal","disabled","pressed","hover","focus"]:
			button.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		var name_text:String=(COLORS[int(value/13.0)] if value<52 else "Joker")+" · "+_title(value)
		button.accessibility_name=name_text
		button.tooltip_text=name_text
		button.disabled=view[7]!=NONE or view[0]!=me() or view[5]!=NONE or suit==NONE or not _fits(value,view[1],suit) or (view[4]!=NONE and view[4]!=index)
		hand_row.add_child(button)
		var face:=_face(value)
		button.add_child(face)
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.playable=not button.disabled or view[0]!=me()
		button.pressed.connect(_select.bind(index))
	_arrange_hand()
	if view[8]!=0:
		PartyAudio.play("card_draw" if view[8] in [DRAW,ACCEPT,CHALLENGE,CATCH] else "card_place")
	if not prefer_reduced_motion:
		var origin:=seats.global_position-flights.global_position
		var deck_center:=origin+seats.size*Vector2(0.34,0.62)
		var discard_center:=origin+seats.size*Vector2(0.66,0.62)
		var hand_center:=hand_scroll.global_position-flights.global_position+hand_scroll.size/2
		if view[8]==PLAY:
			var source:Vector2=hand_center if view[9]==me() else origin+spots[view[9]]*seats.size
			if view[9]==me() and drop_origin!=Vector2.INF:
				source=drop_origin-flights.global_position
			_fly(source,discard_center,0,view[1],view[9]!=me())
			table_card.modulate.a=0.25
			table_card.pivot_offset=table_card.size*0.5
			landing_sequence=create_tween()
			landing_sequence.tween_interval(0.39)
			landing_sequence.tween_property(table_card,"modulate:a",1.0,0.08)
			landing_sequence.parallel().tween_property(table_card,"scale",Vector2(1.10,0.97),0.08)
			landing_sequence.tween_property(table_card,"scale",Vector2.ONE,0.19).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		for seat in ids:
			var gained:int=view[10+seat]-(last_counts[seat] if last_counts.size()==4 and view[8]!=0 else 0)
			for i in range(mini(gained,7)):
				var destination:Vector2=hand_center if seat==me() else origin+spots[seat]*seats.size
				var value:=view[view.size()-1-i] if seat==me() else -1
				_fly(deck_center,destination,0.075*i+0.035*ids.find(seat),value,seat==me())
	drop_origin=Vector2.INF
	last_counts=view.slice(10,14)
	_options()

func _cancel_pointer() -> void:
	if picked>=0 and picked<hand_row.get_child_count():
		hand_row.get_child(picked).get_child(0).show()
	pointer_id=-2
	picked=-1
	sliding=false
	if is_instance_valid(ghost):
		ghost.queue_free()
		ghost=null
	if is_instance_valid(table_card):
		table_card.chosen=false
		table_card.queue_redraw()

func _input(event:InputEvent) -> void:
	if not is_instance_valid(hand_scroll) or view.is_empty():
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_pointer_down(event.index,event.position)
		elif event.index==pointer_id:
			_pointer_up(event.position,event.canceled)
	elif event is InputEventScreenDrag and event.index==pointer_id:
		_pointer_move(event.position)
	elif not OS.has_feature("mobile"):
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pointer_down(-1,event.position)
			elif pointer_id==-1:
				_pointer_up(event.position,event.canceled)
		elif event is InputEventMouseMotion and pointer_id==-1:
			_pointer_move(event.position)

func _pointer_down(id:int,point:Vector2) -> void:
	if pointer_id!=-2 or not hand_scroll.get_global_rect().has_point(point):
		return
	var highest:=-1
	for i in range(hand_row.get_child_count()):
		var button:=hand_row.get_child(i) as Button
		if button.get_child(0).visible and button.get_global_rect().has_point(point) and button.z_index>=highest:
			picked=i
			highest=button.z_index
	if picked<0:
		return
	pointer_id=id
	pointer_start=point
	initial_scroll=hand_scroll.scroll_horizontal
	get_viewport().set_input_as_handled()

func _pointer_move(point:Vector2) -> void:
	var delta:=point-pointer_start
	if not sliding and not is_instance_valid(ghost):
		if absf(delta.x)>10 and absf(delta.x)>absf(delta.y):
			sliding=true
		elif delta.y < -9 and not hand_row.get_child(picked).disabled:
			hand_row.get_child(picked).get_child(0).hide()
			ghost=_face(view[14+picked])
			flights.add_child(ghost)
			ghost.size=Vector2(79,116)
			ghost.pivot_offset=ghost.size*0.5
	if sliding:
		hand_scroll.scroll_horizontal=initial_scroll-roundi(delta.x)
	elif is_instance_valid(ghost):
		ghost.global_position=point-ghost.size*0.5
		ghost.rotation=0 if prefer_reduced_motion else clampf(delta.x*0.002,-0.16,0.16)
		table_card.chosen=stage.get_global_rect().has_point(point)
		table_card.queue_redraw()
	get_viewport().set_input_as_handled()

func _pointer_up(point:Vector2,canceled:bool) -> void:
	var index:=picked
	var dragged:=is_instance_valid(ghost)
	var tap:=not sliding and not dragged and point.distance_to(pointer_start)<12
	var drop:=dragged and stage.get_global_rect().has_point(point)
	var button:=hand_row.get_child(index) as Button
	var returning:Tween
	if dragged and not drop and not prefer_reduced_motion:
		var start:=ghost.global_position+ghost.size*0.5-flights.global_position
		var target:=button.global_position+button.size*0.5-flights.global_position
		returning=_fly(start,target,0,view[14+index],false)
	_cancel_pointer()
	if returning:
		var face:=button.get_child(0) as CardFace
		face.hide()
		returning.tween_callback(face.show)
	get_viewport().set_input_as_handled()
	if canceled or button.disabled or not (tap or drop):
		return
	_select(index)
	if drop:
		drop_origin=point
		if view[14+index]<52:
			hand_row.get_child(index).get_child(0).hide()
			_play(0)

func _select(index:int) -> void:
	selected=index
	drop_origin=Vector2.INF
	for i in range(hand_row.get_child_count()):
		var slot:=hand_row.get_child(i) as Button
		slot.z_index=hand_row.get_child_count()+1 if i==index else i
		var face:=slot.get_child(0) as CardFace
		face.pose(i==index,0 if i==index else (i-(hand_row.get_child_count()-1)*0.5)*0.012)
	_options()

func _option(title:String,cb:Callable,tint:=CREAM,parent:Control=controls) -> void:
	var button:=_button(title,tint,20)
	button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button.pressed.connect(cb)
	parent.add_child(button)

func _options() -> void:
	_clear(controls)
	if view[7]!=NONE:
		return
	if view[6]!=NONE and view[6]!=me():
		_option("Son kartı yakala",submit.bind(CATCH),PEACH)
	if view[0]!=me():
		return
	if view[5]!=NONE:
		_option("4 kart çek",submit.bind(ACCEPT))
		_option("İtiraz et · haksızsan 6 çek",submit.bind(CHALLENGE))
		return
	var action_row:=HBoxContainer.new()
	action_row.add_theme_constant_override("separation",8)
	controls.add_child(action_row)
	if view[2]!=NONE:
		if view.size()==16:
			_option("✓ Son kart!" if declare else "Son kart de",_toggle_declare,MINT,action_row)
		_option("Pas geç" if view[4]!=NONE else "Kart çek",submit.bind(PASS if view[4]!=NONE else DRAW),CREAM,action_row)
	if selected<0 and view[2]!=NONE:
		return
	if view[2]==NONE or view[14+selected]>=52:
		var row:=HBoxContainer.new()
		controls.add_child(row)
		for suit in range(4):
			_option(COLORS[suit],_play.bind(suit),TINT[suit],row)
	else:
		_option("Kartı oyna",_play.bind(0),GOLD,action_row)

func _toggle_declare() -> void:
	declare=not declare
	_options()

func _play(suit:int) -> void:
	submit(PLAY,maxi(0,selected),suit,int(declare))
