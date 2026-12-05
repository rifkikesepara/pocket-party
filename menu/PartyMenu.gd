extends Control

const DINAMIT_SCENE: PackedScene = preload("res://minigames/dinamit/Dinamit.tscn")
const GROUP_DINAMIT_SCENE: PackedScene = preload("res://minigames/dinamit/MasaDinamit.tscn")
const DENGE_SCENE: PackedScene = preload("res://minigames/denge/Denge.tscn")
const CEVIR_SCENE: PackedScene = preload("res://minigames/cevir/Cevir.tscn")
const QUIZ_SCENE: PackedScene = preload("res://minigames/kim_bilir/KimBilir.tscn")
const GAME_NAMES: Array[String] = ["DİNAMİT", "DENGE", "ÇEVİR", "KİM BİLİR?", "YAY MEYDANI","İÇİNDEN SAY","VAMPİR KÖYLÜ","RENK MASASI","KÖSTEBEK"]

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
var table := LobbyTable.new()
var _game_scroll:=ScrollContainer.new()
var _scroll_touch:=-1
var _scroll_start:=Vector2.ZERO
var _scroll_offset:=0
var _drag_scrolling:=false
var _ignore_tap_until:=0
var _extra_triggers:={}
var _extra_rows:={}
var _extra_buttons:={}
var _game_grid := GridContainer.new()
var _icons := HBoxContainer.new()
var _last_playlist: Array[int] = []
var _had_partner := false
var _room_profile: Button
var _return_to_room: bool = false
var _game_cards: Array[Button] = []
var _leaderboard: PartyLeaderboard
var _playlist_summary: Label
var _room_plan: Label
var _round_setting: Button
var _difficulty_setting: Button
var _topic_rows: VBoxContainer
var _quiz_dialog := Control.new()
var _settings_panel:=PanelContainer.new()
var _settings_index:=3
var _bow_settings: Button
var _dialog_heading: Label
var _bow_rows:=VBoxContainer.new()
var _team_button: Button
var _quiz_settings: Button
var _topic_buttons: Array[CheckButton] = []
var _setup_done: Button
var _connection_banner: Label

func _ready() -> void:
	_profile.load_saved()
	PartyAudio.reduced_motion = _profile.reduced_motion
	PartyAudio.begin_music()
	_prepare_layout()
	_style_switch(reduce_motion)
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
	for id in range(5,10):
		var wrapper := %QuizPreview.get_parent().duplicate(0) as Control
		games.add_child(wrapper)
		var card := wrapper.get_child(0) as Button
		card.unique_name_in_owner = false
		(card.get_node("Name") as Label).text = GAME_NAMES[id-1]
		card.get_node("Icon").set_script(preload("res://menu/PartyMenuArt.gd"))
		card.get_node("Icon").set("artwork",id+2)
		_game_cards.append(card)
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
	_quiz_dialog.hide()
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
	_apply_safe_area()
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
	_had_partner = false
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
	if not ok and not PartyNetworkBridge.prefer_wifi:
		PartyNetworkBridge.switch_to_lan()
		ok=PartyNetworkBridge.is_lan_mode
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

var shared_room:Control
func _shared_settings()->void:
	shared_room.hide()
	menu.show()
	_refresh_setup()
	_show_page(games)

func _setup_return()->void:
	if is_instance_valid(shared_room):
		_quiz_dialog.hide()
		menu.hide()
		shared_room.show()
		shared_room.apply_settings()
	else: _show_page(room)

func _open_shared(as_host:bool)->void:
	var large:=preload("res://menu/LargeParty.gd").new()
	large.nickname=_profile.nickname
	large.look=_profile.avatar
	if _profile.photo!=null:
		var thumbnail:=_profile.photo.duplicate() as Image
		thumbnail.resize(96,96,Image.INTERPOLATE_LANCZOS)
		large.portrait=thumbnail.save_jpg_to_buffer(0.78)
	large.auto_host=as_host
	shared_room=large
	lobby.series=PartySeries.new()
	lobby.editing_local_plan=as_host
	large.config=lobby.series
	large.settings_requested.connect(_shared_settings)
	large.leave_lobby_requested.connect(func():
		shared_room=null
		lobby.editing_local_plan=false
		large.queue_free()
		menu.show()
		_show_home()
	)
	menu.hide()
	add_child(large)
	large.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if as_host and large.hosting: _shared_settings()

