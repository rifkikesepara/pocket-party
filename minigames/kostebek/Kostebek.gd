extends PrivateTableGame

const PAIRS := [["Pusula","Harita"],["Keman","Viyola"],["Limon","Misket limonu"],["Tünel","Köprü"],["Teleskop","Dürbün"],["Şemsiye","Yağmurluk"],["Kamp","Piknik"],["Göl","Gölet"],["Tramvay","Metro"],["Karavan","Çadır"],["Buz pisti","Kayak pisti"],["Simit","Açma"],["Perde","Panjur"],["Fener","Meşale"],["Kano","Kayık"],["Vapur","Feribot"],["Mikroskop","Büyüteç"],["Deniz feneri","Gözetleme kulesi"],["Kütüphane","Kitapçı"],["Reçel","Marmelat"]]
var phase:=0
var mole:=0
var word_pair:=0
var turn:=0
var attempts:=0
var ballot:={}
var picked:=false
var since:=0
var winners:=0

func _ready() -> void:
	game_id=9
	super._ready()
	_make_screen("KÖSTEBEK",GOLD)
	score_row.hide()
	timer_bar.hide()
	_set_stage("Gizli kelime","Kelimeyi söylemeden bir ipucu ver. Farklı kelimeyi alan köstebeği bulun.",GOLD)

func begin_party_round() -> void:
	mole=ids.pick_random()
	word_pair=randi_range(0,PAIRS.size()-1)
	phase=1
	publish()

func state_for(id:int) -> PackedByteArray:
	return PackedByteArray([phase,word_pair*2+int(id==mole),turn,attempts,winners,mole if phase==3 else 255])

func present(p:PackedByteArray) -> void:
	phase=p[0]
	turn=p[2]
	since=Time.get_ticks_msec()
	picked=false
	for node in actions.get_children():
		actions.remove_child(node)
		node.queue_free()
	match phase:
		1:
			var word:String=PAIRS[int(p[1]/2.0)][p[1]%2]
			_set_stage(word,"Gizli kelimen · İpucu sırası %s oyuncusunda." % roster[ids[turn]],GOLD)
			if ids[turn]==me():
				_action("İpucumu söyledim",1,0)
		2:
			_set_stage("Köstebek kim?","Farklı kelimeyi aldığını düşündüğün kişiye oy ver.",PEACH)
			for id in ids:
				if id!=me():
					_action(roster[id],2,id)
			if ids.size()==2:
				_action("Ben köstebeğim",2,me())
		3:
			var names:=PackedStringArray()
			for id in ids:
				if p[4] & (1<<id):
					names.append(roster[id])
			_set_stage("Köstebek · %s" % roster[p[5]],"Puan alan: "+", ".join(names),MINT)

func _action(caption:String,cmd:int,id:int) -> void:
	var button:=_button(caption,CREAM)
	actions.add_child(button)
	button.pressed.connect(func()->void:
		if not picked:
			picked=true
			for child in actions.get_children():
				child.disabled=true
			submit(cmd,id)
	)

func act(sender:int,p:PackedByteArray) -> void:
	if phase==1 and p[0]==1 and sender==ids[turn]:
		advance_clue()
	elif phase==2 and p[0]==2 and p[1] in ids and (sender!=p[1] or ids.size()==2) and not ballot.has(sender):
		ballot[sender]=p[1]
		if ballot.size()==ids.size():
			resolve_votes()

func advance_clue() -> void:
	turn+=1
	if turn==ids.size():
		turn=0
		phase=2
		ballot.clear()
	publish()

func resolve_votes() -> void:
	var counts:={}
	for id:int in ballot.values():
		counts[id]=int(counts.get(id,0))+1
	var best:=0
	var top:Array[int]=[]
	for id:int in counts:
		if counts[id]>best:
			best=counts[id]
			top.clear()
		if counts[id]==best:
			top.append(id)
	if top.size()!=1 and attempts==0:
		attempts+=1
		phase=1
		publish()
		return
	winners=(roster_bits() & ~(1<<mole)) if top==[mole] else (1<<mole)
	phase=3
	publish()
	finish_party_round(16+winners)

func tick_game(_delta:float) -> void:
	if me()!=0 or phase not in [1,2] or Time.get_ticks_msec()-since<30000:
		return
	if phase==1:
		advance_clue()
	else:
		resolve_votes()
