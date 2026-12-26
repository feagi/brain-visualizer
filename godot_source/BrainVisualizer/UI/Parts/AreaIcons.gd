extends RefCounted
class_name AreaIcons
## The picture for a kind of area.


const AREA_ICONS: String = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/"


## The icon of an input or output. [param cortical_ID] is an area's ID or the four letters of its kind.
static func get_icon_texture_by_ID(cortical_ID: StringName, fallback_is_input: bool = true) -> Texture2D:
	var kind := String(cortical_ID)
	if kind.length() > 4: # FEAGI's IDs hold the kind in their first four bytes
		kind = Marshalls.base64_to_raw(kind).slice(0, 4).get_string_from_ascii()
	var path := AREA_ICONS + "knowns/%s.png" % kind
	if kind != "" and ResourceLoader.exists(path):
		return load(path)
	return load(AREA_ICONS + ("unknowns/unknown-input.png" if fallback_is_input else "unknowns/unknown-output.png"))