func _host_room() -> void:
	_open_shared(true)

func _search_rooms() -> void:
	_open_shared(false)

func _show_bluetooth_error() -> void:
	if not PartyNetworkBridge.access_error.is_empty():
		_show_home(PartyNetworkBridge.access_error + " Ayarlardan aynı Wi-Fi ile de oynayabilirsin.")
	elif OS.get_name() == "Windows":
		_show_home("PC’de lobi için pc_ble_bridge.py betiğini çalıştır ve oyunu --pc-ble-bridge seçeneğiyle başlat. UDP 42425 boş olmalı.")
	else:
		_show_home("Bağlantı açılamadı. Bluetooth ve Wi-Fi ayarlarını kontrol et.")

func _update_lobby() -> void:
	if is_instance_valid(shared_room):
		if games.visible: _refresh_setup()
		return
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
	var local_id := PartyNetworkBridge.local_player_id
	for id in range(4):
		var profile: PartyProfile
		if id == local_id:
			profile = _profile
		elif lobby.members.has(id):
			profile = lobby.members[id].profile
		table.set_player(id, profile)
	var has_partner := lobby.player_count() >= 2
	if host and has_partner and not _had_partner and not PartyAudio.reduced_motion:
		start_game.modulate = Color("#ffce80")
		start_game.create_tween().tween_property(start_game,"modulate",Color.WHITE,0.65)
	_had_partner = has_partner
	if _last_playlist != lobby.series.playlist:
		_last_playlist.assign(lobby.series.playlist)
		for old in _icons.get_children():
			old.queue_free()
		for game_id in _last_playlist:
			var icon := preload("res://menu/PartyMenuArt.gd").new()
			icon.artwork = game_id + 2
			icon.custom_minimum_size = Vector2(32,32)
			icon.tooltip_text = PartySeries.GAME_NAMES[game_id-1]
			var chip := PanelContainer.new()
			var paper := StyleBoxFlat.new()
			paper.bg_color = Color("#fff6df")
			paper.set_corner_radius_all(16)
			chip.add_theme_stylebox_override("panel",paper)
			_icons.add_child(chip)
			chip.add_child(icon)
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

func _input(event:InputEvent) -> void:
	if not _game_scroll.is_visible_in_tree() or _quiz_dialog.visible:
		_scroll_touch=-1
		return
	if event is InputEventScreenTouch:
		if event.pressed and _scroll_touch<0 and _game_scroll.get_global_rect().has_point(event.position):
			_scroll_touch=event.index
			_scroll_start=event.position
			_scroll_offset=_game_scroll.scroll_vertical
			_drag_scrolling=false
		elif not event.pressed and event.index==_scroll_touch:
			_scroll_touch=-1
			if _drag_scrolling:
				_ignore_tap_until=Time.get_ticks_msec()+150
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and event.index==_scroll_touch:
		var distance:float=event.position.y-_scroll_start.y
		if absf(distance)>8 or _drag_scrolling:
			_drag_scrolling=true
			_ignore_tap_until=Time.get_ticks_msec()+150
			_game_scroll.scroll_vertical=_scroll_offset-roundi(distance)
			get_viewport().set_input_as_handled()

func _select_game(id: int) -> void:
	if Time.get_ticks_msec()<_ignore_tap_until:
		return
	lobby.set_selection(id)

