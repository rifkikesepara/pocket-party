class_name PartyLobby
extends Node

signal changed
signal game_requested
signal lobby_ended(message: String)
signal series_changed
signal room_returned
signal connection_hint(message: String)

enum State { IDLE, SEARCHING, JOINING, HOST, GUEST, PLAYING }
enum Message { BEACON = 128, JOIN, ACCEPT, PRESENT, LEAVE, START, READY, PHOTO_ACK, PLAN = 137, SERIES, SERIES_ACK, ROSTER = 143, PROFILE = 144 }

const BROADCAST: int = 255
const HOST_ID: int = 0
const UNASSIGNED_ID: int = 7
const TIMEOUT_MS: int = 7000
const TICK_SEC: float = 0.64
const FRAGMENT_INTERVAL: float = 0.014
const MATCH_TIMEOUT_MS: int = 18000
const CONNECTION_WARNING_MS: int = 3200
const BOARD_VISIBLE_MS: int = 700

class Member:
	var token: int
	var seen_at: int
	var profile: PartyProfile
	var chunks: PackedByteArray
	var received: int
	var ready: bool

class NearbyRoom:
	var last_seen: int
	var profile: PartyProfile
	var chunks: PackedByteArray
	var received: int
	var game_id: int = 1
	var count: int = 1
	var capacity: int = 2

var state: State = State.IDLE
var local_profile: PartyProfile
var peer_profile: PartyProfile
var members: Dictionary[int, Member] = {}
var rooms: Dictionary[int, NearbyRoom] = {}
var room_id: int
var starting: bool
var selected_game_id: int = 1
var roster_mask: int = 1
var series: PartySeries = PartySeries.new()
var _plan_seen: bool
var _connection_interrupted: bool
var _resume_epoch: int = 0
var _board_seen: int = 1
var _board_since: int

var _host: bool
var _previous_player_id: int
var _member_token: int
var _host_seen: int
var _until_tick: float
var _until_fragment: float
var _profile_slot: int = 0
var _pending: Array[PackedByteArray] = []
var _photos: PartyAvatarTransfer = PartyAvatarTransfer.new()

func _ready() -> void:
	PartyNetworkBridge.lobby_packet_received.connect(_on_packet)
	_photos.lobby = self
	add_child(_photos)

func open(profile: PartyProfile) -> bool:
	if not _prepare(profile, HOST_ID):
		return false
	_host = true
	room_id = _new_token()
	state = State.HOST
	_publish()
	return true

func scan(profile: PartyProfile) -> bool:
	if not _prepare(profile, UNASSIGNED_ID):
		return false
	state = State.SEARCHING
	changed.emit()
	return true

func join(id: int) -> void:
	if state != State.SEARCHING or not rooms.has(id):
		return
	var candidate: NearbyRoom = rooms[id]
	if candidate.profile == null or candidate.count >= candidate.capacity:
		return
	room_id = id
	selected_game_id = candidate.game_id
	peer_profile = candidate.profile
	_member_token = _new_token()
	_host_seen = Time.get_ticks_msec()
	state = State.JOINING
	_publish()

var editing_local_plan:=false

func set_selection(id: int) -> void:
	if (state != State.HOST and not editing_local_plan) or starting or id not in range(1,10):
		return
	if id in series.playlist:
		series.playlist.erase(id)
	else:
		series.playlist.append(id)
	_update_plan()

func set_round_setting(rounds: int) -> void:
	if (state == State.HOST or editing_local_plan) and not starting and rounds in [1, 3, 5]:
		series.round_setting = rounds
		_update_plan()

func toggle_game_option(id:int) -> void:
	if (state!=State.HOST and not editing_local_plan) or starting:
		return
	match id:
		7: series.two_vampires=not series.two_vampires
		8: series.short_hand=not series.short_hand
		_: return
	_update_plan()

func toggle_archery_teams() -> void:
	if (state == State.HOST or editing_local_plan) and not starting:
		series.team_archery = not series.team_archery
		_update_plan()

