extends GameTest


func test_opens_as_the_game() -> void:
	var scene := await open_scene("res://scenes/good_2d.tscn")
	check_eq(get_tree().current_scene, scene)