func _update_game_card(id: int, host: bool) -> void:
	var choose: Button = %ChooseGame
	(choose.get_node("Icon") as Control).set("artwork", id + 2)
	(choose.get_node("Icon") as Control).queue_redraw()
	(choose.get_node("GameName") as Label).text = "SEÇİLEN OYUNLAR"
	(choose.get_node("Mechanic") as Label).text = "%d tur  ·  2–4 oyuncu" % lobby.series.total_rounds()
	var name_label: Label = choose.get_node("GameName") as Label
	name_label.add_theme_font_size_override("font_size", 34)
	choose.accessibility_name = "Oyunları seç"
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
	var scenes: Array[PackedScene] = [GROUP_DINAMIT_SCENE, DENGE_SCENE, CEVIR_SCENE, QUIZ_SCENE, preload("res://minigames/yay/Yay.tscn"), preload("res://minigames/saniye/Saniye.tscn"), preload("res://minigames/koy/Koy.tscn"), preload("res://minigames/renk/Renk.tscn"),preload("res://minigames/kostebek/Kostebek.tscn")]
	var id: int = lobby.series.current_game()
	_game = scenes[id - 1].instantiate() as MiniGameBase
	_game.set("lobby_tag", lobby.active_round_tag())
	_game.set("lobby_local_name", _profile.nickname)
	_game.set("lobby_peer_name", lobby.peer_profile.nickname if lobby.peer_profile != null else "Rakip")
	_game.set("prefer_reduced_motion", _profile.reduced_motion)
	_game.party_mode = true
	_game.roster = lobby.participant_names()
	if id==7:
		_game.set("two_vampires",lobby.series.two_vampires)
	if id==8:
		_game.set("initial_hand",5 if lobby.series.short_hand else 7)
		_game.set("full_match",not lobby.series.is_multi_round())
	if id == 5:
		_game.set("team_mode",lobby.series.team_archery)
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
	await get_tree().create_timer(3.4 if game.game_id in [4,6,7,8,9] else 1.55).timeout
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
	if _quiz_dialog.visible:
		_quiz_dialog.hide()
		return
	if games.visible:
		_setup_return()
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
	PartyPageMargins.apply(safe_margin,480 if settings.visible or editor.visible else 640,_keyboard_height if editor.visible else 0)

func _prepare_layout() -> void:
	for page: Control in [editor, nearby, room, games, settings]:
		var title: Control = page.get_node("Title")
		var header := HBoxContainer.new()
		header.name = "Header"
		header.add_theme_constant_override("separation", 8)
		page.add_child(header)
		page.move_child(header, 0)
		title.reparent(header, false)
		title.custom_minimum_size.y = 64
		title.poster_title = title.poster_title.replace("\n"," ")
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if page!=games:
			_wrap_page(page)
		else:
			page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	var first := room.get_node("LocalCard")
	room.add_child(table)
	room.move_child(table,first.get_index())
	first.hide()
	room.get_node("PeerCard").hide()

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

func _style_switch(control: CheckButton) -> void:
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var source := "pressed" if state in ["pressed","hover_pressed"] else ("disabled" if state == "disabled" else "normal")
		var box := host_button.get_theme_stylebox(source).duplicate() as StyleBox
		control.add_theme_stylebox_override(state,box)
		control.add_theme_stylebox_override(state+"_mirrored",box)
	for key in ["font_color","font_hover_color","font_hover_pressed_color","font_pressed_color","font_focus_color","font_disabled_color"]:
		control.add_theme_color_override(key,Color("#10156c"))
	control.add_theme_font_size_override("font_size",20)
	control.flat = false

func _add_audio_setting(title: String, initial: bool, callback: Callable) -> void:
	var source: CheckButton = reduce_motion
	var control: CheckButton = source.duplicate(0) as CheckButton
	control.text = title
	_style_switch(control)
	control.set_pressed_no_signal(initial)
	control.toggled.connect(callback)
	if title == "Aynı Wi-Fi ile oyna" and not Engine.has_singleton("PocketPartyBLE"):
		control.disabled = true
	settings.add_child(control)
	settings.move_child(control, transport_hint.get_index())



