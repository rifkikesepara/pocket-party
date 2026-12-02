extends Control

const DINAMIT_SCENE: PackedScene = preload("res://minigames/dinamit/Dinamit.tscn")
const GROUP_DINAMIT_SCENE: PackedScene = preload("res://minigames/dinamit/MasaDinamit.tscn")
const DENGE_SCENE: PackedScene = preload("res://minigames/denge/Denge.tscn")
const CEVIR_SCENE: PackedScene = preload("res://minigames/cevir/Cevir.tscn")
const QUIZ_SCENE: PackedScene = preload("res://minigames/kim_bilir/KimBilir.tscn")
const GAME_NAMES: Array[String] = ["DİNAMİT", "DENGE", "ÇEVİR", "KİM BİLİR?"]

const FACE_NAMES: Array[String] = ["Neşeli", "Gülen", "Şaşkın", "Meraklı", "Kedi", "Bıyıklı", "Şapşal", "Uzaylı"]
const COLOR_NAMES: Array[String] = ["Bal", "Nane", "Leylak", "Çilek", "Gök", "Şeftali"]

@onready var lobby: PartyLobby = %Lobby
@onready var safe_margin: MarginContainer = %SafeMargin
@onready var menu: Control = %Menu
@onready var home: VBoxContainer = %Home
@onready var editor: VBoxContainer = %Profile
@onready var nearby: VBoxContainer = %Nearby
@onready var room: VBoxContainer = %Room
@onready var games: VBoxContainer = %Games
@onready var settings: VBoxContainer = %Settings
@onready var back: Button = %Back
@onready var edit_profile: Button = %EditProfile
@onready var host_button: Button = %Host
@onready var search_button: Button = %Search
@onready var save_profile: Button = %SaveProfile
@onready var nickname: LineEdit = %Nickname
@onready var editor_avatar: PartyAvatar = %EditorAvatar
@onready var home_avatar: PartyAvatar = %HomeAvatar
@onready var home_name: Label = %HomeName
@onready var home_notice: Label = %HomeNotice
@onready var editor_notice: Label = %EditorNotice
@onready var color_button: Button = %Color
@onready var face_button: Button = %Face
@onready var room_list: VBoxContainer = %RoomList
@onready var nearby_status: Label = %NearbyStatus
@onready var room_status: Label = %RoomStatus
@onready var local_avatar: PartyAvatar = %LocalAvatar
@onready var peer_avatar: PartyAvatar = %PeerAvatar
@onready var local_name: Label = %LocalName
@onready var peer_name: Label = %PeerName
@onready var local_role: Label = %LocalRole
@onready var peer_role: Label = %PeerRole
@onready var start_game: Button = %StartGame
@onready var leave_room: Button = %LeaveRoom
@onready var connection_test: Button = %ConnectionTest
@onready var transport_hint: Label = %Transport
@onready var photo_button: Button = %Photo
@onready var photo_hint: Label = %PhotoHint
@onready var remove_photo: Button = %RemovePhoto
@onready var party_art: Control = %PartyArt
@onready var reduce_motion: CheckButton = %ReduceMotion

var _connecting := false
var _profile: PartyProfile = PartyProfile.new()
var _draft_color: int = 0
var _draft_face: int = 0
var _after_profile: Callable
var _game: MiniGameBase
var _draft_photo: Image
var _photo_picker: AvatarPhotoPicker
var _page_tween: Tween
var _avatar_tween: Tween
var _keyboard_height: int = 0
var _selected_card_style: StyleBox
var _unselected_card_style: StyleBox
var _scroll_pages: Dictionary[Control, ScrollContainer] = {}
var _extra_seats: Array[HBoxContainer] = []
var _room_profile: Button
var _return_to_room: bool = false
var _game_cards: Array[Button] = []
var _leaderboard: PartyLeaderboard
var _playlist_summary: Label
var _room_plan: Label
var _round_setting: Button
var _difficulty_setting: Button
var _topic_rows: VBoxContainer
var _quiz_settings: Button
var _topic_buttons: Array[CheckButton] = []
var _setup_done: Button
var _connection_banner: Label