func toggle_category(index: int) -> void:
	if (state == State.HOST or editing_local_plan) and not starting and index in range(5):
		var topics: int = series.categories ^ (1 << index)
		if topics != 0:
			series.categories = topics
		_update_plan()

func set_difficulty(level: int) -> void:
	if (state == State.HOST or editing_local_plan) and not starting and level in [0, 1, 2, 3]:
		series.difficulty = level
		_update_plan()

func _update_plan() -> void:
	series.plan_revision = (series.plan_revision + 1) & 255
	selected_game_id = series.game_for_round(1)
	if editing_local_plan: changed.emit()
	else: _publish()

func round_finished(player: int) -> void:
	if _host and state == State.PLAYING and series.complete_round(player, roster_mask):
		_board_seen = 1
		_board_since = Time.get_ticks_msec()
		_send_series()
		series_changed.emit()

func advance_round() -> void:
	if _host and state == State.PLAYING and board_can_advance() and series.advance():
		_send_series()
		series_changed.emit()

func board_can_advance() -> bool:
	return not _connection_interrupted and (_board_seen & roster_mask) == roster_mask and Time.get_ticks_msec() - _board_since >= BOARD_VISIBLE_MS

func reopen() -> void:
	if not _host or state != State.PLAYING or series.phase != PartySeries.Phase.COMPLETE or not board_can_advance():
		return
	_resume_room()

func _resume_room() -> void:
	series.phase = PartySeries.Phase.IDLE
	state = State.HOST
	starting = false
	for member: Member in members.values():
		member.ready = false
	_photos.roster_changed()
	_publish()
	room_returned.emit()

func active_round_tag() -> int:
	return 1 + posmod(game_tag() + series.epoch * 19 + series.round_index, 65535)

func participant_names() -> Dictionary[int, String]:
	var names: Dictionary[int, String] = {PartyNetworkBridge.local_player_id: local_profile.nickname}
	for id: int in members:
		if members[id].profile != null:
			names[id] = members[id].profile.nickname
	for id: int in range(4):
		if (roster_mask & (1 << id)) != 0 and not names.has(id):
			names[id] = "Oyuncu %d" % (id + 1)
	return names

func capacity() -> int:
	return 4

func player_count() -> int:
	return _count_bits(roster_mask)

func can_start() -> bool:
	if state != State.HOST or starting or members.is_empty() or series.playlist.is_empty():
		return false
	for member: Member in members.values():
		if member.profile == null:
			return false
	return true

func start_game() -> void:
	if not can_start():
		return
	starting = true
	_resume_epoch = (_resume_epoch % 31) + 1
	for member: Member in members.values():
		member.ready = false
	_publish()

func leave() -> void:
	if state in [State.HOST, State.GUEST, State.PLAYING]:
		var target: int = BROADCAST if _host else HOST_ID
		var content: PackedByteArray = _token_bytes(_member_token) if not _host else PackedByteArray()
		for attempt: int in range(2):
			_send(target, room_id, Message.LEAVE, content)
	_reset()

func game_tag() -> int:
	return 1 + room_id % 65535

func photos_syncing() -> bool:
	return _photos.is_receiving()

func update_local_profile(profile: PartyProfile) -> void:
	local_profile = profile
	if state in [State.HOST, State.GUEST] and not starting:
		_photos.set_local_photo(profile, true)
		_profile_slot = PartyNetworkBridge.local_player_id
		_pending.clear()
		_publish()

func _prepare(profile: PartyProfile, role: int) -> bool:
	if state != State.IDLE:
		return false
	if not PartyNetworkBridge.is_mock_mode and not PartyNetworkBridge.is_pc_ble_bridge_mode and not PartyNetworkBridge.is_lan_mode and not PartyNetworkBridge.is_ble_mode:
		return false
	_previous_player_id = PartyNetworkBridge.local_player_id
	PartyNetworkBridge.set_local_player_id(role)
	local_profile = profile
	_photos.set_local_photo(profile)
	return true

