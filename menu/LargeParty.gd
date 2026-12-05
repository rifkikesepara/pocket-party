extends PartyGameScreen

const PORT:=42439
const SCENES:=["dinamit/MasaDinamit","denge/Denge","cevir/Cevir","kim_bilir/KimBilir","yay/Yay","saniye/Saniye","koy/Koy","renk/Renk","kostebek/Kostebek"]
var network:=ENetMultiplayerPeer.new()
var nickname:=""
var choosing:=false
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
	_make_screen("KALABALIK LOBİ",MINT)
	score_row.hide()
	timer_bar.hide()
	stage.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
	previous_seat=PartyNetworkBridge.local_player_id
	network.peer_disconnected.connect(_gone)
	_setup("Aynı Wi-Fi ağına bağlan. Kurucu adresini paylaşır.")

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
	_set_stage("Birlikte oynayın",note,MINT)
	address=LineEdit.new()
	address.placeholder_text="Kurucunun yerel IP adresi"
	address.custom_minimum_size.y=48
	actions.add_child(address)
	_btn("Adrese katıl",join_room)
	_btn("Kalabalık lobi kur",host_room,GOLD)

func host_room()->void:
	if connected or in_flight: return
	if network.create_server(PORT,4095)!=OK:
		_setup("Lobi açılamadı. Ağ bağlantısını kontrol et.")
		return
	hosting=true
	connected=true
	my_id=1
	names[1]=nickname
	totals[1]=0
	room_phase="lobby"
	_refresh()

func join_room()->void:
	if connected or in_flight: return
	var ip:=address.text.strip_edges()
	if not ip.is_valid_ip_address() or network.create_client(ip,PORT)!=OK:
		_setup("Geçerli bir yerel IP adresi gir.")
		return
	in_flight=true
	wait_since=Time.get_ticks_msec()
	_set_stage("Bağlanıyor",ip,CREAM)

func _gone(id:int)->void:
	if hosting and names.has(id):
		names.erase(id)
		totals.erase(id)
		if room_phase in ["game","clues","vote"]:
			result_note=""
			room_phase="lobby"
			_clear_game()
		_broadcast_room()

func _process(_delta:float)->void:
	if not connected and not in_flight: return
	network.poll()
	var status:=network.get_connection_status()
	if status==MultiplayerPeer.CONNECTION_DISCONNECTED or (in_flight and Time.get_ticks_msec()-wait_since>10000):
		_clear_game()
		network.close()
		connected=false
		in_flight=false
		room_phase="setup"
		_setup("Bağlantı kapandı. Adresi ve aynı Wi-Fi ağında olduğunuzu kontrol et.")
		return
	if status!=MultiplayerPeer.CONNECTION_CONNECTED: return
	if in_flight:
		in_flight=false
		connected=true
		my_id=network.get_unique_id()
		_control(1,["join",nickname])
	if hosting and room_phase in ["clues","vote"] and Time.get_ticks_msec()>=due:
		if room_phase=="clues": _next_clue()
		else: _grade_ballot()
	while network.get_available_packet_count()>0:
		var sender:=network.get_packet_peer()
		var packet:=network.get_packet()
		if packet.size()<2: continue
		if packet[0]==1:
			_receive_game(sender,packet)
		elif packet.size()<4000000:
			var message:Variant=bytes_to_var(packet.slice(1))
			if message is Array and not message.is_empty():
				_receive(sender,message)

func _send(id:int,p:PackedByteArray)->void:
	network.set_target_peer(id)
	network.put_packet(p)

func _control(id:int,message:Array)->void:
	var p:=PackedByteArray([0])
	p.append_array(var_to_bytes(message))
	_send(id,p)

func _broadcast_room()->void:
	for id:int in names:
		if id!=my_id:
			_control(id,["room",room_phase,names,totals,selected,round_no,order.size(),result_note])
	_refresh()

func _receive(sender:int,m:Array)->void:
	if hosting:
		match m[0]:
			"clue","vote":
				if m.size()==4 and names.has(sender) and m[1]==generation and typeof(m[2])==TYPE_INT and typeof(m[3])==TYPE_INT:
					_social_action(sender,m[0],m[2],m[3])
			"join":
				if m.size()!=2 or names.has(sender): return
				if room_phase!="lobby":
					_control(sender,["closed"])
					return
				names[sender]=str(m[1]).strip_edges().left(24)
				if names[sender]=="": names[sender]="Oyuncu"
				totals[sender]=0
				_broadcast_room()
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
				network.close()
			"room":
				_clear_game()
				room_phase=m[1]
				names=m[2]
				totals=m[3]
				selected.assign(m[4])
				round_no=m[5]
				result_note=m[7]
				_refresh()
			"table":
				room_phase="game"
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
	_set_stage("%d oyuncu" % names.size(),"Katılmak için: "+ip if hosting else "Kurucu oyunları seçiyor.",MINT)
	if hosting:
		_btn("Partiyi başlat",_begin_party,GOLD)
		_btn("Oyun seçimi · %d seçili" % selected.size(),_toggle_choices)
		if choosing:
			for i in range(SCENES.size()):
				_btn(("✓  " if i+1 in selected else "+  ")+PartySeries.GAME_NAMES[i],_toggle.bind(i+1),MINT if i+1 in selected else CREAM)
	for id:int in names:
		actions.add_child(_label(str(names[id])+(" · Kurucu" if id==1 else ""),18,CREAM))

func _toggle_choices()->void:
	choosing=not choosing
	_refresh()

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
	for id in names: totals[id]=0
	round_no=0
	_next_round()

func _advance()->void:
	if room_phase=="done":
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
				_control(id,["table",table,order[round_no-1],generation])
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
	if kind==4: game.set("short_party_round",true)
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
			if (winner==i or (kind in [7,9] and winner>=16 and winner<32 and ((winner-16)&(1<<i)))):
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
	PartyNetworkBridge.group_sender=Callable()
	PartyNetworkBridge.local_player_id=previous_seat
	network.close()
