extends Node
## Room messages are split into 16-byte frames for the shared Android/iOS GATT service.
signal message(sender:int, payload:PackedByteArray)
signal found(host_id:int, title:String)
signal contact(sender:int)
signal transmit(frames:PackedByteArray)

const BEACON:=208
const HEADER:=209
const PART:=210
const ACK:=211
const PING:=212
const BYE:=213
const MAX_BYTES:=65535
var identity:=randi_range(2,2147483647)
var guests:Dictionary={}
var host_id:=0
var serving:=false
var title:=""
var queues:Dictionary={}
var incoming:Dictionary={}
var completed:Dictionary={}
var next_beacon:=0
var next_ping:=0
var next_send:=0

func _frame(kind:int)->PackedByteArray:
	var frame:=PackedByteArray()
	frame.resize(16)
	frame[0]=kind
	return frame

func _signal_frame(kind:int,target:int,token:=0)->void:
	var f:=_frame(kind)
	f.encode_u32(1,identity)
	f.encode_u32(5,target)
	f.encode_u32(9,token)
	transmit.emit(f)

func send(target:int,payload:PackedByteArray)->void:
	if payload.is_empty() or payload.size()>MAX_BYTES: return
	if not queues.has(target): queues[target]=[]
	var q:Array=queues[target]
	# The game engines periodically resend their current state. Control messages stay ordered.
	if payload[0]==1 and q.size()>6: return
	q.append({"token":randi_range(1,2147483647),"data":payload,"offset":-1,"retry":0})

func forget(id:int)->void:
	guests.erase(id)
	queues.erase(id)

func close_link()->void:
	if host_id>0: _signal_frame(BYE,host_id)
	for peer:int in guests: _signal_frame(BYE,peer)

func _process(_delta:float)->void:
	var now:=Time.get_ticks_msec()
	if serving and now>=next_beacon:
		next_beacon=now+1100
		var f:=_frame(BEACON)
		f.encode_u32(1,identity)
		var short_name:=title
		while short_name.to_utf8_buffer().size()>11: short_name=short_name.left(-1)
		var chars:=short_name.to_utf8_buffer()
		for i in range(chars.size()): f[5+i]=chars[i]
		transmit.emit(f)
	if now>=next_ping:
		next_ping=now+1700
		if host_id>0: _signal_frame(PING,host_id)
		for peer:int in guests: _signal_frame(PING,peer)
		for token in completed.keys():
			if now-completed[token].at>30000: completed.erase(token)
		for token in incoming.keys():
			if now-incoming[token].at>10000: incoming.erase(token)
	if now<next_send: return
	next_send=now+24
	for target:int in queues.keys():
		var q:Array=queues[target]
		if q.is_empty(): continue
		var item:Dictionary=q[0]
		if now<item.retry: continue
		var batch:=PackedByteArray()
		var bytes:PackedByteArray=item.data
		if item.offset<0:
			var h:=_frame(HEADER)
			h.encode_u32(1,identity)
			h.encode_u32(5,target)
			h.encode_u32(9,item.token)
			h.encode_u16(13,bytes.size())
			batch.append_array(h)
			item.offset=0
		for i in range(6):
			if item.offset>=bytes.size(): break
			var p:=_frame(PART)
			p.encode_u32(1,item.token)
			p.encode_u16(5,item.offset)
			for j in range(mini(9,bytes.size()-item.offset)): p[7+j]=bytes[item.offset+j]
			item.offset+=9
			batch.append_array(p)
		if item.offset>=bytes.size():
			item.offset=-1
			item.retry=now+350
		transmit.emit(batch)

func ingest(frame:PackedByteArray)->void:
	if frame.size()!=16: return
	var now:=Time.get_ticks_msec()
	var sender:=frame.decode_u32(1)
	if frame[0]==PART:
		var token:=sender
		if not incoming.has(token): return
		var entry:Dictionary=incoming[token]
		var offset:=frame.decode_u16(5)
		if offset%9!=0 or offset>=entry.length or entry.parts.has(offset): return
		entry.parts[offset]=true
		for j in range(mini(9,entry.length-offset)): entry.data[offset+j]=frame[7+j]
		if entry.parts.size()*9>=entry.length:
			incoming.erase(token)
			completed[token]={"at":now,"sender":entry.sender}
			_signal_frame(ACK,entry.sender,token)
			contact.emit(entry.sender)
			message.emit(entry.sender,entry.data)
		return
	if sender==identity or sender<2: return
	if frame[0]==BEACON:
		found.emit(sender,frame.slice(5).get_string_from_utf8())
		return
	if frame.decode_u32(5)!=identity: return
	var key:=frame.decode_u32(9)
	if frame[0]==HEADER:
		if not serving and sender!=host_id: return
		if completed.has(key) and completed[key].sender==sender:
			_signal_frame(ACK,sender,key)
			return
		if not incoming.has(key):
			var length:=frame.decode_u16(13)
			if length==0 or incoming.size()>256: return
			var bytes:=PackedByteArray()
			bytes.resize(length)
			incoming[key]={"at":now,"sender":sender,"length":length,"data":bytes,"parts":{}}
	elif frame[0]==ACK and queues.has(sender):
		var q:Array=queues[sender]
		if not q.is_empty() and q[0].token==key:
			q.pop_front()
			contact.emit(sender)
	elif frame[0]==PING: contact.emit(sender)
	elif frame[0]==BYE: contact.emit(-sender)
