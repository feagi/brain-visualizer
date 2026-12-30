extends GdUnitTestSuite
## Finding an input or output by typing, as in the Add window and in the lists.

func _kind(id: String, name: String) -> Dictionary:
	return {"id": id, "name": name, "is_input": id.begins_with("i"), "metadata": {}}


func _kinds() -> Array[Dictionary]:
	return [_kind("iimg", "Simple Vision"), _kind("isvi", "Segmented Vision"), _kind("iaud", "Audio"), _kind("omot", "Rotary Motor"),
		_kind("opse", "Positional Servo"), _kind("oaud", "Audio Output"), _kind("ipro", "Proximity"), _kind("iinf", "Infrared")]


@warning_ignore("unused_parameter")
func test_everyday_words(typed: String, first: String, test_parameters := [
	["camera", "iimg"], ["CAM", "iimg"], ["microphone", "iaud"], ["wheel", "omot"], ["servo", "opse"], ["speaker", "oaud"],
	["segmented", "isvi"], ["  vision  ", "iimg"], ["ultrasonic", "ipro"], ["ir", "iinf"],
]) -> void:
	var found := IOTypes.best_first(typed, _kinds())
	assert_array(found).is_not_empty()
	assert_str(found[0]["id"]).is_equal(first)


func test_nonsense_finds_nothing() -> void:
	assert_array(IOTypes.best_first("zzqx", _kinds())).is_empty()


func test_nothing_is_listed_twice_or_made_up(fuzzer_typed := Fuzzers.rand_str(1, 6), fuzzer_iterations := 300) -> void:
	var found := IOTypes.best_first(fuzzer_typed.next_value(), _kinds()).map(func(k: Dictionary) -> String: return k["id"])
	var once := {}
	for id: String in found:
		once[id] = true
	assert_int(once.size()).is_equal(found.size())
	assert_int(found.size()).is_less_equal(_kinds().size())


## Typing one more letter never brings up something that was not there before.
func test_typing_on_only_narrows(fuzzer_length := Fuzzers.rangei(1, 6), fuzzer_pick := Fuzzers.rangei(0, 7), fuzzer_iterations := 100) -> void:
	var name: String = _kinds()[fuzzer_pick.next_value()]["name"].get_slice(" ", 0)
	var count: int = mini(fuzzer_length.next_value(), name.length() - 1)
	var short := IOTypes.best_first(name.left(count), _kinds())
	for kind in IOTypes.best_first(name.left(count + 1), _kinds()):
		assert_bool(short.has(kind)).is_true()
