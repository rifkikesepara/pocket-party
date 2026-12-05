extends PartyGameScreen

signal settings_requested
const PORT:=42439
const SCENES:=["dinamit/MasaDinamit","denge/Denge","cevir/Cevir","kim_bilir/KimBilir","yay/Yay","saniye/Saniye","koy/Koy","renk/Renk","kostebek/Kostebek"]
var auto_host:=false
var radio:=preload("res://menu/RoomRadio.gd").new()
var via_radio:=false
var sightings:={}
var seen_at:={}
var discovery:=PacketPeerUDP.new()
var beacon_clock:=0
var search_clock:=0
var server_open:=false
var room_list:VBoxContainer
var config:=PartySeries.new()
var multi_round:=true
var network:=ENetMultiplayerPeer.new()
var nickname:=""
var look:=0
var portrait:=PackedByteArray()
var looks:={}
var portraits:={}
var textures:={}
var hosting:=false
var connected:=false
var my_id:=0
var address:LineEdit
var names:={}
var totals:={}
var selected:Array[int]=[]
var order:Array=[]
var round_no:=0
var room_phase:="setup"
var tables:Array=[]
var my_table:Array=[]
var prepared:={}
var results:={}
var departed:Array[int]=[]
var game:MiniGameBase
var generation:=0
var previous_seat:=0
var wait_since:=0
var in_flight:=false
var clue_order:Array=[]
var clue_index:=0
var spy:=0
var secret_pair:=0
var votes:={}
var revote:=false
var due:=0
var ballots_locked:=false
var result_note:=""

func _ready()->void:
	_make_screen("PARTİ LOBİSİ",MINT)
	score_row.hide()
	timer_bar.hide()
	stage.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
	previous_seat=PartyNetworkBridge.local_player_id
	network.peer_disconnected.connect(_gone)
	add_child(radio)
	radio.title=nickname
	radio.transmit.connect(PartyNetworkBridge.send_room_radio)
	PartyNetworkBridge.room_radio_frame.connect(radio.ingest)
	radio.message.connect(_radio_message)
	radio.found.connect(_radio_found)
	radio.contact.connect(_radio_contact)
	discovery.set_broadcast_enabled(true)
	if auto_host: host_room()
	else:
		discovery.bind(PORT+1)
		_setup("Yakındaki lobiyi seç veya kurucunun Wi-Fi adresini gir.")

func _wipe()->void:
	for node in actions.get_children():
		actions.remove_child(node)
		node.queue_free()

func _btn(title:String,callback:Callable,tint:=CREAM)->void:
	var b:=_button(title,tint,20)
	actions.add_child(b)
	b.pressed.connect(callback)

func _setup(note:String)->void:
	_wipe()
	_set_stage("Yakındaki lobiler",note,MINT)
	room_list=VBoxContainer.new()
	actions.add_child(room_list)
	_list_rooms()
	address=LineEdit.new()
	address.placeholder_text="Kurucunun yerel IP adresi"
	address.custom_minimum_size.y=48
	actions.add_child(address)
	_btn("Adrese katıl",join_room)
	if not PartyNetworkBridge.is_ble_mode and Engine.has_singleton("PocketPartyBLE"):
		_btn("Bluetooth ile ara",_enable_radio)


func host_room()->void:
	if connected or in_flight: return
	server_open=network.create_server(PORT,4095)==OK
	if not server_open and not PartyNetworkBridge.is_ble_mode:
		_setup("Lobi açılamadı. Ağ bağlantısını kontrol et.")
		return
	hosting=true
	radio.serving=PartyNetworkBridge.is_ble_mode
	connected=true
	my_id=1
	names[1]=nickname
	looks[1]=look
	_store_photo(1,portrait)
	totals[1]=0
	room_phase="lobby"
	_refresh()

func join_room()->void:
	if connected or in_flight: return
	_join_ip(address.text.strip_edges())

