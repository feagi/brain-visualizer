extends GdUnitTestSuite
## The size of the interface that BV picks for a screen.
const SIZES: Array[float] = [0.75, 1.0, 1.25, 1.5, 2.0, 3.0]


func test_picks_only_offered_sizes(fuzzer_system := Fuzzers.rangef(0.5, 5.0), fuzzer_room := Fuzzers.rangef(0.5, 1.0), fuzzer_iterations := 300) -> void:
	assert_array(SIZES).contains([InterfaceScale.automatic(fuzzer_system.next_value(), fuzzer_room.next_value(), randf() < 0.5, SIZES)])


func test_a_sharper_screen_never_gets_smaller_text(fuzzer_system := Fuzzers.rangef(1.0, 3.0), fuzzer_more := Fuzzers.rangef(0.0, 1.0), fuzzer_iterations := 200) -> void:
	var low: float = fuzzer_system.next_value()
	assert_float(InterfaceScale.automatic(low + fuzzer_more.next_value(), 1.0, false, SIZES)).is_greater_equal(InterfaceScale.automatic(low, 1.0, false, SIZES))


## Dragging the edge of the window back and forth by a little must not flip the size each time.
func test_no_flicker_at_the_border(fuzzer_width := Fuzzers.rangei(700, 2600), fuzzer_iterations := 150) -> void:
	var w: float = fuzzer_width.next_value()
	for web: bool in [false, true]:
		var now := InterfaceScale.room_factor(Vector2(w, 900), 1.0, web)
		var flips := 0
		for i in 10:
			var next := InterfaceScale.room_factor(Vector2(w + (3 if i % 2 else -3), 900), 1.0, web, now)
			flips += int(next != now)
			now = next
		assert_int(flips).is_less_equal(1)
