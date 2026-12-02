extends Control

var guesses: Dictionary = {}
var correct: int
var show_answer := false
const PALETTE = [Color("#ffc969"),Color("#93edcc"),Color("#dbb7ff"),Color("#ff879f")]

func _draw() -> void:
	var low := correct
	var high := correct
	for guess: int in guesses.values():
		low = mini(low, guess)
		high = maxi(high, guess)
	var span := maxi(1,high-low)
	var left := 14.0
	var width := maxf(1,size.x - left*2)
	var y := size.y - 13.0
	draw_line(Vector2(left,y),Vector2(left+width,y),Color("#adb5ff"),2,true)
	for id: int in guesses:
		var x := left+width*(0.5 if high==low else float(int(guesses[id])-low)/span)
		var mark := Vector2(x, y-8-9*id)
		draw_line(mark,Vector2(x,y),Color(PALETTE[id],0.45),1,true)
		draw_circle(mark,4,PALETTE[id],true,-1,true)
	if show_answer:
		var x := left+width*(0.5 if high==low else float(correct-low)/span)
		draw_line(Vector2(x,3),Vector2(x,y+5),Color.WHITE,2,true)
		draw_colored_polygon(PackedVector2Array([Vector2(x-4,2),Vector2(x+4,2),Vector2(x,8)]),Color.WHITE)
