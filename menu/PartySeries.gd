class_name PartySeries
extends RefCounted

enum Phase { IDLE, GAME, BOARD, COMPLETE }

const GAME_NAMES: Array[String] = ["Dinamit", "Denge", "Çevir", "Kim Bilir?"]
const CATEGORY_NAMES: Array[String] = ["Kültür", "Sinema", "Bilim", "Spor", "Tarih"]
const NO_WINNER: int = 15

var playlist: Array[int] = [1, 4, 2]
var round_setting: int = 3
var plan_revision: int = 1
var categories: int = 31
var difficulty: int = 0
var scores: Array[int] = [0, 0, 0, 0]
var epoch: int
var round_index: int
var phase: Phase = Phase.IDLE
var winner: int = NO_WINNER
var quiz_decks: Dictionary[String, Array] = {}

func total_rounds() -> int:
	return maxi(round_setting, playlist.size())

func game_for_round(number: int) -> int:
	return playlist[posmod(number - 1, playlist.size())] if not playlist.is_empty() else 1

func current_game() -> int:
	return game_for_round(round_index)

func is_multi_round() -> bool:
	return total_rounds() > 1

func begin(next_epoch: int) -> void:
	epoch = next_epoch
	round_index = 1
	phase = Phase.GAME
	winner = NO_WINNER
	scores = [0, 0, 0, 0]

func complete_round(player: int, roster_mask: int) -> bool:
	if phase != Phase.GAME:
		return false
	winner = player if player in range(4) and (roster_mask & (1 << player)) != 0 else NO_WINNER
	if winner != NO_WINNER:
		scores[winner] += 1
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
	for idx: int in range(playlist.size()):
		wire |= playlist[idx] << (idx * 3)
	return wire

func set_plan(wire: int) -> bool:
	var selection: Array[int] = []
	for idx: int in range(4):
		var id: int = (wire >> (idx * 3)) & 7
		if id == 0:
			break
		if id not in [1, 2, 3, 4] or id in selection:
			return false
		selection.append(id)
	var rounds: int = (wire >> 12) & 7
	var topics: int = (wire >> 15) & 31
	var level: int = (wire >> 20) & 3
	if rounds not in [1, 3, 5] or topics == 0:
		return false
	playlist = selection
	round_setting = rounds
	categories = topics
	difficulty = level
	plan_revision = (wire >> 24) & 255
	return true

func encode_snapshot() -> PackedByteArray:
	var packed_scores: int = 0
	for id: int in range(4):
		packed_scores |= scores[id] << (4 * id)
	return PackedByteArray([(epoch << 3) | round_index, (phase << 4) | winner, packed_scores & 255, packed_scores >> 8])

func apply_snapshot(data: PackedByteArray) -> bool:
	var incoming_round: int = data[1] & 7
	var incoming_phase: int = data[2] >> 4
	var incoming_winner: int = data[2] & 15
	if (data[1] >> 3) != epoch or incoming_round < round_index or incoming_round > total_rounds():
		return false
	if incoming_phase < Phase.GAME or incoming_phase > Phase.COMPLETE or (incoming_round == round_index and incoming_phase <= phase):
		return false
	if incoming_winner not in [0, 1, 2, 3, NO_WINNER]:
		return false
	round_index = incoming_round
	phase = incoming_phase as Phase
	winner = incoming_winner
	var packed_scores: int = data.decode_u16(3)
	for id: int in range(4):
		scores[id] = (packed_scores >> (4 * id)) & 15
	return true

