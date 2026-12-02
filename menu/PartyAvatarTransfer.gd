class_name PartyAvatarTransfer
extends Node

const PREVIEW: int = 0
const DETAIL: int = 1
const FRAGMENT_BYTES: int = 5
const SEND_INTERVAL: float = 0.038
const MAX_BYTES: int = 4800
const SEND_BURST: int = 10
const ANNOUNCEMENT_REVISION_MASK: int = 31

class Transfer:
	var fragments: Dictionary[int, PackedByteArray] = {}
	var length: int
	var image: Image

	func receive(index: int, fragment: PackedByteArray) -> void:
		if image != null or index >= ceili(float(MAX_BYTES + 2) / FRAGMENT_BYTES):
			return
		if index == 0:
			length = fragment.decode_u16(0)
			if length < 1 or length > MAX_BYTES:
				length = 0
				return
		fragments[index] = fragment
		if length == 0 or fragments.size() < ceili(float(length + 2) / FRAGMENT_BYTES):
			return
		var wire: PackedByteArray = PackedByteArray()
		for part: int in range(ceili(float(length + 2) / FRAGMENT_BYTES)):
			if not fragments.has(part):
				return
			wire.append_array(fragments[part])
		var candidate: Image = Image.new()
		if candidate.load_webp_from_buffer(wire.slice(2, length + 2)) == OK and candidate.get_width() == candidate.get_height() and candidate.get_width() <= PartyProfile.PHOTO_SIZE:
			image = candidate
			fragments.clear()

var lobby: PartyLobby
var _incoming: Dictionary[String, Transfer] = {}
var _pending_acks: Dictionary[String, int] = {}
var _wire: Array[PackedByteArray] = []
var _acked: Array[int] = [0, 0]
var _cursor: Array[int] = [0, 0]
var _cycle_offset: Array[int] = [0, 0]
var _revision: int
var _last_photo: Image
var _remaining: float

func _ready() -> void:
	PartyNetworkBridge.avatar_fragment_received.connect(_on_fragment)

func clear() -> void:
	_incoming.clear()
	_pending_acks.clear()
	_wire.clear()
	_last_photo = null
	_revision = 0
	roster_changed()

func set_local_photo(profile: PartyProfile, update: bool = false) -> void:
	if update and profile.photo == _last_photo:
		profile.photo_revision = _revision
		return
	_revision = (_revision % ANNOUNCEMENT_REVISION_MASK) + 1
	profile.photo_revision = _revision
	_last_photo = profile.photo
	_wire = [_encode(profile.photo, [88, 72, 64, 48, 36], 1400), _encode(profile.photo, [192, 168, 144, 128, 112], MAX_BYTES)]
	roster_changed()

func roster_changed() -> void:
	_cursor = [0, 0]
	_cycle_offset = [0, 0]
	_acked = [0, 0]
	_remaining = 0.0

func forget_member(room_id: int, sender: int) -> void:
	_forget_prefix("%d:%d:" % [room_id, sender])

func forget_room(room_id: int) -> void:
	_forget_prefix("%d:" % room_id)

func _forget_prefix(prefix: String) -> void:
	for key: String in _incoming.keys():
		if key.begins_with(prefix):
			_incoming.erase(key)
			_pending_acks.erase(key)

func is_receiving() -> bool:
	for member: PartyLobby.Member in lobby.members.values():
		if member.profile != null and member.profile.shares_lobby_photo and member.profile.photo == null:
			return true
	return false

func acknowledge(sender: int, data: PackedByteArray) -> void:
	if data[1] == PartyNetworkBridge.local_player_id and data[2] == _revision and data[3] in [PREVIEW, DETAIL]:
		_acked[data[3]] |= 1 << sender