func _reset() -> void:
	if state != State.IDLE:
		PartyNetworkBridge.set_local_player_id(_previous_player_id)
	state = State.IDLE
	series = PartySeries.new()
	_resume_epoch = 0
	_plan_seen = false
	_set_interrupted(false)
	_host = false
	starting = false
	room_id = 0
	_member_token = 0
	_profile_slot = 0
	roster_mask = 1
	peer_profile = null
	rooms.clear()
	members.clear()
	_pending.clear()
	_photos.clear()
	changed.emit()

func _publish() -> void:
	_tick()
	changed.emit()

func _process(delta: float) -> void:
	if state == State.IDLE:
		return
	var now: int = Time.get_ticks_msec()
	var timeout: int = MATCH_TIMEOUT_MS if state == State.PLAYING or starting else TIMEOUT_MS
	if state == State.SEARCHING:
		for id: int in rooms.keys():
			if now - rooms[id].last_seen > TIMEOUT_MS:
				rooms.erase(id)
				_photos.forget_room(id)
				changed.emit()
	elif _host:
		for id: int in members.keys():
			if now - members[id].seen_at > timeout:
				_remove_member(id, "Bir oyuncunun bağlantısı kesildi.")
				if state == State.IDLE:
					return
	elif now - _host_seen > timeout:
		_end("Ev sahibinin bağlantısı kesildi." if state != State.JOINING else "Bu lobiye bağlanılamadı.")
		return

	var lost_contact: bool = false
	if state == State.PLAYING:
		if _host:
			for member: Member in members.values():
				lost_contact = lost_contact or now - member.seen_at > CONNECTION_WARNING_MS
		else:
			lost_contact = now - _host_seen > CONNECTION_WARNING_MS
	_set_interrupted(lost_contact)

	_until_tick -= delta
	_until_fragment -= delta
	if _until_tick <= 0.0:
		_tick()
	if _until_fragment <= 0.0:
		if not _pending.is_empty():
			_until_fragment = FRAGMENT_INTERVAL
			PartyNetworkBridge.send_lobby_packet(BROADCAST, room_id, _pending.pop_front())
	if state in [State.HOST, State.GUEST] and not starting:
		_photos.pump(delta)

func _tick() -> void:
	_until_tick = TICK_SEC
	if _host:
		if state == State.HOST and not starting:
			_send(BROADCAST, room_id, Message.BEACON, PackedByteArray([selected_game_id, player_count(), capacity()]))
		var status: int = 2 if state == State.PLAYING else int(starting)
		_send(BROADCAST, room_id, Message.ROSTER, PackedByteArray([roster_mask, selected_game_id, status, _resume_epoch]))
		if state == State.HOST:
			var plan: PackedByteArray = PackedByteArray([0, 0, 0, 0])
			plan.encode_u32(0, series.encode_plan())
			_send(BROADCAST, room_id, Message.PLAN, plan)
		else:
			_send_series()
		if starting:
			_send(BROADCAST, room_id, Message.START, PackedByteArray([selected_game_id, roster_mask, _resume_epoch, series.plan_revision]))
		if state == State.HOST and _pending.is_empty():
			for attempt: int in range(4):
				var slot: int = _profile_slot
				_profile_slot = (_profile_slot + 1) % 4
				if slot == HOST_ID:
					_queue_profile(slot, local_profile)
					break
				if members.has(slot) and members[slot].profile != null:
					_queue_profile(slot, members[slot].profile)
					break
	elif state == State.JOINING:
		_send(HOST_ID, room_id, Message.JOIN, _token_bytes(_member_token))
	elif state in [State.GUEST, State.PLAYING]:
		_send(HOST_ID, room_id, Message.READY if state == State.PLAYING else Message.PRESENT, _ready_ticket(_member_token, _resume_epoch) if state == State.PLAYING else _token_bytes(_member_token))
		if state == State.GUEST and _pending.is_empty():
			_queue_profile(PartyNetworkBridge.local_player_id, local_profile)
		elif state == State.PLAYING and series.phase in [PartySeries.Phase.BOARD, PartySeries.Phase.COMPLETE]:
			_send_board_ack()