func _join_ip(ip:String)->void:
	if connected or in_flight: return
	if not ip.is_valid_ip_address() or network.create_client(ip,PORT)!=OK:
		_setup("Geçerli bir yerel IP adresi gir.")
		return
	in_flight=true
	wait_since=Time.get_ticks_msec()
	_set_stage("Bağlanıyor",ip,CREAM)

func _gone(id:int)->void:
	if hosting and names.has(id):
		if room_phase=="done":
			if id<0: radio.forget(-id)
			if not departed.has(id): departed.append(id)
			return
		names.erase(id)
		totals.erase(id)
		looks.erase(id)
		portraits.erase(id)
		textures.erase(id)
		if id<0:
			radio.forget(-id)
			seen_at.erase(-id)
		if room_phase in ["game","clues","vote"]:
			result_note=""
			room_phase="lobby"
			_clear_game()
		_broadcast_room()

func _radio_found(peer:int,label:String)->void:
	if not hosting and not connected and not in_flight:
		_offer("b"+str(peer),label,"Bluetooth",peer)

func _offer(key:String,label:String,medium:String,peer:Variant)->void:
	var fresh:=not sightings.has(key)
	sightings[key]=[label,medium,peer,Time.get_ticks_msec()]
	if fresh: _list_rooms()

func _list_rooms()->void:
	if not is_instance_valid(room_list) or not room_list.is_inside_tree(): return
	for node in room_list.get_children():
		room_list.remove_child(node)
		node.queue_free()
	for entry:Array in sightings.values():
		var button:=_button("%s  ·  %s" % [entry[0],entry[1]],MINT,20)
		room_list.add_child(button)
		if entry[1]=="Bluetooth": button.pressed.connect(_join_radio.bind(entry[2]))
		else: button.pressed.connect(_join_ip.bind(entry[2]))

func _join_radio(peer:int)->void:
	if connected or in_flight: return
	via_radio=true
	radio.host_id=peer
	my_id=-radio.identity
	in_flight=true
	wait_since=Time.get_ticks_msec()
	seen_at[peer]=wait_since
	_control(1,["join",nickname,look])
	_set_stage("Bağlanıyor","Bluetooth lobisine katılıyorsun.",MINT)

func _radio_contact(peer:int)->void:
	if peer<0:
		if hosting: _gone(peer)
		elif via_radio and -peer==radio.host_id: _disconnected()
	else: seen_at[peer]=Time.get_ticks_msec()

func _radio_message(peer:int,p:PackedByteArray)->void:
	if hosting: _packet(-peer,p)
	elif via_radio and peer==radio.host_id:
		connected=true
		in_flight=false
		_packet(1,p)

func _disconnected()->void:
	_clear_game()
	network.close()
	if radio.host_id: radio.forget(radio.host_id)
	radio.host_id=0
	via_radio=false
	connected=false
	in_flight=false
	room_phase="setup"
	names.clear()
	looks.clear()
	portraits.clear()
	textures.clear()
	_setup("Lobi bağlantısı kapandı. Tekrar katılabilirsin.")

func _discover(now:int)->void:
	if hosting:
		if room_phase=="lobby" and server_open and now>=beacon_clock:
			beacon_clock=now+900
			var beacon:=("PP-ROOM-2 "+nickname).to_utf8_buffer()
			var destinations:=["255.255.255.255"]
			for addr in IP.get_local_addresses():
				if addr.contains(".") and not addr.begins_with("127."):
					destinations.append(addr.get_slice(".",0)+"."+addr.get_slice(".",1)+"."+addr.get_slice(".",2)+".255")
			for dest:String in destinations:
				discovery.set_dest_address(dest,PORT+1)
				discovery.put_packet(beacon)
	elif not connected and not in_flight:
		while discovery.get_available_packet_count()>0:
			var beacon:=discovery.get_packet().get_string_from_utf8()
			if beacon.begins_with("PP-ROOM-2 "):
				var ip:=discovery.get_packet_ip()
				_offer("w"+ip,beacon.substr(10).left(24),"Wi-Fi",ip)
		if now>=search_clock:
			search_clock=now+1000
			for key in sightings.keys():
				if now-sightings[key][3]>5000:
					sightings.erase(key)
					_list_rooms()

