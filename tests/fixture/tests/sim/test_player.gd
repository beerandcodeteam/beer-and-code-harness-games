extends GameTest


func test_runs_right() -> void:
	var level := add_scene("res://scenes/good_2d.tscn")
	await seconds(0.5)
	var player: Player2D = level.get_node("Player")
	var from := player.position.x
	await hold("move_right", 2.0)
	check_between(player.position.x - from, 380.0, 450.0, "distance in 2 s")


func test_jump_is_seen_once() -> void:
	var level := add_scene("res://scenes/good_2d.tscn")
	await seconds(0.5)
	var player: Player2D = level.get_node("Player")
	await tap("jump")
	check(await until(func() -> bool: return player.is_on_floor(), 2.0), "lands")
	await seconds(0.2)
	check(player.is_on_floor(), "does not jump again")


func test_simulated_time_is_cheap() -> void:
	max_sim_seconds = 700
	add_scene("res://scenes/good_2d.tscn")
	await seconds(120)
	check(true)