func _on_packet(sender: int, target: int, id: int, data: PackedByteArray) -> void:
	var command: int = data[0]
	if state == State.IDLE:
		return
	if state == State.SEARCHING:
		if sender == HOST_ID and target == BROADCAST:
			_read_announcement(id, command, data)
		return
	if id != room_id:
		return
	if state == State.JOINING:
		if sender == HOST_ID and command == Message.ACCEPT and target in [1, 2, 3] and data.decode_u32(1) == _member_token:
			PartyNetworkBridge.set_local_player_id(target)
			_photos.roster_changed()
			roster_mask |= 1 << target
			var host: Member = Member.new()
			host.profile = peer_profile
			members[HOST_ID] = host
			_host_seen = Time.get_ticks_msec()
			state = State.GUEST
			_publish()
		return
	if target not in [PartyNetworkBridge.local_player_id, BROADCAST]:
		return

	if _host:
		_read_as_host(sender, command, data)
	else:
		_read_as_guest(sender, command, data)

func _read_as_host(sender: int, command: int, data: PackedByteArray) -> void:
	if command == Message.JOIN and sender == UNASSIGNED_ID and state == State.HOST and not starting:
		_accept(data.decode_u32(1))
		return
	if not members.has(sender):
		return
	var member: Member = members[sender]
	match command:
		Message.PRESENT, Message.READY, Message.LEAVE:
			var ticket: int = member.token ^ (_resume_epoch << 24) if command == Message.READY else member.token
			if data.decode_u32(1) != ticket:
				return
			member.seen_at = Time.get_ticks_msec()
			if command == Message.LEAVE:
				_remove_member(sender, "Bir oyuncu lobiden ayrıldı.")
			elif command == Message.READY and starting:
				member.ready = true
				if _all_ready():
					_enter_game()
		Message.SERIES_ACK:
			if state == State.PLAYING and series.phase in [PartySeries.Phase.BOARD, PartySeries.Phase.COMPLETE] and data[1] == series.round_ticket() and data[2] == series.phase_ticket() and data.decode_u16(3) == (member.token & 65535) and (_board_seen & (1 << sender)) == 0:
				_board_seen |= 1 << sender
				_board_since = Time.get_ticks_msec()
		Message.PHOTO_ACK:
			_photos.acknowledge(sender, data)
		_:
			if state == State.HOST and _read_member_fragment(sender, command, data):
				peer_profile = _first_peer()
				changed.emit()

func _read_as_guest(sender: int, command: int, data: PackedByteArray) -> void:
	if command == Message.PHOTO_ACK and (roster_mask & (1 << sender)) != 0:
		_photos.acknowledge(sender, data)
		return
	if sender != HOST_ID:
		return
	match command:
		Message.ROSTER:
			_host_seen = Time.get_ticks_msec()
			if state == State.GUEST:
				_set_roster(data[1] & 15, data[2])
			elif state == State.PLAYING and ((data[3] == 0 and data[4] == _resume_epoch) or (series.phase == PartySeries.Phase.COMPLETE and data[3] == 1 and data[4] != _resume_epoch)):
				state = State.GUEST
				series.phase = PartySeries.Phase.IDLE
				_set_roster(data[1] & 15, data[2])
				_publish()
				room_returned.emit()
		Message.PLAN:
			if state == State.GUEST:
				var previous: int = series.encode_plan()
				var wire: int = data.decode_u32(1)
				var distance: int = ((wire >> 24) - series.plan_revision) & 255
				if (not _plan_seen or distance < 128) and series.set_plan(wire):
					_plan_seen = true
					if series.encode_plan() != previous:
						changed.emit()
		Message.SERIES:
			if state == State.PLAYING and series.apply_snapshot(data):
				series_changed.emit()
				if series.phase in [PartySeries.Phase.BOARD, PartySeries.Phase.COMPLETE]:
					_send_board_ack()
		Message.LEAVE:
			_end("Lobi lideri ayrıldı.")
		Message.START:
			_host_seen = Time.get_ticks_msec()
			if state == State.GUEST and _plan_seen and not series.playlist.is_empty() and data[4] == series.plan_revision and data[3] != series.epoch and (data[2] & (1 << PartyNetworkBridge.local_player_id)) != 0:
				_set_roster(data[2] & 15, data[1])
				for member: Member in members.values():
					if member.profile == null:
						return
				_resume_epoch = data[3]
				_enter_game()
			elif state == State.PLAYING and data[3] == _resume_epoch:
				_send(HOST_ID, room_id, Message.READY, _ready_ticket(_member_token, _resume_epoch))
		_:
			var slot: int = (command - Message.PROFILE) >> 3
			if state == State.GUEST and slot in [0, 1, 2, 3] and slot != PartyNetworkBridge.local_player_id and members.has(slot):
				if _read_member_fragment(slot, command, data):
					peer_profile = _first_peer()
					changed.emit()

