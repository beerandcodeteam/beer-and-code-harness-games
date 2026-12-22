extends GameTest


func test_numbers() -> void:
	check_eq(2 + 2, 4)
	check_near(0.1 + 0.2, 0.3)


func test_expected_error_does_not_fail() -> void:
	expect_error("on purpose")
	push_error("on purpose")
	check(true)