func _prepare_series_ui() -> void:
	var start_index := _game_cards[0].get_parent().get_index()
	games.add_child(_game_scroll)
	games.move_child(_game_scroll,start_index)
	_game_scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	_game_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	_game_scroll.scroll_deadzone=8
	_game_scroll.add_child(_game_grid)
	_game_grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_game_grid.add_theme_constant_override("h_separation",10)
	_game_grid.add_theme_constant_override("v_separation",10)
	for card in _game_cards:
		var wrapper := card.get_parent() as Control
		wrapper.reparent(_game_grid,false)
		wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for card in _game_cards:
		card.resized.connect(_layout_game_cards,CONNECT_DEFERRED)
	_game_grid.resized.connect(_layout_game_cards)
	_layout_game_cards()
	_room_plan = _menu_label("", 19)
	room.add_child(_room_plan)
	room.move_child(_room_plan, table.get_index()+1)
	_room_plan.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	room.add_child(_icons)
	room.move_child(_icons,table.get_index()+1)
	_playlist_summary = _menu_label("", 18)
	games.add_child(_playlist_summary)
	games.move_child(_playlist_summary, 1)
	_round_setting = _menu_button("")
	_round_setting.pressed.connect(_cycle_round_setting)
	games.add_child(_round_setting)
	games.move_child(_round_setting, 2)
	_quiz_settings = _settings_trigger(3,"Soru ayarları")
	_bow_settings = _settings_trigger(4,"Yay ayarları")
	add_child(_quiz_dialog)
	_quiz_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_quiz_dialog.hide()
	_quiz_dialog.z_index=50
	var shade:=ColorRect.new()
	shade.color=Color(0.02,0.03,0.18,0.68)
	_quiz_dialog.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.gui_input.connect(func(e:InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_quiz_dialog.hide()
	)
	var center:=CenterContainer.new()
	center.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_quiz_dialog.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(_settings_panel)
	_settings_panel.mouse_filter=Control.MOUSE_FILTER_STOP
	_quiz_dialog.resized.connect(_size_settings)

	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#152899")
	panel.set_corner_radius_all(20)
	panel.border_color=Color("#ffac80")
	panel.set_border_width_all(3)
	for edge in [SIDE_LEFT,SIDE_RIGHT,SIDE_TOP,SIDE_BOTTOM]:
		panel.set_content_margin(edge,16)
	_settings_panel.add_theme_stylebox_override("panel",panel)
	var shell:=VBoxContainer.new()
	_settings_panel.add_child(shell)
	shell.add_theme_constant_override("separation",10)
	_dialog_heading=_menu_label("",26)
	shell.add_child(_dialog_heading)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shell.add_child(scroll)
	var contents:=VBoxContainer.new()
	contents.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(contents)
	contents.add_child(_bow_rows)
	for index:int in [6,7]:
		var rows:=VBoxContainer.new()
		contents.add_child(rows)
		_extra_rows[index]=rows
		_extra_triggers[index]=_settings_trigger(index,GAME_NAMES[index]+" ayarları")
		var info:="İki vampir seçimi dört kişilik masada geçerli. Daha küçük masalarda bir vampir oynar." if index==6 else "Her el başladığında tüm oyuncular bu sayıda kart alır."
		rows.add_child(_menu_label(info,18))
		var button:=_menu_button("")
		rows.add_child(button)
		_extra_buttons[index]=button
		button.pressed.connect(lobby.toggle_game_option.bind(index+1))
	_topic_rows = VBoxContainer.new()
	_topic_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_topic_rows.add_theme_constant_override("separation",8)
	contents.add_child(_topic_rows)
	_dialog_heading.add_theme_font_override("font",preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf"))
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

	var done := _menu_button("Tamam")
	done.pressed.connect(_quiz_dialog.hide)
	shell.add_child(done)
	_team_button = _menu_button("")
	_team_button.pressed.connect(lobby.toggle_archery_teams)
	_bow_rows.add_child(_menu_label("2–3 kişi bireysel oynar. 4 kişide karşılıklı koltuklar takım olabilir.",19))
	_bow_rows.add_child(_team_button)
	_setup_done = _menu_button("Lobiye dön →")
	_setup_done.pressed.connect(_setup_return)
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

func _settings_trigger(index:int, title:String) -> Button:
	var b:=_menu_button("⋯")
	b.accessibility_name=title
	b.tooltip_text=title
	_game_cards[index].get_parent().add_child(b)
	b.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	b.offset_left=-56
	b.offset_right=-8
	b.offset_top=-23
	b.offset_bottom=23
	b.pressed.connect(func() -> void:
		if Time.get_ticks_msec()<_ignore_tap_until:
			return
		for key:int in _extra_rows:
			_extra_rows[key].visible=key==index
		_topic_rows.visible=index==3
		_bow_rows.visible=index==4
		_dialog_heading.text=GAME_NAMES[index]+" · Ayarlar"
		_settings_index=index
		_size_settings()
		_quiz_dialog.show()
		var first:Button=_extra_buttons.get(index,_difficulty_setting if index==3 else _team_button)
		first.grab_focus()
	)
	return b

func _size_settings() -> void:
	var available:=get_viewport_rect().size
	_settings_panel.custom_minimum_size=Vector2(minf(380,available.x-32),minf(510 if _settings_index==3 else 330,available.y-48))

func _layout_game_cards() -> void:
	_game_grid.columns = 2 if _game_grid.size.x >= 620 else 1
	for card in _game_cards:
		var narrow := _game_grid.columns == 2
		var icon := card.get_node("Icon") as Control
		icon.offset_left = 6 if narrow else 12
		icon.offset_right = 74 if narrow else 102
		var title := card.get_node("Name") as Label
		title.add_theme_font_override("font",preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf"))
		var reserved:=60 if card in [_game_cards[3],_game_cards[4],_game_cards[6],_game_cards[7]] else 10
		var points:=25 if narrow else 30
		var available:=maxf(90,card.size.x-80-reserved)
		while points>19 and title.get_theme_font("font").get_string_size(title.text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x>available:
			points-=1
		title.add_theme_font_size_override("font_size",points)
		for key in ["Name","Subtitle"]:
			var label := card.get_node(key) as Label
			label.anchor_left = 0
			label.offset_left = 80
			label.offset_right = -reserved
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			label.offset_top = 9 if key == "Name" else 46
		icon.offset_left = 10
		icon.offset_right = 66

func _open_setup() -> void:
	if lobby.state != PartyLobby.State.HOST or lobby.starting:
		return
	_refresh_setup()
	_show_page(games)

func _refresh_setup() -> void:
	_playlist_summary.text = "%d oyun seçildi · Sıra kura ile belirlenir" % lobby.series.playlist.size()
	_round_setting.text = "Tur ayarı · Her oyun bir kez" if lobby.series.round_setting == 1 else "Tur ayarı · En az %d tur" % lobby.series.round_setting
	_setup_done.text = "Lobiye dön →"
	_quiz_settings.visible = 4 in lobby.series.playlist
	_bow_settings.visible = 5 in lobby.series.playlist
	for key:int in _extra_triggers:
		_extra_triggers[key].visible=(key+1) in lobby.series.playlist
	_extra_buttons[6].text="Vampir sayısı · %d" % (2 if lobby.series.two_vampires else 1)
	_extra_buttons[7].text="Başlangıç eli · %d kart" % (5 if lobby.series.short_hand else 7)
	_team_button.text = "Yay Meydanı · Takımlı (4 kişi)" if lobby.series.team_archery else "Yay Meydanı · Bireysel"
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
		(game.get_node("Subtitle") as Label).text = "✓  Seçildi" if selected else "+  Seç"
		game.accessibility_name = "%s · %s" % [GAME_NAMES[index], (game.get_node("Subtitle") as Label).text]

func _describe_playlist() -> String:
	var names: PackedStringArray = []
	for id: int in lobby.series.playlist:
		names.append(PartySeries.GAME_NAMES[id - 1])
	return "Başlatmak için en az bir oyun ekle." if names.is_empty() else " · ".join(names)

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