func _set_roster(mask: int, id: int) -> void:
	var local_bit: int = 1 << PartyNetworkBridge.local_player_id
	if (mask & local_bit) == 0 or id not in range(1,10):
		return
	var was_changed: bool = roster_mask != mask or selected_game_id != id
	if roster_mask != mask:
		_photos.roster_changed()
	roster_mask = mask
	selected_game_id = id
	for slot: int in range(4):
		if slot == PartyNetworkBridge.local_player_id:
			continue
		if (mask & (1 << slot)) != 0 and not members.has(slot):
			members[slot] = Member.new()
		elif (mask & (1 << slot)) == 0 and members.has(slot):
			members.erase(slot)
			_photos.forget_member(room_id, slot)
	peer_profile = _first_peer()
	if was_changed:
		changed.emit()

func _accept(token: int) -> void:
	if token == 0:
		return
	for id: int in members:
		if members[id].token == token:
			_send(id, room_id, Message.ACCEPT, _token_bytes(token))
			return
	for id: int in range(1, capacity()):
		if not members.has(id):
			var member: Member = Member.new()
			member.token = token
			member.seen_at = Time.get_ticks_msec()
			members[id] = member
			roster_mask |= 1 << id
			_send(id, room_id, Message.ACCEPT, _token_bytes(token))
			_pending.clear()
			_photos.roster_changed()
			_publish()
			return

func _remove_member(id: int, message: String) -> void:
	var during_match: bool = state == State.PLAYING and series.phase != PartySeries.Phase.COMPLETE or starting
	members.erase(id)
	roster_mask &= ~(1 << id)
	peer_profile = _first_peer()
	_photos.forget_member(room_id, id)
	_pending.clear()
	if during_match:
		_resume_room()
	elif state == State.PLAYING:
		return
	else:
		_publish()
	lobby_ended.emit(message)

func _all_ready() -> bool:
	for member: Member in members.values():
		if not member.ready:
			return false
	return not members.is_empty()

func _enter_game() -> void:
	state = State.PLAYING
	series.begin(_resume_epoch,room_id)
	starting = false
	_pending.clear()
	game_requested.emit()
	_tick()

func _end(message: String) -> void:
	_reset()
	lobby_ended.emit(message)

func _first_peer() -> PartyProfile:
	for id: int in members:
		if members[id].profile != null:
			return members[id].profile
	return null

func _read_announcement(id: int, command: int, data: PackedByteArray) -> void:
	if command == Message.BEACON and id != 0:
		if data[1] not in range(1,10) or data[3] not in [2, 4] or data[2] < 1 or data[2] > data[3]:
			return
		if not rooms.has(id):
			if rooms.size() >= 12:
				return
			rooms[id] = NearbyRoom.new()
		var item: NearbyRoom = rooms[id]
		var was_changed: bool = item.game_id != data[1] or item.count != data[2] or item.capacity != data[3]
		item.last_seen = Time.get_ticks_msec()
		item.game_id = data[1]
		item.count = data[2]
		item.capacity = data[3]
		if was_changed and item.profile != null:
			changed.emit()
	elif rooms.has(id) and command >= Message.PROFILE and command < Message.PROFILE + PartyProfile.CHUNK_COUNT:
		var item: NearbyRoom = rooms[id]
		var index: int = command - Message.PROFILE
		if item.chunks.is_empty():
			item.chunks.resize(PartyProfile.WIRE_SIZE)
		item.received = _read_fragment(item.chunks, item.received, index, data)
		if item.received == (1 << PartyProfile.CHUNK_COUNT) - 1:
			item.received = 0
			var decoded: PartyProfile = _decode_profile(item.profile, item.chunks)
			if decoded != null:
				item.profile = decoded
				changed.emit()

