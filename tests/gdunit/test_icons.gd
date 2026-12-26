extends GdUnitTestSuite
## No icon has color, only the switch that is on. Every kind of input and output has its own icon.
const FOLDERS: Array[String] = ["CorticalAreaIcons/knowns", "CorticalAreaIcons/unknowns", "ButtonIcons", "NotificationIcons", "MorphologyIcons"]
const BASE := "res://BrainVisualizer/UI/GenericResources/"
const INPUTS := "iinf ipro ishk ibat isvm ifrc iagp idgp imis iten icnt iimg idpt iseg isvi irim isim icpo iaud imid"
const OUTPUTS := "omot opse omus ogaz omis oten ocnt oseg oimg opos oifs optr oang oaud omid"
## Old pictures that nothing shows any more. They go with the cleanup.
const UNUSED := "iacc ibci igyr ihear iid ilidar ipres isvp oagp odgp oled opoint ovout primary_vision vision_enhancements carbon top_bar_tutorials setting custom-input custom-output"


## How far the most colorful solid pixel is from grey, 0 to 1.
func _color_in(picture: Texture2D) -> float:
	var image := picture.get_image()
	if image.is_compressed():
		image.decompress()
	image.resize(32, 32, Image.INTERPOLATE_BILINEAR)
	var most := 0.0
	for y in 32:
		for x in 32:
			var c := image.get_pixel(x, y)
			if c.a > 0.5:
				most = maxf(most, maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)))
	return most


func test_no_icon_has_color() -> void:
	var colored: Array[String] = []
	var seen := 0
	for folder in FOLDERS:
		for file in ResourceLoader.list_directory(BASE + folder):
			var stem := file.get_basename()
			if not file.ends_with(".png") or stem in UNUSED.split(" ") or "toggle" in stem or "switch" in stem:
				continue
			seen += 1
			if _color_in(load(BASE + folder + "/" + file)) > 0.12:
				colored.append(folder + "/" + file)
	assert_int(seen).is_greater(60)
	assert_array(colored).is_empty()


func test_every_kind_has_its_own_icon() -> void:
	var paths := {}
	for kind in (INPUTS + " " + OUTPUTS).split(" "):
		var path := UIManager.get_icon_texture_by_ID(kind).resource_path
		assert_str(path).override_failure_message("%s has no icon" % kind).ends_with("/%s.png" % kind)
		paths[path] = kind
	assert_int(paths.size()).is_equal(35)


## Whatever FEAGI sends as an ID, an area gets some picture and BV goes on.
func test_any_id_gives_a_picture(fuzzer_id := Fuzzers.rand_str(1, 24), fuzzer_iterations := 200) -> void:
	assert_object(UIManager.get_icon_texture_by_ID(fuzzer_id.next_value(), randf() < 0.5)).is_not_null()


func test_real_id_gives_the_icon_of_its_kind() -> void:
	var id := Marshalls.raw_to_base64("iimg".to_ascii_buffer() + PackedByteArray([9, 0, 1, 0]))
	assert_str(UIManager.get_icon_texture_by_ID(id).resource_path).ends_with("/iimg.png")