func _process(_delta:float)->void:
	var now:=Time.get_ticks_msec()
	_discover(now)
	if not connected and not in_flight: return
	if hosting:
		for peer:int in radio.guests.keys():
			if now-int(seen_at.get(peer,now))>16000: _gone(-peer)
	if via_radio:
		if now-int(seen_at.get(radio.host_id,wait_since))>16000 or (in_flight and now-wait_since>12000):
			_disconnected()
			return
	elif not hosting or server_open:
		network.poll()
		var status:=network.get_connection_status()
		if status==MultiplayerPeer.CONNECTION_DISCONNECTED or (in_flight and now-wait_since>10000):
			_disconnected()
			return
		if status!=MultiplayerPeer.CONNECTION_CONNECTED: return
		if in_flight:
			in_flight=false
			connected=true
			my_id=network.get_unique_id()
			_control(1,["join",nickname,look])
		while network.get_available_packet_count()>0:
			var sender:=network.get_packet_peer()
			_packet(sender,network.get_packet())
	if hosting and room_phase in ["clues","vote"] and now>=due:
		if room_phase=="clues": _next_clue()
		else: _grade_ballot()

func _packet(sender:int,packet:PackedByteArray)->void:
	if packet.size()<2: return
	if packet[0]==1: _receive_game(sender,packet)
	elif packet.size()<4000000:
		var message:Variant=bytes_to_var(packet.slice(1))
		if message is Array and not message.is_empty(): _receive(sender,message)

func _send(id:int,p:PackedByteArray)->void:
	if via_radio or id<0:
		radio.send(radio.host_id if via_radio else -id,p)
		return
	network.set_target_peer(id)
	network.put_packet(p)

func _control(id:int,message:Array)->void:
	var p:=PackedByteArray([0])
	p.append_array(var_to_bytes(message))
	_send(id,p)

func _broadcast_room()->void:
	for id:int in names:
		if id!=my_id:
			_control(id,["room",room_phase,names,totals,selected,round_no,order.size(),result_note,looks])
	_refresh()

func _receive(sender:int,m:Array)->void:
	if m[0]=="photo":
		if m.size()==3 and typeof(m[1])==TYPE_INT and m[2] is PackedByteArray and names.has(m[1]) and ((hosting and m[1]==sender) or (not hosting and sender==1)):
			if _store_photo(m[1],m[2]):
				if hosting:
					for peer:int in names:
						if peer not in [sender,1]: _control(peer,m)
				if room_phase=="lobby": _refresh()
		return
	if hosting:
		match m[0]:
			"clue","vote":
				if m.size()==4 and names.has(sender) and m[1]==generation and typeof(m[2])==TYPE_INT and typeof(m[3])==TYPE_INT:
					_social_action(sender,m[0],m[2],m[3])
			"join":
				if m.size()!=3 or typeof(m[2])!=TYPE_INT or names.has(sender): return
				if room_phase!="lobby":
					_control(sender,["closed"])
					return
				if sender<0:
					radio.guests[-sender]=true
					seen_at[-sender]=Time.get_ticks_msec()
				names[sender]=str(m[1]).strip_edges().left(24)
				if names[sender]=="": names[sender]="Oyuncu"
				totals[sender]=0
				looks[sender]=clampi(m[2],0,PartyProfile.AVATAR_COUNT-1)
				_broadcast_room()
				for peer:int in portraits:
					_control(sender,["photo",peer,portraits[peer]])
			"prepared":
				if m.size()==2 and room_phase=="game" and m[1]==generation and names.has(sender):
					prepared[sender]=true
					_start_ready()
			"result":
				if m.size()==3 and m[1]==generation and typeof(m[2])==TYPE_INT:
					_score_table(sender,m[2])
	elif sender==1:
		match m[0]:
			"social":
				generation=m[1]
				_draw_social(m[2],m[3],m[4],m[5],m[6])
			"closed":
				_disconnected()
			"room":
				_clear_game()
				var newly_joined:=not names.has(my_id)
				room_phase=m[1]
				names=m[2]
				totals=m[3]
				selected.assign(m[4])
				round_no=m[5]
				result_note=m[7]
				looks=m[8]
				if newly_joined:
					_store_photo(my_id,portrait)
					if not portrait.is_empty(): _control(1,["photo",my_id,portrait])
				_refresh()
			"table":
				room_phase="game"
				config.set_plan(m[4])
				multi_round=m[5]
				_mount(m[1],m[2],m[3])
				_control(1,["prepared",generation])
			"go":
				if m[1]==generation and is_instance_valid(game) and my_table[0]==my_id:
					game.begin_party_round()