func _read_member_fragment(id: int, command: int, data: PackedByteArray) -> bool:
	var index: int = command - Message.PROFILE - id * 8
	if index < 0 or index >= PartyProfile.CHUNK_COUNT:
		return false
	var member: Member = members[id]
	if member.chunks.is_empty():
		member.chunks.resize(PartyProfile.WIRE_SIZE)
	member.received = _read_fragment(member.chunks, member.received, index, data)
	if member.received != (1 << PartyProfile.CHUNK_COUNT) - 1:
		return false
	member.received = 0
	var decoded: PartyProfile = _decode_profile(member.profile, member.chunks)
	if decoded == null:
		return false
	member.profile = decoded
	return true

func _decode_profile(previous: PartyProfile, wire: PackedByteArray) -> PartyProfile:
	var decoded: PartyProfile = PartyProfile.decode(wire)
	if decoded == null:
		return null
	if previous != null:
		if decoded.photo_revision == previous.photo_revision and decoded.shares_lobby_photo == previous.shares_lobby_photo:
			decoded.photo = previous.photo
		if decoded.nickname == previous.nickname and decoded.avatar == previous.avatar and decoded.photo_revision == previous.photo_revision and decoded.shares_lobby_photo == previous.shares_lobby_photo:
			return null
	return decoded

func _read_fragment(wire: PackedByteArray, mask: int, index: int, data: PackedByteArray) -> int:
	for byte: int in range(4):
		wire[index * 4 + byte] = data[1 + byte]
	return mask | (1 << index)

func _queue_profile(slot: int, profile: PartyProfile) -> void:
	var wire: PackedByteArray = profile.encode()
	for index: int in range(PartyProfile.CHUNK_COUNT):
		var payload: PackedByteArray = PackedByteArray([Message.PROFILE + slot * 8 + index])
		payload.append_array(wire.slice(4 * index, 4 * (index + 1)))
		_pending.append(payload)

func _send(target: int, id: int, command: int, content: PackedByteArray = PackedByteArray()) -> void:
	var payload: PackedByteArray = PackedByteArray([command])
	payload.append_array(content)
	PartyNetworkBridge.send_lobby_packet(target, id, payload)

func _token_bytes(token: int) -> PackedByteArray:
	var data: PackedByteArray = PackedByteArray([0, 0, 0, 0])
	data.encode_u32(0, token)
	return data

func _new_token() -> int:
	return maxi(1, randi())

func _count_bits(mask: int) -> int:
	var result: int = 0
	for id: int in range(4):
		result += int((mask & (1 << id)) != 0)
	return result



func _send_series() -> void:
	if series.phase != PartySeries.Phase.IDLE:
		_send(BROADCAST, room_id, Message.SERIES, series.encode_snapshot())

func _set_interrupted(interrupted: bool) -> void:
	if interrupted == _connection_interrupted:
		return
	_connection_interrupted = interrupted
	connection_hint.emit("Bluetooth bağlantısı bekleniyor…" if interrupted else "")

func _ready_ticket(token: int, epoch: int) -> PackedByteArray:
	return _token_bytes(token ^ (epoch << 24))

func _send_board_ack() -> void:
	var data: PackedByteArray = PackedByteArray([series.round_ticket(), series.phase_ticket(), 0, 0])
	data.encode_u16(2, _member_token & 65535)
	_send(HOST_ID, room_id, Message.SERIES_ACK, data)