func _ready() -> void:
	_profile.load_saved()
	PartyAudio.reduced_motion = _profile.reduced_motion
	PartyAudio.begin_music()
	_prepare_layout()
	_add_audio_setting("Oyun sesi", PartyAudio.effects_enabled, PartyAudio.set_effects_enabled)
	_add_audio_setting("Oyun müziği", PartyAudio.music_enabled, PartyAudio.set_music_enabled)
	_photo_picker = AvatarPhotoPicker.new()
	add_child(_photo_picker)
	_photo_picker.finished.connect(_on_photo_picked)
	photo_button.pressed.connect(_pick_photo)
	remove_photo.pressed.connect(_clear_photo)
	(%Shuffle as Button).pressed.connect(_randomize_avatar)
	reduce_motion.set_pressed_no_signal(_profile.reduced_motion)
	reduce_motion.toggled.connect(_change_motion_preference)
	party_art.set("reduced_motion", _profile.reduced_motion)
	edit_profile.pressed.connect(_show_profile)
	(%SettingsButton as Button).pressed.connect(_show_page.bind(settings))
	(%ChooseGame as Button).pressed.connect(_open_setup)
	_game_cards = [%SelectDinamit, %DengePreview, %CevirPreview, %QuizPreview]
	for index: int in range(_game_cards.size()):
		_game_cards[index].pressed.connect(_select_game.bind(index + 1))

	_selected_card_style = (%SelectDinamit as Button).get_theme_stylebox("normal")
	_unselected_card_style = (%DengePreview as Button).get_theme_stylebox("normal")
	_prepare_series_ui()
	host_button.pressed.connect(_request_lobby.bind(_host_room))
	search_button.pressed.connect(_request_lobby.bind(_search_rooms))
	PartyBackButton.style(back)
	back.pressed.connect(_navigate_back)
	save_profile.pressed.connect(_save_profile)
	nickname.text_submitted.connect(_submit_profile)
	color_button.pressed.connect(_cycle_color)
	face_button.pressed.connect(_cycle_face)
	start_game.pressed.connect(lobby.start_game)
	leave_room.pressed.connect(_leave_to_home)
	connection_test.pressed.connect(_open_connection_test)
	connection_test.visible = not OS.has_feature("mobile") and not PartyNetworkBridge.is_mock_mode and not PartyNetworkBridge.is_pc_ble_bridge_mode
	if PartyNetworkBridge.is_pc_ble_bridge_mode:
		transport_hint.text = "PC Bluetooth köprüsü · pc_ble_bridge.py çalışır durumda olmalı."
	if not PartyNetworkBridge.is_mock_mode and not PartyNetworkBridge.is_pc_ble_bridge_mode:
		var has_ble := Engine.has_singleton("PocketPartyBLE")
		_add_audio_setting("Aynı Wi-Fi ile oyna", not has_ble, _select_wifi)
		_select_wifi(not has_ble)
	lobby.changed.connect(_update_lobby)
	lobby.game_requested.connect(_open_game)
	lobby.series_changed.connect(_show_series)
	lobby.room_returned.connect(_return_to_lobby)
	lobby.connection_hint.connect(_show_connection_hint)
	lobby.lobby_ended.connect(_on_lobby_ended)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	if OS.has_feature("mobile"):
		_disable_touch_hover(self)
	_show_home()

func _process(_delta: float) -> void:
	if not OS.has_feature("mobile"):
		return
	var keyboard_height: int = DisplayServer.virtual_keyboard_get_height()
	if keyboard_height == _keyboard_height:
		return
	_keyboard_height = keyboard_height
	# Keep the name and save action above the keyboard without scrolling the poster.
	var typing_name: bool = editor.visible and _keyboard_height > 0
	(editor.get_node("Header/Title") as Control).visible = not typing_name
	(editor.get_node("Preview") as Control).visible = not typing_name
	(editor.get_node("PhotoActions") as Control).visible = not typing_name
	(%Options as Control).visible = not typing_name and _draft_photo == null
	photo_hint.visible = not typing_name and _draft_photo != null
	_apply_safe_area()

func _unhandled_input(event: InputEvent) -> void:
	if menu.visible and back.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_navigate_back()

