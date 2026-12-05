class_name PartySeries
extends RefCounted

enum Phase { IDLE, GAME, BOARD, COMPLETE }

const GAME_NAMES: Array[String] = ["Dinamit", "Denge", "Çevir", "Kim Bilir?", "Yay Meydanı", "İçinden Say", "Vampir Köylü", "Renk Masası", "Köstebek"]
const CATEGORY_NAMES: Array[String] = ["Kültür", "Sinema", "Bilim", "Spor", "Tarih"]
const NO_WINNER: int = 15

var playlist: Array[int] = []
var order: Array[int] = []
var two_vampires:=false
var short_hand:=false
var team_archery := false
var round_setting: int = 3
var plan_revision: int = 1
var categories: int = 31
var difficulty: int = 0
var scores: Array[int] = [0, 0, 0, 0]
var epoch: int
var round_index: int
var phase: Phase = Phase.IDLE
var winner: int = NO_WINNER
var village_winners := 0
var quiz_decks: Dictionary[String, Array] = {}

func total_rounds() -> int:
	return maxi(round_setting, playlist.size())

func game_for_round(number: int) -> int:
	var games := order if phase != Phase.IDLE and not order.is_empty() else playlist
	return games[posmod(number-1,games.size())] if not games.is_empty() else 1

func current_game() -> int:
	return game_for_round(round_index)

func is_multi_round() -> bool:
	return total_rounds() > 1

func begin(next_epoch: int, room_seed: int = 0) -> void:
	epoch = next_epoch
	order.assign(playlist)
	order.sort()
	var random := RandomNumberGenerator.new()
	random.seed = hash(Vector2i(room_seed,next_epoch))
	for i in range(order.size()-1,0,-1):
		var j := random.randi_range(0,i)
		var swap := order[i]
		order[i] = order[j]
		order[j] = swap
	round_index = 1
	phase = Phase.GAME
	winner = NO_WINNER
	scores = [0, 0, 0, 0]

func complete_round(player: int, roster_mask: int) -> bool:
	if phase != Phase.GAME:
		return false
	winner = player if player in range(4) and (roster_mask & (1 << player)) != 0 else NO_WINNER
	village_winners = (player & roster_mask & 15) if current_game() in [7,9] and player>=16 else 0
	if current_game() in [7,9]:
		for id in range(4):
			if village_winners & (1<<id):
				scores[id]+=1
	elif winner != NO_WINNER:
		scores[winner] += 1
		if team_archery and current_game() == 5 and roster_mask == 15:
			scores[(winner+2)%4] += 1
	phase = Phase.COMPLETE if round_index >= total_rounds() else Phase.BOARD
	return true

func advance() -> bool:
	if phase != Phase.BOARD:
		return false
	round_index += 1
	phase = Phase.GAME
	winner = NO_WINNER
	return true

func encode_plan() -> int:
	var wire: int = (round_setting << 12) | (categories << 15) | (difficulty << 20) | (plan_revision << 24)
	wire |= (6 if 9 in playlist else 7) << 9
	wire |= int(two_vampires)<<8
	wire |= int(short_hand)<<23
	for id in playlist:
		if id<=8:
			wire |= 1 << (id-1)
	if team_archery:
		wire |= 1 << 22
	return wire

func set_plan(wire: int) -> bool:
	var selection: Array[int] = []
	if ((wire>>9)&7) in [6,7]:
		for id in range(1,9):
			if wire & (1<<(id-1)):
				selection.append(id)
	else:
		for idx in range(4):
			var id := (wire>>(idx*3))&7
			if id==0:
				break
			if id>4 or id in selection:
				return false
			selection.append(id)
	if ((wire>>9)&7)==6:
		selection.append(9)
	var rounds: int = (wire >> 12) & 7
	var topics: int = (wire >> 15) & 31
	var level: int = (wire >> 20) & 3
	if rounds not in [1, 3, 5] or topics == 0:
		return false
	two_vampires=((wire>>9)&7) in [6,7] and bool(wire & (1<<8))
	short_hand=((wire>>9)&7) in [6,7] and bool(wire & (1<<23))
	if ((wire>>9)&7) not in [6,7] and wire & (1 << 23):
		selection.append(5)
	team_archery = (wire & (1 << 22)) != 0
	playlist = selection
	round_setting = rounds
	categories = topics
	difficulty = level
	plan_revision = (wire >> 24) & 255
	return true

func round_ticket() -> int:
	return (epoch<<3) | (round_index&7)

func phase_ticket()->int:
	return phase | (8 if round_index==9 else 0)

func encode_snapshot() -> PackedByteArray:
	var packed_scores: int = 0
	for id: int in range(4):
		packed_scores |= scores[id] << (4 * id)
	return PackedByteArray([round_ticket(), (phase_ticket() << 4) | (village_winners if current_game() in [7,9] else winner), packed_scores & 255, packed_scores >> 8])

func apply_snapshot(data: PackedByteArray) -> bool:
	var incoming_round: int = data[1] & 7
	if data[2]&128:
		incoming_round=9
	elif incoming_round==0:
		incoming_round=8
	var incoming_phase: int = (data[2] >> 4)&7
	var incoming_winner: int = data[2] & 15
	if (data[1] >> 3) != epoch or incoming_round < round_index or incoming_round > total_rounds():
		return false
	if incoming_phase < Phase.GAME or incoming_phase > Phase.COMPLETE or (incoming_round == round_index and incoming_phase <= phase):
		return false
	if game_for_round(incoming_round) not in [7,9] and incoming_winner not in [0, 1, 2, 3, NO_WINNER]:
		return false
	round_index = incoming_round
	phase = incoming_phase as Phase
	village_winners=incoming_winner if current_game() in [7,9] else 0
	winner = NO_WINNER if current_game() in [7,9] else incoming_winner
	var packed_scores: int = data.decode_u16(3)
	for id: int in range(4):
		scores[id] = (packed_scores >> (4 * id)) & 15
	return true