func _refresh()->void:
	if room_phase=="game": return
	_wipe()
	if room_phase=="board" or room_phase=="done":
		_set_stage("Parti sonucu" if room_phase=="done" else "Tur sonucu","%d. tur" % round_no+"  "+result_note,GOLD)
		var ranked:=names.keys()
		ranked.sort_custom(func(a,b):return totals[a]>totals[b] if totals[a]!=totals[b] else a<b)
		for id in ranked:
			actions.add_child(_label("%s   ·   %d puan" % [names[id],totals[id]],22,CREAM))
		if hosting:
			_btn("Lobiye dön" if room_phase=="done" else "Sonraki tur",_advance)
		return
	var ip:=PartyNetworkBridge.get_local_lan_ip()
	var hint:="Kurucu oyunları seçiyor."
	if hosting:
		hint=("Wi-Fi · "+ip if server_open else "")+("   Bluetooth açık" if radio.serving else "")
	_set_stage("%d oyuncu" % names.size(),hint,MINT)
	if hosting:
		_btn("Partiyi başlat",_begin_party,GOLD)
		if not radio.serving and Engine.has_singleton("PocketPartyBLE"):
			_btn("Bluetooth katılımını aç",_enable_radio)
		_btn("Oyun seçimi · %d seçili" % selected.size(),func(): settings_requested.emit())
	for id:int in names:
		var row:=HBoxContainer.new()
		row.add_theme_constant_override("separation",12)
		var avatar:=PartyAvatar.new()
		avatar.avatar=looks.get(id,0)
		avatar.photo_texture=textures.get(id)
		avatar.custom_minimum_size=Vector2(46,46)
		row.add_child(avatar)
		var caption:=_label(str(names[id])+(" · Kurucu" if id==1 else ""),20,CREAM)
		caption.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		row.add_child(caption)
		actions.add_child(row)

func _enable_radio()->void:
	var previous:=PartyNetworkBridge.prefer_wifi
	PartyNetworkBridge.prefer_wifi=false
	var ok:=await PartyNetworkBridge.prepare_lobby()
	PartyNetworkBridge.prefer_wifi=previous
	radio.serving=hosting and ok and PartyNetworkBridge.is_ble_mode
	if hosting: _refresh()
	else: _setup("Yakındaki lobiyi seç veya Wi-Fi adresini gir.")
	if not ok: detail.text=PartyNetworkBridge.access_error

func apply_settings()->void:
	selected.assign(config.playlist)
	_broadcast_room()

func _store_photo(peer:int,data:PackedByteArray)->bool:
	if data.size()<4 or data.size()>16000 or portraits.has(peer): return false
	var photo:=Image.new()
	if photo.load_jpg_from_buffer(data)!=OK or photo.get_width()!=96 or photo.get_height()!=96: return false
	portraits[peer]=data
	textures[peer]=ImageTexture.create_from_image(photo)
	return true

func _toggle(id:int)->void:
	if id in selected: selected.erase(id)
	else: selected.append(id)
	_broadcast_room()

func _begin_party()->void:
	if names.size()<2 or selected.is_empty():
		_set_stage("Partiyi başlat","En az iki kişi ve bir oyun seçimi gerekiyor.",GOLD)
		return
	order=selected.duplicate()
	order.shuffle()
	while order.size()<config.round_setting:
		order.append(order[order.size()%selected.size()])
	multi_round=order.size()>1
	for id in names: totals[id]=0
	round_no=0
	_next_round()

