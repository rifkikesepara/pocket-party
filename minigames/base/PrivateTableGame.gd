class_name PrivateTableGame
extends PartyGameScreen

# Each state is addressed to one seat. Four bytes per fragment fit the existing BLE frame.
const RECEIVED := 127
var ids: Array[int] = []
var revision := 0
var _incoming := 0
var _pieces := {}
var _frames := {}
var _acknowledged := {}
var _cursor := {}
var _request := PackedByteArray()
var _send_in := 0.0

func _ready() -> void:
	super._ready()
	ids.assign(roster.keys())
	ids.sort()

func me() -> int:
	return PartyNetworkBridge.local_player_id

func publish() -> void:
	if me() != 0:
		return
	revision += 1
	current_seed = (revision << 16) | lobby_tag
	_acknowledged.clear()
	for id in ids:
		var bytes := state_for(id)
		if id == 0:
			present(bytes)
		else:
			var stream := PackedByteArray([bytes.size()])
			stream.append_array(bytes)
			stream.resize(ceili(stream.size()/4.0)*4)
			_frames[id] = stream
			_cursor[id] = 0
	_send_in = 0

func submit(cmd: int, a := 0, b := 0, c := 0, d := 0) -> void:
	var packet := PackedByteArray([cmd,a,b,c,d])
	if me() == 0:
		act(0,packet)
	else:
		_request = packet
		send_game_action(0,packet)

func _process(delta: float) -> void:
	tick_game(delta)
	_send_in -= delta
	if _send_in > 0 or revision == 0:
		return
	_send_in = 0.06
	if me() != 0:
		if not _request.is_empty():
			send_game_action(0,_request)
		return
	for id: int in _frames:
		if _acknowledged.has(id):
			continue
		var stream: PackedByteArray = _frames[id]
		var offset: int = _cursor[id]
		var packet := PackedByteArray([128+int(offset/4.0)])
		packet.append_array(stream.slice(offset,offset+4))
		send_game_action(id,packet)
		_cursor[id] = (offset+4)%stream.size()

func _on_network_packet(sender:int,target:int,game:int,_heading:int,seed_val:int,data:PackedByteArray) -> void:
	if game != game_id or (seed_val & 65535) != lobby_tag or target != me() or sender not in ids or data.size() < 5:
		return
	var seq := seed_val >> 16
	if me() == 0:
		if seq != revision:
			return
		if data[0] == RECEIVED:
			_acknowledged[sender] = true
		elif data[0] < RECEIVED:
			act(sender,data)
		return
	if sender != 0 or data[0] < 128 or seq < maxi(_incoming,revision):
		return
	if seq == revision:
		send_game_action(0,PackedByteArray([RECEIVED]))
		return
	if seq > _incoming:
		_incoming = seq
		_pieces.clear()
	_pieces[data[0]-128] = data.slice(1,5)
	if not _pieces.has(0):
		return
	var length: int = _pieces[0][0]
	var count := ceili((length+1)/4.0)
	if _pieces.size() < count:
		return
	var bytes := PackedByteArray()
	for i in range(count):
		if not _pieces.has(i):
			return
		bytes.append_array(_pieces[i])
	revision = seq
	current_seed = seed_val
	_request.clear()
	present(bytes.slice(1,1+length))
	send_game_action(0,PackedByteArray([RECEIVED]))

func state_for(_id:int) -> PackedByteArray:
	return PackedByteArray()

func present(_data:PackedByteArray) -> void:
	pass

func act(_sender:int,_data:PackedByteArray) -> void:
	pass

func tick_game(_delta:float) -> void:
	pass
