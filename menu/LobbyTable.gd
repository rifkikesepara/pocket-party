class_name LobbyTable
extends Control

const FONT = preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
const ART = preload("res://menu/PartyMenuArt.gd")
const PAPER = Color("#fff6df")
const INK = Color("#10156c")
var chairs: Array[VBoxContainer] = []
var faces: Array[PartyAvatar] = []
var labels: Array[Label] = []
var photos: Array = [null,null,null,null]
var occupied := 0

func _ready() -> void:
	custom_minimum_size.y = 172
	mouse_filter = MOUSE_FILTER_IGNORE
	for id in range(4):
		var chair := VBoxContainer.new()
		chair.alignment = BoxContainer.ALIGNMENT_CENTER
		chair.add_theme_constant_override("separation", 0)
		add_child(chair)
		chairs.append(chair)
		var face := PartyAvatar.new()
		face.custom_minimum_size = Vector2(44,44)
		face.size_flags_horizontal = SIZE_SHRINK_CENTER
		chair.add_child(face)
		faces.append(face)
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONT)
		label.add_theme_font_size_override("font_size", 19)
		label.add_theme_color_override("font_color", PAPER)
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		chair.add_child(label)
		labels.append(label)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	for id in range(chairs.size()):
		var half := size.x * 0.5
		chairs[id].position = Vector2((id % 2) * half + 8, 5 + floori(id / 2.0) * 80)
		chairs[id].size = Vector2(half - 16, 79)
	queue_redraw()

func set_player(id: int, profile: PartyProfile) -> void:
	var face := faces[id]
	var joined := profile != null and (occupied & (1 << id)) == 0
	if profile != null:
		occupied |= 1 << id
		face.avatar = profile.avatar
	else:
		occupied &= ~(1 << id)
	var photo: Image = profile.photo if profile != null else null
	if photos[id] != photo:
		photos[id] = photo
		face.photo_texture = ImageTexture.create_from_image(photo) if photo != null else null
	face.modulate.a = 1.0 if profile != null else 0.0
	labels[id].text = profile.nickname if profile != null else "Boş koltuk"
	labels[id].modulate.a = 1.0 if profile != null else 0.65
	chairs[id].tooltip_text = labels[id].text + (" · Lobi lideri" if id == 0 else "")
	if joined and not PartyAudio.reduced_motion:
		face.pivot_offset = Vector2(22,22)
		face.scale = Vector2.ONE * 0.78
		face.create_tween().tween_property(face,"scale",Vector2.ONE,0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	queue_redraw()

func _draw() -> void:
	var cloth := StyleBoxFlat.new()
	cloth.bg_color = Color("#192ba7")
	cloth.border_color = Color("#6775da")
	cloth.set_border_width_all(2)
	cloth.set_corner_radius_all(50)
	draw_style_box(cloth,Rect2(Vector2(1,2),size-Vector2(2,4)))
	for id in range(4):
		var c := Vector2(size.x * (0.25 if id % 2 == 0 else 0.75), 32 + floori(id / 2.0) * 80)
		if (occupied & (1 << id)) == 0:
			draw_arc(c,16,0,TAU,32,Color("#8691e5"),1.5,true)
			draw_line(c-Vector2(5,0),c+Vector2(5,0),PAPER,1.5,true)
			draw_line(c-Vector2(0,5),c+Vector2(0,5),PAPER,1.5,true)
		elif id == 0:
			var p := c + Vector2(27,-5)
			draw_colored_polygon(PackedVector2Array([p+Vector2(-8,-4),p+Vector2(-3,-1),p+Vector2(0,-7),p+Vector2(4,-1),p+Vector2(8,-4),p+Vector2(6,4),p+Vector2(-6,4)]),Color("#ffca69"))