func _advance()->void:
	if room_phase=="done":
		for peer in departed:
			names.erase(peer)
			totals.erase(peer)
			looks.erase(peer)
			portraits.erase(peer)
			textures.erase(peer)
		departed.clear()
		room_phase="lobby"
		_broadcast_room()
	else: _next_round()

func _next_round()->void:
	room_phase="game"
	round_no+=1
	generation=generation%65000+1
	tables.clear()
	prepared.clear()
	results.clear()
	result_note=""
	if order[round_no-1]==9 and names.size()>4:
		clue_order=names.keys()
		clue_order.shuffle()
		spy=clue_order.pick_random()
		secret_pair=randi_range(0,preload("res://minigames/kostebek/Kostebek.gd").PAIRS.size()-1)
		clue_index=0
		revote=false
		room_phase="clues"
		_social_publish()
		return
	var remaining:=names.keys()
	remaining.shuffle()
	while not remaining.is_empty():
		var count:=3 if remaining.size()==5 else mini(4,remaining.size())
		var table:=remaining.slice(0,count)
		remaining=remaining.slice(count)
		tables.append(table)
		for id:int in table:
			if id!=my_id:
				_control(id,["table",table,order[round_no-1],generation,config.encode_plan(),multi_round])
			else: _mount(table,order[round_no-1],generation)
	prepared[my_id]=true
	_start_ready()

func _social_publish()->void:
	due=Time.get_ticks_msec()+30000
	var words:Array=preload("res://minigames/kostebek/Kostebek.gd").PAIRS[secret_pair]
	var turn_id:int=clue_order[clue_index] if room_phase=="clues" else 0
	for id:int in names:
		var word:String=words[int(id==spy)]
		if id==my_id: _draw_social(room_phase,turn_id,word,clue_index,revote)
		else: _control(id,["social",generation,room_phase,turn_id,word,clue_index,revote])

func _draw_social(phase_name:String,turn_id:int,word:String,step:int,again:bool)->void:
	room_phase=phase_name
	ballots_locked=false
	_wipe()
	if room_phase=="clues":
		_set_stage(word,"Gizli kelimen · %s ipucu veriyor (%d/%d)." % [names[turn_id],step+1,names.size()],GOLD)
		if again: detail.text+=" Eşitlik oldu; yeni bir ipucu verin."
		if turn_id==my_id: _btn("İpucumu söyledim",_social_send.bind("clue",step,0))
	else:
		_set_stage("Köstebek kim?","Oyunu vermek için bir isim seç.",MINT)
		for id:int in names:
			if id!=my_id: _btn(names[id],_social_send.bind("vote",int(again),id))

func _social_send(cmd:String,step:int,value:int)->void:
	if ballots_locked: return
	ballots_locked=true
	for node in actions.get_children():
		if node is Button: node.disabled=true
	if hosting: _social_action(my_id,cmd,step,value)
	else: _control(1,[cmd,generation,step,value])

func _social_action(sender:int,cmd:String,step:int,value:int)->void:
	if cmd=="clue" and room_phase=="clues" and clue_index==step and clue_order[clue_index]==sender:
		_next_clue()
	elif cmd=="vote" and room_phase=="vote" and step==int(revote) and names.has(value) and sender!=value and not votes.has(sender):
		votes[sender]=value
		if votes.size()==names.size(): _grade_ballot()

func _next_clue()->void:
	clue_index+=1
	if clue_index>=clue_order.size():
		room_phase="vote"
		clue_index=0
		votes.clear()
	_social_publish()

func _grade_ballot()->void:
	var counts:={}
	for id:int in votes.values(): counts[id]=int(counts.get(id,0))+1
	var leaders:Array=[]
	var best:=0
	for id:int in counts:
		if counts[id]>best:
			best=counts[id]
			leaders.clear()
		if counts[id]==best: leaders.append(id)
	if leaders.size()!=1 and not revote:
		revote=true
		clue_index=0
		room_phase="clues"
		_social_publish()
		return
	var found:bool=leaders.size()==1 and leaders[0]==spy
	for id:int in names:
		if (id!=spy)==found: totals[id]+=1
	result_note="Köstebek: %s · %s" % [names[spy],"Bulundu" if found else "Gizli kaldı"]
	room_phase="done" if round_no==order.size() else "board"
	_broadcast_room()