func _show_page(page: Control) -> void:
	if page != editor and nickname.has_focus():
		nickname.release_focus()
		DisplayServer.virtual_keyboard_hide()
	var changing: bool = not page.visible
	if changing:
		if _page_tween != null:
			_page_tween.kill()
	for wrapped: Control in _scroll_pages:
		_scroll_pages[wrapped].visible = wrapped == page
	home.visible = page == home
	editor.visible = page == editor
	nearby.visible = page == nearby
	room.visible = page == room
	games.visible = page == games
	settings.visible = page == settings
	back.visible = page != home
	if page != home:
		var header: HBoxContainer = page.get_node("Header")
		if back.get_parent() != header:
			back.reparent(header, false)
			header.move_child(back, 0)
	if changing:
		page.modulate.a = 0.0 if not _profile.reduced_motion else 1.0
		if not _profile.reduced_motion:
			_page_tween = create_tween()
			_page_tween.tween_property(page, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _show_home(message: String = "") -> void:
	_show_page(home)
	home_avatar.avatar = _profile.avatar
	home_avatar.photo_texture = ImageTexture.create_from_image(_profile.photo) if _profile.photo != null else null
	home_name.text = _profile.nickname if not _profile.nickname.is_empty() else "Profil oluştur"
	home_notice.text = message
	home_notice.visible = not message.is_empty()

func _request_lobby(next: Callable) -> void:
	if _connecting:
		return
	_connecting = true
	host_button.disabled = true
	search_button.disabled = true
	var ok := await PartyNetworkBridge.prepare_lobby()
	_connecting = false
	host_button.disabled = false
	search_button.disabled = false
	if ok and home.visible:
		_require_profile(next)
	elif not ok and home.visible:
		_show_bluetooth_error()

func _require_profile(next: Callable) -> void:
	if _profile.nickname.is_empty():
		_after_profile = next
		_show_profile()
	else:
		next.call()

func _show_profile(from_room: bool = false) -> void:
	_return_to_room = from_room
	_show_page(editor)
	nickname.text = _profile.nickname
	_draft_color = _profile.avatar % PartyProfile.COLOR_COUNT
	_draft_face = _profile.avatar / PartyProfile.COLOR_COUNT
	_draft_photo = _profile.photo
	editor_notice.hide()
	_update_avatar()
	_update_photo_preview()

func _save_profile() -> void:
	var value: String = nickname.text.strip_edges()
	if not PartyProfile.is_valid_name(value):
		editor_notice.text = "Bir takma ad gir. Adın uzunsa kısaltmayı dene."
		editor_notice.show()
		nickname.grab_focus()
		return
	var updated: PartyProfile = PartyProfile.new()
	updated.nickname = value
	updated.avatar = editor_avatar.avatar
	updated.photo = _draft_photo
	updated.reduced_motion = _profile.reduced_motion
	if updated.save() != OK:
		editor_notice.text = "Profil kaydedilemedi. Tekrar dene."
		editor_notice.show()
		return
	_profile = updated
	if _return_to_room and lobby.state in [PartyLobby.State.HOST, PartyLobby.State.GUEST]:
		_return_to_room = false
		lobby.update_local_profile(updated)
		_show_page(room)
		return
	var next: Callable = _after_profile
	_after_profile = Callable()
	_show_home()
	if next.is_valid():
		next.call()

func _submit_profile(_value: String) -> void:
	if not save_profile.disabled:
		_save_profile()

func _cycle_color() -> void:
	_draft_color = (_draft_color + 1) % PartyProfile.COLOR_COUNT
	_update_avatar()
	_animate_avatar()

func _cycle_face() -> void:
	_draft_face = (_draft_face + 1) % PartyProfile.FACE_COUNT
	_update_avatar()
	_animate_avatar()

func _randomize_avatar() -> void:
	_draft_face = (_draft_face + randi_range(1, PartyProfile.FACE_COUNT - 1)) % PartyProfile.FACE_COUNT
	_draft_color = randi_range(0, PartyProfile.COLOR_COUNT - 1)
	_update_avatar()
	_animate_avatar()

func _animate_avatar() -> void:
	if _avatar_tween != null:
		_avatar_tween.kill()
	editor_avatar.pivot_offset = editor_avatar.size * 0.5
	editor_avatar.scale = Vector2.ONE
	if not _profile.reduced_motion:
		editor_avatar.scale = Vector2.ONE * 0.92
		_avatar_tween = create_tween()
		_avatar_tween.tween_property(editor_avatar, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _pick_photo() -> void:
	editor_notice.hide()
	photo_button.disabled = _photo_picker.open()
	save_profile.disabled = photo_button.disabled
	if not photo_button.disabled:
		editor_notice.text = "Fotoğraf seçici açılamadı."
		editor_notice.show()

func _on_photo_picked(photo: Image, failed: bool) -> void:
	photo_button.disabled = false
	save_profile.disabled = false
	if not editor.visible:
		return
	if failed:
		editor_notice.text = "Fotoğraf okunamadı. Başka bir görsel seç."
		editor_notice.show()
	elif photo != null:
		_draft_photo = photo
		_update_photo_preview()
		_animate_avatar()

func _clear_photo() -> void:
	_draft_photo = null
	_update_photo_preview()
	_animate_avatar()

func _update_photo_preview() -> void:
	var has_photo: bool = _draft_photo != null
	editor_avatar.photo_texture = ImageTexture.create_from_image(_draft_photo) if has_photo else null
	photo_button.text = "Fotoğrafı değiştir" if has_photo else "Galeriden fotoğraf seç"
	remove_photo.visible = has_photo
	photo_hint.visible = has_photo
	(%Options as HBoxContainer).visible = not has_photo

func _change_motion_preference(enabled: bool) -> void:
	_profile.reduced_motion = enabled
	PartyAudio.reduced_motion = enabled
	party_art.set("reduced_motion", enabled)
	if _profile.save() != OK:
		_show_home("Hareket tercihi kaydedilemedi.")

func _select_wifi(enabled: bool) -> void:
	PartyNetworkBridge.prefer_wifi = enabled
	transport_hint.text = "Tüm oyuncular aynı Wi-Fi ağına bağlanmalı." if enabled or not Engine.has_singleton("PocketPartyBLE") else "Yakındaki oyunculara Bluetooth ile bağlan."

func _update_avatar() -> void:
	editor_avatar.avatar = _draft_face * PartyProfile.COLOR_COUNT + _draft_color
	color_button.text = "Renk · %s  ›" % COLOR_NAMES[_draft_color]
	face_button.text = "Yüz · %s  ›" % FACE_NAMES[_draft_face]

func _host_room() -> void:
	if lobby.open(_profile):
		_refresh_setup()
		_show_page(games)
	else:
		_show_bluetooth_error()

func _search_rooms() -> void:
	if not lobby.scan(_profile):
		_show_bluetooth_error()

func _show_bluetooth_error() -> void:
	if not PartyNetworkBridge.access_error.is_empty():
		_show_home(PartyNetworkBridge.access_error + " Ayarlardan aynı Wi-Fi ile de oynayabilirsin.")
	elif OS.get_name() == "Windows":
		_show_home("PC’de lobi için pc_ble_bridge.py betiğini çalıştır ve oyunu --pc-ble-bridge seçeneğiyle başlat. UDP 42425 boş olmalı.")
	else:
		_show_home("Bağlantı açılamadı. Bluetooth ve Wi-Fi ayarlarını kontrol et.")

func _update_lobby() -> void:
	match lobby.state:
		PartyLobby.State.SEARCHING:
			_show_page(nearby)
			_update_room_list()
		PartyLobby.State.JOINING:
			_show_page(nearby)
			_update_room_list()
			nearby_status.text = "%s lobisine bağlanılıyor…" % lobby.peer_profile.nickname
		PartyLobby.State.HOST, PartyLobby.State.GUEST:
			if games.visible:
				_refresh_setup()
			if not games.visible and not (editor.visible and _return_to_room):
				_show_page(room)
			_update_room()

func _update_room_list() -> void:
	var count: int = 0
	for child: Node in room_list.get_children():
		room_list.remove_child(child)
		child.queue_free()
	for id: int in lobby.rooms:
		var candidate: PartyLobby.NearbyRoom = lobby.rooms[id]
		if candidate.profile == null:
			continue
		count += 1
		var item: HBoxContainer = HBoxContainer.new()
		item.add_theme_constant_override("separation", 10)
		var avatar: PartyAvatar = PartyAvatar.new()
		avatar.avatar = candidate.profile.avatar
		if candidate.profile.photo != null:
			avatar.photo_texture = ImageTexture.create_from_image(candidate.profile.photo)
		avatar.custom_minimum_size = Vector2(48, 48)
		avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(avatar)
		var join_button: Button = Button.new()
		join_button.text = "%s  ·  %d/%d  ›" % [candidate.profile.nickname, candidate.count, candidate.capacity]
		join_button.custom_minimum_size.y = 48.0
		join_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		join_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		join_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		join_button.disabled = lobby.state != PartyLobby.State.SEARCHING or candidate.count >= candidate.capacity
		join_button.pressed.connect(lobby.join.bind(id))
		item.add_child(join_button)
		room_list.add_child(item)
	var wifi := PartyNetworkBridge.is_lan_mode
	nearby_status.text = ("Aynı Wi-Fi ağındaki lobiler aranıyor." if wifi else "Yakındaki lobiler aranıyor. Bluetooth’u açık tut.") if count == 0 else "Katılmak istediğin lobiyi seç."
	(nearby.get_node("NearbyHelp") as Label).text = "Arkadaşın aynı ağa bağlanıp Lobi kur’a dokunsun." if wifi else "Arkadaşın Bluetooth’u açıp Lobi kur’a dokunsun."

func _update_room() -> void:
	var host: bool = lobby.state == PartyLobby.State.HOST
	var chosen: int = lobby.series.game_for_round(1)
	var seats: Array[int] = lobby.members.keys()
	seats.sort()
	var peer: PartyProfile = lobby.members[seats[0]].profile if not seats.is_empty() else null
	local_name.text = _profile.nickname
	local_role.text = "Sen · Lobi lideri" if host else "Sen"
	_set_avatar(local_avatar, _profile)
	peer_avatar.modulate.a = 1.0 if peer != null else 0.0
	if peer != null:
		_set_avatar(peer_avatar, peer)
	peer_name.text = peer.nickname if peer != null else "Boş koltuk"
	peer_role.text = ("Oyuncu" if host else "Lobi lideri") if peer != null else "Oyuncu bekleniyor"
	for index: int in range(_extra_seats.size()):
		var seat: HBoxContainer = _extra_seats[index]
		seat.get_parent().visible = lobby.capacity() == 4
		var player: PartyProfile
		if seats.size() > index + 1:
			player = lobby.members[seats[index + 1]].profile
		var avatar: PartyAvatar = seat.get_child(0) as PartyAvatar
		avatar.modulate.a = 1.0 if player != null else 0.0
		if player != null:
			_set_avatar(avatar, player)
		(seat.get_child(1) as Label).text = player.nickname if player != null else "Boş koltuk"
	start_game.visible = host
	start_game.text = "PARTİYİ BAŞLAT" if lobby.series.is_multi_round() else "OYUNU BAŞLAT"
	_room_plan.text = _describe_playlist()
	start_game.disabled = not lobby.can_start()
	_room_profile.disabled = lobby.starting
	_update_game_card(chosen, host)
	if lobby.starting:
		room_status.text = "Parti hazırlanıyor…"
	elif not host:
		room_status.text = "Ev sahibinin oyunu açması bekleniyor."
	elif lobby.can_start():
		room_status.text = "%d / %d oyuncu · Başlamaya hazır" % [lobby.player_count(), lobby.capacity()]
	else:
		room_status.text = "%d / %d oyuncu · Başlamak için en az 2 oyuncu gerekli." % [lobby.player_count(), lobby.capacity()]
	if lobby.photos_syncing() and not lobby.starting:
		room_status.text += " · Fotoğraf geliyor…"

func _set_avatar(avatar: PartyAvatar, profile: PartyProfile) -> void:
	avatar.avatar = profile.avatar
	if avatar.has_meta("party_image") and avatar.get_meta("party_image") == profile.photo:
		return
	avatar.set_meta("party_image", profile.photo)
	avatar.photo_texture = ImageTexture.create_from_image(profile.photo) if profile.photo != null else null

func _select_game(id: int) -> void:
	lobby.set_selection(id)

func _update_game_card(id: int, host: bool) -> void:
	var choose: Button = %ChooseGame
	(choose.get_node("Icon") as Control).set("artwork", id + 2)
	(choose.get_node("Icon") as Control).queue_redraw()
	(choose.get_node("GameName") as Label).text = "OYUN SIRASI"
	(choose.get_node("Mechanic") as Label).text = "%d tur  ·  2–4 oyuncu" % lobby.series.total_rounds()
	var name_label: Label = choose.get_node("GameName") as Label
	name_label.add_theme_font_size_override("font_size", 34)
	choose.accessibility_name = "Oyun sırasını düzenle"
	choose.disabled = not host or lobby.starting

func _open_game() -> void:
	_show_series()

func _show_series() -> void:
	if lobby.state != PartyLobby.State.PLAYING:
		return
	_close_game()
	menu.hide()
	var round_number: int = lobby.series.round_index
	if lobby.series.phase in [PartySeries.Phase.BOARD, PartySeries.Phase.COMPLETE]:
		_leaderboard = PartyLeaderboard.new()
		_leaderboard.series = lobby.series
		_leaderboard.roster = lobby.participant_names()
		_leaderboard.prefer_reduced_motion = _profile.reduced_motion
		_leaderboard.wait_for_connection = _connection_banner.visible
		if PartyNetworkBridge.local_player_id == 0:
			_leaderboard.can_continue = lobby.board_can_advance
		_leaderboard.leave_lobby_requested.connect(_leave_to_home)
		_leaderboard.advance_requested.connect(lobby.advance_round)
		_leaderboard.lobby_requested.connect(lobby.reopen)
		add_child(_leaderboard)
		_move_connection_banner()
		return
	if lobby.series.phase != PartySeries.Phase.GAME:
		return
	var scenes: Array[PackedScene] = [GROUP_DINAMIT_SCENE, DENGE_SCENE, CEVIR_SCENE, QUIZ_SCENE]
	var id: int = lobby.series.current_game()
	_game = scenes[id - 1].instantiate() as MiniGameBase
	_game.set("lobby_tag", lobby.active_round_tag())
	_game.set("lobby_local_name", _profile.nickname)
	_game.set("lobby_peer_name", lobby.peer_profile.nickname if lobby.peer_profile != null else "Rakip")
	_game.set("prefer_reduced_motion", _profile.reduced_motion)
	_game.party_mode = true
	_game.roster = lobby.participant_names()
	if id == 4:
		_game.set("short_party_round", lobby.series.is_multi_round())
		_game.set("category_mask", lobby.series.categories)
		_game.set("difficulty_filter", lobby.series.difficulty)
		_game.set("_decks", lobby.series.quiz_decks)
	_game.connect("leave_lobby_requested", _leave_to_home)
	_game.party_round_finished.connect(_after_game_round.bind(round_number, _game))
	add_child(_game)
	_move_connection_banner()
	if PartyNetworkBridge.local_player_id == 0:
		_auto_start(_game)

func _auto_start(game: MiniGameBase) -> void:
	await get_tree().create_timer(1.20).timeout
	if is_instance_valid(game) and game == _game and lobby.series.phase == PartySeries.Phase.GAME:
		game.begin_party_round()

func _after_game_round(winner: int, round_number: int, game: MiniGameBase) -> void:
	await get_tree().create_timer(3.3 if game.game_id == 4 else 2.05).timeout
	if is_instance_valid(game) and _game == game and lobby.series.round_index == round_number:
		lobby.round_finished(winner)

func _return_to_lobby() -> void:
	_close_game()
	_show_page(room)
	_update_room()

func _move_connection_banner() -> void:
	move_child(_connection_banner, get_child_count() - 1)

func _show_connection_hint(message: String) -> void:
	_connection_banner.text = message
	_connection_banner.visible = not message.is_empty()
	if is_instance_valid(_leaderboard):
		_leaderboard.wait_for_connection = _connection_banner.visible

func _open_connection_test() -> void:
	_game = DINAMIT_SCENE.instantiate() as DinamitMinigame
	_game.leave_lobby_requested.connect(_leave_to_home)
	_game.show_menu_button = true
	_game.prefer_reduced_motion = _profile.reduced_motion
	menu.hide()
	add_child(_game)

func _navigate_back() -> void:
	if games.visible:
		_show_page(room)
	elif editor.visible and _return_to_room:
		_return_to_room = false
		_show_page(room)
	elif editor.visible or settings.visible:
		_after_profile = Callable()
		_show_home()
	else:
		_leave_to_home()

func _leave_to_home() -> void:
	_return_to_room = false
	lobby.leave()
	_close_game()
	_show_home()

func _on_lobby_ended(message: String) -> void:
	if lobby.state == PartyLobby.State.HOST:
		room_status.text = "%s Yeni oyuncu katılabilir." % message
	else:
		_close_game()
		_show_home(message)

func _close_game() -> void:
	if is_instance_valid(_leaderboard):
		remove_child(_leaderboard)
		_leaderboard.queue_free()
		_leaderboard = null
	if is_instance_valid(_game):
		remove_child(_game)
		_game.queue_free()
		_game = null
	menu.show()

func _disable_touch_hover(root: Node) -> void:
	if theme != null:
		theme.set_stylebox("hover", "Button", theme.get_stylebox("normal", "Button"))
		theme.set_stylebox("hover_mirrored", "Button", theme.get_stylebox("normal", "Button"))
		theme.set_color("font_hover_color", "Button", theme.get_color("font_color", "Button"))
	for child: Node in root.get_children():
		if child is Button:
			var btn: Button = child as Button
			if btn.has_theme_stylebox_override("normal"):
				btn.add_theme_stylebox_override("hover", btn.get_theme_stylebox("normal"))
			elif btn.has_theme_stylebox_override("hover"):
				btn.remove_theme_stylebox_override("hover")
		_disable_touch_hover(child)

func _apply_safe_area() -> void:
	if not OS.has_feature("mobile"):
		return
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var window_size: Vector2i = DisplayServer.window_get_size()
	if not safe.has_area() or window_size.x <= 0 or window_size.y <= 0:
		return
	var ratio: Vector2 = get_viewport_rect().size / Vector2(window_size)
	var trailing: Vector2i = window_size - safe.end
	safe_margin.add_theme_constant_override("margin_left", maxi(24, roundi(safe.position.x * ratio.x) + 16))
	safe_margin.add_theme_constant_override("margin_top", maxi(24, roundi(safe.position.y * ratio.y) + 16))
	safe_margin.add_theme_constant_override("margin_right", maxi(24, roundi(trailing.x * ratio.x) + 16))
	var bottom_inset: int = maxi(trailing.y, _keyboard_height if editor.visible else 0)
	safe_margin.add_theme_constant_override("margin_bottom", maxi(24, roundi(bottom_inset * ratio.y) + 16))

func _prepare_layout() -> void:
	for page: Control in [editor, nearby, room, games, settings]:
		var title: Control = page.get_node("Title")
		var header := HBoxContainer.new()
		header.name = "Header"
		header.add_theme_constant_override("separation", 8)
		page.add_child(header)
		page.move_child(header, 0)
		title.reparent(header, false)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_wrap_page(page)
	var profile_card: PanelContainer = editor.get_node("Preview") as PanelContainer
	var panel: StyleBoxFlat = StyleBoxFlat.new()
	panel.bg_color = Color("#182dba")
	panel.border_color = Color("#4d5acf")
	panel.set_border_width_all(2)
	panel.set_corner_radius_all(26)
	profile_card.add_theme_stylebox_override("panel", panel)
	profile_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_card.size_flags_stretch_ratio = 1.0
	var gap: Control = Control.new()
	gap.size_flags_stretch_ratio = 0.23
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.add_child(gap)
	editor.move_child(gap, save_profile.get_index())
	var profile_action: Button = Button.new()
	profile_action.text = "Profilimi düzenle"
	profile_action.custom_minimum_size.y = 44
	profile_action.theme_type_variation = &"Quiet"
	profile_action.pressed.connect(_show_profile.bind(true))
	room.add_child(profile_action)
	room.move_child(profile_action, leave_room.get_index())
	_room_profile = profile_action
	var local_card: PanelContainer = room.get_node("LocalCard") as PanelContainer
	var peer_card: PanelContainer = room.get_node("PeerCard") as PanelContainer
	var assets: StyleBoxFlat = local_card.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	assets.set_corner_radius_all(15)
	for edge: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		assets.set_content_margin(edge, 7.0)
	var player_grid: GridContainer = GridContainer.new()
	player_grid.columns = 2
	player_grid.add_theme_constant_override("h_separation", 8)
	player_grid.add_theme_constant_override("v_separation", 8)
	room.add_child(player_grid)
	room.move_child(player_grid, local_card.get_index())
	for card: PanelContainer in [local_card, peer_card]:
		card.reparent(player_grid, false)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", assets)
	for slot: int in range(2):
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", assets)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		player_grid.add_child(card)
		var seat: HBoxContainer = HBoxContainer.new()
		seat.custom_minimum_size.y = 41
		seat.add_theme_constant_override("separation", 6)
		var avatar: PartyAvatar = PartyAvatar.new()
		avatar.custom_minimum_size = Vector2(36, 36)
		var label: Label = Label.new()
		label.text = "Boş koltuk"
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", Color("#10156c"))
		label.add_theme_font_override("font", preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf"))
		label.add_theme_font_size_override("font_size", 22)
		seat.add_child(avatar)
		seat.add_child(label)
		card.add_child(seat)
		_extra_seats.append(seat)


func _wrap_page(page: Control) -> void:
	var parent: Control = page.get_parent() as Control
	var index: int = page.get_index()
	var wrapper: ScrollContainer = ScrollContainer.new()
	wrapper.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	wrapper.follow_focus = true
	parent.add_child(wrapper)
	parent.move_child(wrapper, index)
	wrapper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.reparent(wrapper, false)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wrapper.visible = page.visible
	_scroll_pages[page] = wrapper

func _add_audio_setting(title: String, initial: bool, callback: Callable) -> void:
	var source: CheckButton = reduce_motion
	var control: CheckButton = source.duplicate(0) as CheckButton
	control.text = title
	control.set_pressed_no_signal(initial)
	control.toggled.connect(callback)
	if title == "Aynı Wi-Fi ile oyna" and not Engine.has_singleton("PocketPartyBLE"):
		control.disabled = true
	settings.add_child(control)
	settings.move_child(control, transport_hint.get_index())



func _prepare_series_ui() -> void:
	_room_plan = _menu_label("", 19)
	room.add_child(_room_plan)
	room.move_child(_room_plan, start_game.get_index())
	_room_plan.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_playlist_summary = _menu_label("", 18)
	games.add_child(_playlist_summary)
	games.move_child(_playlist_summary, 1)
	_round_setting = _menu_button("")
	_round_setting.pressed.connect(_cycle_round_setting)
	games.add_child(_round_setting)
	games.move_child(_round_setting, 2)
	_quiz_settings = _menu_button("Kim Bilir? · Soruları düzenle")
	_quiz_settings.pressed.connect(func() -> void: _topic_rows.visible = not _topic_rows.visible)
	games.add_child(_quiz_settings)
	_topic_rows = VBoxContainer.new()
	_topic_rows.add_theme_constant_override("separation", 5)
	games.add_child(_topic_rows)
	_topic_rows.hide()
	_difficulty_setting = _menu_button("")
	_difficulty_setting.pressed.connect(func() -> void: lobby.set_difficulty((lobby.series.difficulty + 1) % 4))
	_topic_rows.add_child(_difficulty_setting)
	for index: int in range(PartySeries.CATEGORY_NAMES.size()):
		var control: CheckButton = reduce_motion.duplicate(0) as CheckButton
		control.text = PartySeries.CATEGORY_NAMES[index]
		control.custom_minimum_size.y = 44.0
		control.pressed.connect(lobby.toggle_category.bind(index))
		_topic_rows.add_child(control)
		_topic_buttons.append(control)

	_setup_done = _menu_button("Lobiye dön →")
	_setup_done.pressed.connect(_show_page.bind(room))
	games.add_child(_setup_done)
	_connection_banner = _menu_label("", 18)
	add_child(_connection_banner)
	_connection_banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_connection_banner.offset_top = 4
	_connection_banner.offset_bottom = 30
	_connection_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_connection_banner.add_theme_color_override("font_color", Color("#fff6df"))
	_connection_banner.add_theme_color_override("font_outline_color", Color("#10156c"))
	_connection_banner.add_theme_constant_override("outline_size", 5)
	_connection_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_connection_banner.hide()

func _open_setup() -> void:
	if lobby.state != PartyLobby.State.HOST or lobby.starting:
		return
	_refresh_setup()
	_show_page(games)

func _refresh_setup() -> void:
	_playlist_summary.text = "%d tur · %s" % [lobby.series.total_rounds(), _describe_playlist()] if not lobby.series.playlist.is_empty() else _describe_playlist()
	_round_setting.text = "Tur ayarı · Her oyun bir kez" if lobby.series.round_setting == 1 else "Tur ayarı · En az %d tur" % lobby.series.round_setting
	_setup_done.text = "Lobiye dön →"
	_quiz_settings.visible = 4 in lobby.series.playlist
	if not _quiz_settings.visible:
		_topic_rows.hide()
	var levels: Array[String] = ["Karışık", "Kolay", "Orta", "Zor"]
	_difficulty_setting.text = "Zorluk · %s" % levels[lobby.series.difficulty]
	for index: int in range(_topic_buttons.size()):
		_topic_buttons[index].set_pressed_no_signal((lobby.series.categories & (1 << index)) != 0)
	for index: int in range(_game_cards.size()):
		var game: Button = _game_cards[index]
		var position: int = lobby.series.playlist.find(index + 1)
		var selected: bool = position >= 0
		var box: StyleBox = _selected_card_style if selected else _unselected_card_style
		game.add_theme_stylebox_override("normal", box)
		game.add_theme_stylebox_override("hover", box)
		game.add_theme_stylebox_override("pressed", box)
		(game.get_node("Subtitle") as Label).text = "✓  %d. sırada" % (position + 1) if selected else "+  Sıraya ekle"
		game.accessibility_name = "%s · %s" % [GAME_NAMES[index], (game.get_node("Subtitle") as Label).text]

func _describe_playlist() -> String:
	var names: PackedStringArray = []
	for id: int in lobby.series.playlist:
		names.append(PartySeries.GAME_NAMES[id - 1])
	return "Başlatmak için en az bir oyun ekle." if names.is_empty() else " → ".join(names)

func _cycle_round_setting() -> void:
	var rounds: Array[int] = [1, 3, 5]
	lobby.set_round_setting(rounds[(rounds.find(lobby.series.round_setting) + 1) % rounds.size()])

func _menu_label(title: String, font_size: int) -> Label:
	var result: Label = Label.new()
	result.text = title
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.add_theme_font_size_override("font_size", font_size)
	return result

func _menu_button(title: String) -> Button:
	var result: Button = Button.new()
	result.text = title
	result.custom_minimum_size.y = 46
	result.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return result
