extends PrivateTableGame

enum { WAIT, DEAL, TALK, VOTE, VERDICT, OVER }
const EMPTY := 255
const PLACES := [["Liman","İskele"],["Sinema","Tiyatro"],["Kütüphane","Kitapçı"],["Fırın","Pastane"],["Müze","Galeri"],["Stadyum","Spor salonu"],["Tren garı","Otogar"],["Otel","Pansiyon"]]
var place_pair:=0
var clue:=""
var phase := WAIT
var night := 1
var alive := 0
var vampire := EMPTY
var partner:=EMPTY
var two_vampires:=false

func vampire_mask() -> int:
	return (1<<vampire) | ((1<<partner) if partner!=EMPTY else 0)

var role := false
var votes := {}
var expelled := EMPTY
var winning := 0
var clock := 0
var chosen := EMPTY
var ballot := VBoxContainer.new()
var clock_label: Label
var role_button: Button
var revealed := true

func _ready() -> void:
	game_id = 7
	super._ready()
	_make_screen("VAMPİR KÖYLÜ",PEACH)
	score_row.hide()
	timer_bar.hide()
	clock_label = _label("",32,CREAM,true)
	clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	actions.add_child(clock_label)
	role_button = _button("Rolü gizle",CREAM)
	role_button.pressed.connect(_flip_role)
	actions.add_child(role_button)
	role_button.hide()
	actions.add_child(ballot)
	_set_stage("KÖY TOPLANIYOR","Rolün yalnızca kendi ekranında görünecek.",PEACH)

func begin_party_round() -> void:
	place_pair=randi_range(0,PLACES.size()-1)
	alive = roster_bits()
	var candidates := ids.duplicate()
	if ids.size()==2:
		alive |= 16
		candidates.append(4)
	vampire = candidates.pick_random()
	if two_vampires and ids.size()==4:
		candidates.erase(vampire)
		partner=candidates.pick_random()
	_change(DEAL)

func _change(next:int) -> void:
	phase=next
	publish()

func state_for(id:int) -> PackedByteArray:
	return PackedByteArray([phase,night,alive,int(id in [vampire,partner] and phase!=DEAL),expelled,winning,vampire_mask() if phase==OVER else EMPTY,place_pair*2+int(id in [vampire,partner]) if phase==TALK else EMPTY])

func _name(id:int) -> String:
	return "Sessiz koltuk" if id==4 else roster.get(id,"—")

func _flip_role() -> void:
	revealed=not revealed
	_display_role()

func _display_role() -> void:
	var title := ("VAMPİRSİN" if role else "KÖYLÜSÜN") if revealed else "ROLÜN GİZLİ"
	role_button.text = "Rolü gizle" if revealed else "Rolü göster"
	var note := "Şüpheleri üzerinden uzaklaştır." if role else "Tartış, vampiri bul ve oy ver."
	note += "\nGece gördüğün yer: "+clue+". Adını söylemeden bir ipucu ver."
	if ids.size()==2:
		note += "\nSessiz koltuk da vampir olabilir. Oy kullanmaz."
	_set_stage(title,note if revealed else "Tartışma devam ediyor.",PEACH if role and revealed else MINT)

func present(data:PackedByteArray) -> void:
	phase=data[0]
	night=data[1]
	alive=data[2]
	role=data[3]!=0
	expelled=data[4]
	winning=data[5]
	if phase==TALK:
		clue=PLACES[int(data[7]/2.0)][data[7]%2]
	clock=Time.get_ticks_msec()
	chosen=EMPTY
	ballot.hide()
	role_button.visible=phase==TALK and (alive & (1<<me()))!=0
	clock_label.text=""
	match phase:
		DEAL:
			_set_stage("Roller belirleniyor…","Ekranını kendine çevir.",PEACH)
		TALK:
			if role_button.visible:
				_display_role()
			else:
				_set_stage("İzleyicisin","Köy tartışıyor.",CREAM)
		VOTE:
			_set_stage("Kimi gönderelim?","En çok oyu alan elenir. Eşitlikte herkes kalır.",GOLD)
			for child in ballot.get_children():
				ballot.remove_child(child)
				child.queue_free()
			if alive & (1<<me()):
				ballot.show()
				for id in range(5):
					if id!=me() and alive & (1<<id):
						var button := _button(_name(id),CREAM,22)
						button.pressed.connect(_vote.bind(id))
						ballot.add_child(button)
		VERDICT:
			_set_stage("Kimse elenmedi" if expelled==EMPTY else "%s elendi" % _name(expelled),"Yeni tartışma birazdan başlayacak.",GOLD)
		OVER:
			var names := PackedStringArray()
			for id in ids:
				if winning & (1<<id):
					names.append(_name(id))
			var roles:=PackedStringArray()
			for seat in range(5):
				if data[6] & (1<<seat):
					roles.append(_name(seat))
			_set_stage("Köylüler kazandı!" if (alive & data[6])==0 else "Vampirler kazandı!","Vampir: %s\n%s" % [", ".join(roles)," + ".join(names)+" · +1" if not names.is_empty() else "Köy puan alamadı."],PEACH)

func _vote(id:int) -> void:
	if chosen!=EMPTY:
		return
	chosen=id
	ballot.hide()
	_set_stage("Oyunu verdin",_name(id),MINT)
	submit(1,id)

func act(sender:int,data:PackedByteArray) -> void:
	var id := data[1]
	if phase==VOTE and data[0]==1 and id<=4 and id!=sender and alive & (1<<sender) and alive & (1<<id) and not votes.has(sender):
		votes[sender]=id

func _resolve() -> void:
	var counts := [0,0,0,0,0]
	for id:int in votes.values():
		counts[id]+=1
	var top:int=counts.max()
	expelled=counts.find(top) if top>0 and counts.count(top)==1 else EMPTY
	if expelled!=EMPTY:
		alive &= ~(1<<expelled)
		var vampires:=alive & vampire_mask()
		var villagers:=alive & ~vampire_mask()
		var village_won:=vampires==0
		if village_won or villagers==0 or (_remaining_count()<=2 and vampires!=0) or (vampires & (vampires-1))!=0:
			winning = roster_bits() & (~vampire_mask() if village_won else vampire_mask())
			_change(OVER)
			finish_party_round(16+winning)
			return
	_change(VERDICT)

func _remaining_count() -> int:
	var count:=0
	for id in range(5):
		count+=int((alive & (1<<id))!=0)
	return count

func tick_game(_delta:float) -> void:
	if phase in [WAIT,OVER]:
		return
	var duration:int={DEAL:3,TALK:60,VOTE:25,VERDICT:4}[phase]
	var left:=maxi(0,duration-floori((Time.get_ticks_msec()-clock)/1000.0))
	if phase in [DEAL,VOTE]:
		update_timer_tick(left,3)
	clock_label.text = str(left) if phase==DEAL else ("%d. gün · %d sn" % [night,left])
	if me()!=0:
		return
	if phase==VOTE and (left==0 or votes.size()==_remaining_count()-int(bool(alive&16))):
		_resolve()
	elif left==0:
		match phase:
			DEAL: _change(TALK)
			TALK:
				votes.clear()
				_change(VOTE)
			VERDICT:
				night=mini(night+1,255)
				_change(TALK)