func _mount(table:Array,kind:int,tag:int)->void:
	_clear_game()
	generation=tag
	my_table=table
	var seat:=table.find(my_id)
	PartyNetworkBridge.local_player_id=seat
	PartyNetworkBridge.group_sender=_send_game
	game=load("res://minigames/"+SCENES[kind-1]+".tscn").instantiate()
	for i in range(table.size()): game.roster[i]=names[table[i]]
	game.party_mode=true
	game.set("lobby_tag",tag)
	game.set("prefer_reduced_motion",PartyAudio.reduced_motion)
	if kind==4:
		game.set("short_party_round",multi_round)
		game.set("category_mask",config.categories)
		game.set("difficulty_filter",config.difficulty)
	if kind==5: game.set("team_mode",config.team_archery)
	if kind==7: game.set("two_vampires",config.two_vampires)
	if kind==8:
		game.set("initial_hand",5 if config.short_hand else 7)
		game.set("full_match",not multi_round)
	game.party_round_finished.connect(_finished)
	game.connect("leave_lobby_requested",func():leave_lobby_requested.emit())
	_margin.hide()
	add_child(game)

func _start_ready()->void:
	if prepared.size()!=names.size(): return
	for table:Array in tables:
		var leader:int=table[0]
		if leader==my_id: game.begin_party_round()
		else: _control(leader,["go",generation])

func _send_game(raw:PackedByteArray)->void:
	var p:=PackedByteArray([1,generation&255,generation>>8])
	p.append_array(raw)
	if hosting: _relay(my_id,p)
	else: _send(1,p)

func _receive_game(sender:int,p:PackedByteArray)->void:
	if room_phase!="game" or p.size()!=19 or p.decode_u16(1)!=generation: return
	if hosting: _relay(sender,p)
	elif sender==1: PartyNetworkBridge._on_raw_packet_arrived(p.slice(3))

func _relay(sender:int,p:PackedByteArray)->void:
	for table:Array in tables:
		var seat:=table.find(sender)
		if seat<0: continue
		if p[4]!=seat: return
		for id:int in table:
			if id==sender: continue
			if id==my_id: PartyNetworkBridge._on_raw_packet_arrived(p.slice(3))
			else: _send(id,p)
		return

func _finished(winner:int)->void:
	var tag:=generation
	await get_tree().create_timer(2.8).timeout
	if tag!=generation or room_phase!="game": return
	if hosting: _score_table(my_id,winner)
	else: _control(1,["result",generation,winner])

func _score_table(sender:int,winner:int)->void:
	if room_phase!="game" or results.has(sender): return
	for table:Array in tables:
		if table[0]!=sender: continue
		results[sender]=true
		var kind:int=order[round_no-1]
		for i in range(table.size()):
			if (winner==i or (kind==5 and config.team_archery and table.size()==4 and winner in range(4) and (winner+2)%4==i) or (kind in [7,9] and winner>=16 and winner<32 and ((winner-16)&(1<<i)))):
				totals[table[i]]+=1
		if results.size()==tables.size():
			_clear_game()
			room_phase="done" if round_no==order.size() else "board"
			_broadcast_room()
		return

func _clear_game()->void:
	PartyNetworkBridge.group_sender=Callable()
	PartyNetworkBridge.local_player_id=previous_seat
	if is_instance_valid(game):
		remove_child(game)
		game.queue_free()
		game=null
	if is_instance_valid(_margin): _margin.show()

func _exit_tree()->void:
	if is_instance_valid(radio): radio.close_link()
	discovery.close()
	PartyNetworkBridge.group_sender=Callable()
	PartyNetworkBridge.local_player_id=previous_seat
	network.close()
