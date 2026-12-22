extends Node2D
## A room, a player and a camera built in code. `good` = false reproduces the usual defects.

@export var good := true


func _ready() -> void:
	var floor_body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	shape.shape.size = Vector2(4000, 40)
	floor_body.add_child(shape)
	floor_body.position = Vector2(0, 220)
	add_child(floor_body)
	for i in 40:
		var mark := ColorRect.new()
		mark.color = Color.DARK_CYAN if i % 2 == 0 else Color.DARK_SLATE_BLUE
		mark.size = Vector2(100, 40)
		mark.position = Vector2(-2000 + i * 100, 200)
		add_child(mark)
	var p := Player2D.new()
	p.name = "Player"
	p.good = good
	p.position = Vector2(0, 170)
	p.add_to_group("player")
	add_child(p)
