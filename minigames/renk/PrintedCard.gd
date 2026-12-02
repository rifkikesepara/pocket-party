extends Control

const INK := Color("#152444")
const PAPER := Color("#fff4d7")
const LIGHT := [Color("#ff664f"),Color("#ffd046"),Color("#45dc9a"),Color("#489fff")]
const DEEP := [Color("#ab2042"),Color("#ca6919"),Color("#08765f"),Color("#2848ad")]
const MARK := preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
const SMALL := preload("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
var card := -1
var chosen := false
var playable := true
var reduced := false
var lift := 0.0
var foil := 0.0
var lean := 0.0
var movement: Tween
var plates: Dictionary = {}

func _ready() -> void:
	mouse_filter=MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)

func pose(active:bool, angle:float, instant:=false) -> void:
	chosen=active
	if movement and movement.is_valid():
		movement.kill()
	var height:=14.0 if active else 0.0
	if instant or reduced:
		lift=height
		lean=angle
		foil=0
		queue_redraw()
		return
	movement=create_tween()
	movement.set_parallel()
	movement.tween_method(_lift,lift,height,0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	movement.tween_method(_lean,lean,angle,0.2)
	if active:
		movement.tween_method(_shine,0.0,1.0,0.44)

func _lift(v:float) -> void:
	lift=v
	queue_redraw()

func _lean(v:float) -> void:
	lean=v
	queue_redraw()

func _shine(v:float) -> void:
	foil=v
	queue_redraw()

func _plate(rect:Rect2, tint:Color, radius:int) -> void:
	var key:=Vector2i(tint.to_rgba32(),radius)
	var style:=plates.get(key) as StyleBoxFlat
	if style==null:
		style=StyleBoxFlat.new()
		style.bg_color=tint
		style.set_corner_radius_all(radius)
		plates[key]=style
	draw_style_box(style,rect)

func _word(value:String, at:Vector2, font:Font, points:int, tint:Color) -> void:
	var width:=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	draw_string(font,at-Vector2(width/2,0),value,HORIZONTAL_ALIGNMENT_LEFT,-1,points,tint)

func _suit_symbol(suit:int, at:Vector2, radius:float, tint:Color) -> void:
	match suit:
		0: draw_circle(at,radius,tint,true,-1,true)
		1: draw_colored_polygon(PackedVector2Array([at+Vector2.UP*radius,at+Vector2(1,0.8)*radius,at+Vector2(-1,0.8)*radius]),tint)
		2: draw_colored_polygon(PackedVector2Array([at+Vector2.UP*radius,at+Vector2.RIGHT*radius,at+Vector2.DOWN*radius,at+Vector2.LEFT*radius]),tint)
		3: draw_rect(Rect2(at-Vector2.ONE*radius,Vector2.ONE*radius*2),tint)

func _draw() -> void:
	var factor:=minf(size.x/100.0,size.y/148.0)
	if factor<=0:
		return
	var origin:=size/2-Vector2(0,lift)
	draw_set_transform(origin,lean,Vector2.ONE*factor)
	var rect:=Rect2(-48,-71,96,142)
	_plate(Rect2(-46,-66,96,143),Color(0.02,0.03,0.1,0.48),10)
	if chosen:
		_plate(rect.grow(3),Color("#ffe266"),12)
	_plate(rect,PAPER,10)
	var wild:=card>=52
	var back:=card<0
	var suit:=clampi(int(card/13.0),0,3)
	var dark:Color=INK if back or wild else DEEP[suit]
	var bright:Color=Color("#35446a") if back or wild else LIGHT[suit]
	_plate(Rect2(-44,-67,88,134),dark,7)
	# Three diagonal bands run behind the medallion and stop inside the printed border.
	for i in range(3):
		var y:float= -4+i*14
		draw_colored_polygon(PackedVector2Array([Vector2(-44,y+31),Vector2(44,y-33),Vector2(44,y-23),Vector2(-44,y+41)]),bright)
	for x in range(6):
		for y in range(3):
			draw_circle(Vector2(15+x*4,-57+y*4),1.05,PAPER.darkened(0.18),true,-1,true)
	draw_arc(Vector2.ZERO,34,deg_to_rad(110),deg_to_rad(395),66,PAPER,1.4,true)
	draw_circle(Vector2.ZERO,29,dark,true,-1,true)
	if back or wild:
		for i in range(4):
			draw_arc(Vector2.ZERO,26,i*PI/2-1.52,(i+1)*PI/2-1.68,16,LIGHT[i],5,true)
	if back:
		_word("R",Vector2(-7,10),MARK,36,PAPER)
		_word("M",Vector2(8,12),MARK,32,PAPER)
		_word("RENK",Vector2(0,-43),SMALL,12,PAPER)
		_word("MASASI",Vector2(0,55),SMALL,12,PAPER)
	else:
		var rank:=card%13
		var stamp:String=str(rank) if rank<10 else ["Ø","↔","+2"][rank-10]
		if wild:
			stamp="+4" if card==53 else "✦"
		if card==52:
			for i in range(4):
				_suit_symbol(i,Vector2(-9 if i%2==0 else 9,-9 if i<2 else 9),6,LIGHT[i])
		elif rank==10 and not wild:
			draw_arc(Vector2.ZERO,17,0,TAU,44,PAPER,6,true)
			draw_line(Vector2(-12,12),Vector2(12,-12),PAPER,5,true)
		elif rank==11 and not wild:
			for dir:int in [-1,1]:
				var offset:=Vector2(0,-8*dir)
				draw_line(offset-Vector2(15*dir,0),offset+Vector2(12*dir,0),PAPER,5,true)
				draw_colored_polygon(PackedVector2Array([offset+Vector2(19*dir,0),offset+Vector2(8*dir,-7),offset+Vector2(8*dir,7)]),PAPER)
		else:
			_word(stamp,Vector2(0,17),MARK,47 if stamp.length()>1 else 56,PAPER)
		var corner:String=stamp
		if card==52: corner="J"
		elif rank==11 and not wild: corner="R"
		for direction:int in [1,-1]:
			draw_set_transform(origin,lean+(PI if direction<0 else 0.0),Vector2.ONE*factor)
			_word(corner,Vector2(-31,-44),SMALL,22,PAPER)
			_suit_symbol(suit if not wild else 2,Vector2(-31,-36),3,PAPER)
		draw_set_transform(origin,lean,Vector2.ONE*factor)
	if foil>0 and foil<1:
		var y:=lerpf(-54,52,foil)
		draw_line(Vector2(-38,y+9),Vector2(38,y-9),Color(1,1,1,sin(PI*foil)*0.38),3,true)
	if not playable:
		_plate(rect,Color(0.04,0.08,0.15,0.22),10)