func pump(delta: float) -> void:
	_remaining -= delta
	if _remaining > 0.0 or _wire.is_empty() or _last_photo == null:
		return
	var recipients: int = lobby.roster_mask & ~(1 << PartyNetworkBridge.local_player_id)
	var stage: int = DETAIL if _wire[PREVIEW].is_empty() else PREVIEW
	if recipients != 0 and (_acked[PREVIEW] & recipients) == recipients:
		stage = DETAIL
	if _wire[stage].is_empty() or (recipients != 0 and (_acked[stage] & recipients) == recipients):
		return
	if recipients == 0 and lobby.state != PartyLobby.State.HOST:
		return
	_remaining = 0.11 if recipients == 0 else SEND_INTERVAL
	var packets: PackedByteArray = PackedByteArray()
	var total: int = _wire[stage].size() / FRAGMENT_BYTES
	for part: int in range(mini(SEND_BURST, total)):
		var index: int = (_cycle_offset[stage] + _cursor[stage]) % total
		var pos: int = index * FRAGMENT_BYTES
		packets.append_array(PartyNetworkBridge.make_avatar_fragment(lobby.room_id, _revision, stage, index, _wire[stage].slice(pos, pos + FRAGMENT_BYTES)))
		_cursor[stage] = (_cursor[stage] + 1) % total
		if _cursor[stage] == 0:
			# Move each pass by one frame so receivers with a small MTU can recover skipped frames.
			_cycle_offset[stage] = (_cycle_offset[stage] + 1) % total
	PartyNetworkBridge.dispatch_avatar_fragments(packets)

func _on_fragment(sender: int, room: int, revision: int, stage: int, index: int, bytes: PackedByteArray) -> void:
	var profile: PartyProfile
	var is_member: bool = lobby.state in [PartyLobby.State.HOST, PartyLobby.State.GUEST, PartyLobby.State.PLAYING] and room == lobby.room_id and lobby.members.has(sender)
	if is_member:
		profile = lobby.members[sender].profile
	elif lobby.state == PartyLobby.State.SEARCHING and sender == PartyLobby.HOST_ID and lobby.rooms.has(room):
		profile = lobby.rooms[room].profile
	else:
		return
	if profile == null or not profile.shares_lobby_photo or profile.photo_revision != revision:
		return
	var prefix: String = "%d:%d:" % [room, sender]
	var revision_prefix: String = prefix + "%d:" % revision
	var key: String = revision_prefix + str(stage)
	if not _incoming.has(key):
		for previous: String in _incoming.keys():
			if previous.begins_with(prefix) and not previous.begins_with(revision_prefix):
				_incoming.erase(previous)
				_pending_acks.erase(previous)
		_incoming[key] = Transfer.new()
	var part: Transfer = _incoming[key]
	part.receive(index, bytes)
	if part.image == null:
		return
	if profile.photo == null or part.image.get_width() > profile.photo.get_width():
		profile.photo = part.image
		lobby.changed.emit()
	if is_member and Time.get_ticks_msec() >= _pending_acks.get(key, 0):
		_pending_acks[key] = Time.get_ticks_msec() + 300
		var ack: PackedByteArray = PackedByteArray([PartyLobby.Message.PHOTO_ACK, sender, revision, stage])
		PartyNetworkBridge.send_lobby_packet(sender, room, ack)

func _encode(photo: Image, resolutions: Array[int], limit: int) -> PackedByteArray:
	if photo == null:
		return PackedByteArray()
	for side: int in resolutions:
		var image: Image = photo.duplicate() as Image
		image.resize(side, side, Image.INTERPOLATE_LANCZOS)
		image.convert(Image.FORMAT_RGB8)
		var quality: float = 0.76
		if side <= 128:
			quality = 0.64
		var data: PackedByteArray = image.save_webp_to_buffer(true, quality)
		if not data.is_empty() and data.size() <= limit:
			var wire: PackedByteArray = PackedByteArray([0, 0])
			wire.encode_u16(0, data.size())
			wire.append_array(data)
			wire.resize(ceili(float(wire.size()) / FRAGMENT_BYTES) * FRAGMENT_BYTES)
			return wire
	return PackedByteArray()


