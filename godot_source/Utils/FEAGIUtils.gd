extends Object
class_name FEAGIUtils
## A set of functions that are useful around the program. Treat this class as static
#TODO split up to better utils

## Converts untyped array to int array
static func arr_to_int_arr(arr: Array) -> Array[int]:
	var out: Array[int] = []
	out.assign(arr)
	return out

## Converts untyped array to flloat array
static func arr_to_float_arr(arr: Array) -> Array[float]:
	var out: Array[float] = []
	out.assign(arr)
	return out

static func untyped_array_to_quaternion(input: Array) -> Quaternion:
	# Ensure array has at least 4 elements
	if input.size() < 4:
		push_warning("FEAGIUtils: Array too short for Quaternion conversion (size: %d), using identity" % input.size())
		return Quaternion.IDENTITY
	
	# Safely convert each element, defaulting to identity quaternion values if null/invalid
	var x = 0.0
	var y = 0.0
	var z = 0.0  
	var w = 1.0
	
	if input[0] != null:
		x = float(input[0])
	if input[1] != null:
		y = float(input[1])
	if input[2] != null:
		z = float(input[2])
	if input[3] != null:
		w = float(input[3])
		
	return Quaternion(x, y, z, w)

## Converts a 3 long int array to a Vector3i
static func int_array_to_vector3i(input: Array[int]) -> Vector3i:
	return Vector3i(int(input[0]), int(input[1]), int(input[2]))

static func untyped_array_to_vector3(input: Array) -> Vector3:
	# Ensure array has at least 3 elements
	if input.size() < 3:
		push_warning("FEAGIUtils: Array too short for Vector3 conversion (size: %d), using defaults" % input.size())
		return Vector3.ZERO
	
	# Safely convert each element, defaulting to 0 if null/invalid
	var x = 0.0
	var y = 0.0  
	var z = 0.0
	
	if input[0] != null:
		x = float(input[0])
	if input[1] != null:
		y = float(input[1])
	if input[2] != null:
		z = float(input[2])
		
	return Vector3(x, y, z)
	
## Converts a 2 long int array to a Vector2i
static func int_array_to_vector2i(input: Array[int]) -> Vector2i:
	return Vector2i(int(input[0]), int(input[1]))

## Converts a 3 long untyped array to a Vector3i
static func array_to_vector3i(input: Array[Variant]) -> Vector3i:
	# Ensure array has at least 3 elements
	if input.size() < 3:
		push_warning("FEAGIUtils: Array too short for Vector3i conversion (size: %d), using zero" % input.size())
		return Vector3i.ZERO
	
	# Safely convert each element, defaulting to 0 if null/invalid
	var x = 0
	var y = 0
	var z = 0
	
	if input[0] != null:
		x = int(input[0])
	if input[1] != null:
		y = int(input[1])
	if input[2] != null:
		z = int(input[2])
		
	return Vector3i(x, y, z)

## Converts a 2 long untyped array to a Vector2i
static func array_to_vector2i(input: Array) -> Vector2i:
	# Ensure array has at least 2 elements
	if input.size() < 2:
		push_warning("FEAGIUtils: Array too short for Vector2i conversion (size: %d), using zero" % input.size())
		return Vector2i.ZERO
	
	# Safely convert each element, defaulting to 0 if null/invalid
	var x = 0
	var y = 0
	
	if input[0] != null:
		x = int(input[0])
	if input[1] != null:
		y = int(input[1])
		
	return Vector2i(x, y)

## Converts an array of 3 long int arrays to an array of Vector3i
static func array_of_arrays_to_vector3i_array(input: Array) -> Array[Vector3i]:
	var output: Array[Vector3i] = []
	for sub_array in input:
		output.append(array_to_vector3i(sub_array))
	return output

## Converts an array of 2 long int arrays to an array of Vector3i
static func array_of_arrays_to_vector2i_array(input: Array) -> Array[Vector2i]:
	var output: Array[Vector2i] = []
	for sub_array in input:
		output.append(array_to_vector2i(sub_array))
	return output

static func quaternion_to_array(input: Quaternion) -> Array[float]:
	var output: Array[float] = [input.x, input.y, input.z, input.w]
	return output

## Converts a Vector3i to a 3 long int array
static func vector3i_to_array(input: Vector3i) -> Array[int]:
	var output: Array[int] = [input.x, input.y, input.z]
	return output

## Converts a Vector3 to a 3 long float array
static func vector3_to_array(input: Vector3) -> Array[float]:
	var output: Array[float] = [input.x, input.y, input.z]
	return output

## Converts a Vector2i to a 2 long int array
static func vector2i_to_array(input: Vector2i) -> Array[int]:
	var output: Array[int] = [input.x, input.y]
	return output

static func vector3i_array_to_array_of_arrays(input: Array[Vector3i]) -> Array[Array]:
	var output: Array[Array] = []
	for v in input:
		output.append(vector3i_to_array(v))
	return output

static func vector2i_array_to_array_of_arrays(input: Array[Vector2i]) -> Array[Array]:
	var output: Array[Array] = []
	for v in input:
		output.append(vector2i_to_array(v))
	return output


## JSON library of godot does funny things, use this instead
static func vector3i_to_string(input: Vector3i) -> String:
	return "[%d,%d,%d]" % vector3i_to_array(input)

## JSON library of godot does funny things, use this instead
static func vector2i_to_string(input: Vector2i) -> String:
	return "[%d,%d,%d]" % vector2i_to_array(input)

## Format array as JSON with each top-level element on one line. Used for raw connectivity rule display.
static func array_to_json_one_element_per_line(arr: Array) -> String:
	if arr.is_empty():
		return "[]"
	var parts: Array[String] = []
	parts.append("[")
	for i in arr.size():
		var elem_str: String = JSON.stringify(arr[i])
		var suffix: String = "," if i < arr.size() - 1 else ""
		parts.append("  " + elem_str + suffix)
	parts.append("]")
	return "\n".join(parts)

# This is the best name
static func array_of_PatternVector3Pairs_to_array_of_array_of_array_of_array_of_elements(input: Array[PatternVector3Pairs]) -> Array[Array]:
	var output: Array[Array] = []
	for pattern_pair in input:
		output.append(pattern_pair.to_array_of_arrays())
	return output

## Keeps input within defined bounds (floats)
static func bounds(input: float, lower: float, upper: float) -> float:
	if input < lower:
		return lower
	if input > upper:
		return upper
	return input

## Keeps input within defined bounds (for ints)
static func bounds_int(input: int, lower: int, upper: int) -> int:
	if input < lower:
		return lower
	if input > upper:
		return upper
	return input

## Limits text length to a certain length, if too long, cuts off end and replaces with '...'
static func limit_text_length(input: String, limit: int) -> String:
	if input.length() > (limit - 3):
		input = input.left(limit - 3) + "..."
	return input

## returns an array of elements that are in both input arrays
static func find_union(array_1: Array, array_2: Array) -> Array:
	var output: Array = []
	for e1 in array_1:
		if e1 in array_2:
			output.append(e1)
	return output

## returns an array of elements within "is_missing" that is missing from "is_missing_from"
static func find_missing_elements(is_missing: Array, is_missing_from: Array) -> Array:
	var output: Array = []
	for e in is_missing:
		if e not in is_missing_from:
			output.append(e)
	return output

## Combines 2 arrays without repeating elements
static func find_total_non_repeating(array_1: Array, array_2: Array) -> Array:
	var output: Array = array_1.duplicate()
	for e2 in array_2:
		if !(e2 in output):
			output.append(e2)
	return output

## why is this so dumb
static func untyped_array_to_int_array(input: Array) -> Array[int]:
	var output: Array[int] = []
	for i in input:
		output.append(int(i))
	return output

## bool type to 'true" or 'false'
static func bool_2_string(input: bool) -> StringName:
	if input:
		return &"true"
	else:
		return &"false"

## string type to bool
static func string_2_bool(input: String) -> bool:
	if input == "true":
		return true
	return false

## check if substring is in any element of a PackedStringArray
static func is_substring_in_array(arr: PackedStringArray, searching: String) -> bool:
	for element in arr:
		if element.contains(searching):
			return true
	return false

## The bytes of a cortical or agent ID. FEAGI writes IDs in standard base64 (+ /) or in the URL safe
## form (- _), and Godot reads only the first
static func id_to_bytes(id: String) -> PackedByteArray:
	return Marshalls.base64_to_raw(id.strip_edges().replace("-", "+").replace("_", "/"))

## Decode agent_name from base64 agent_id (48-byte AgentDescriptor format).
## Format: instance_id(4) + manufacturer(20) + agent_name(20) + version(4).
## Returns empty string if decode fails or agent_name is invalid.
static func decode_agent_name_from_id(agent_id: String) -> String:
	var id_str := str(agent_id).strip_edges()
	if id_str.is_empty():
		return ""
	var raw: PackedByteArray
	raw = id_to_bytes(id_str)
	const AGENT_DESC_SIZE: int = 48
	if raw.size() == 0:
		return ""
	const AGENT_NAME_OFFSET: int = 4 + 20
	const AGENT_NAME_LEN: int = 20
	if raw.size() != AGENT_DESC_SIZE:
		return ""
	var name_bytes: PackedByteArray = raw.slice(AGENT_NAME_OFFSET, AGENT_NAME_OFFSET + AGENT_NAME_LEN)
	var name := name_bytes.get_string_from_ascii().replace(char(0), "").strip_edges()
	if name.is_empty():
		return ""
	for c in name:
		var code := ord(c)
		if code < 32 or code >= 128:
			return ""
	return name

## What a robot that connected without a name is shown as
const UNNAMED_ROBOT: String = "Unnamed robot"

## Resolve display name for an agent. Never returns base64 - uses the decoded name, or "Unnamed robot".
static func resolve_agent_display_name(agent_name: Variant, agent_id: Variant) -> String:
	var name_str := str(agent_name).strip_edges()
	var id_str := str(agent_id).strip_edges()
	if name_str != "" and name_str != id_str and not _looks_like_base64(name_str):
		return name_str
	var decoded := decode_agent_name_from_id(id_str)
	if decoded != "":
		return decoded
	return UNNAMED_ROBOT

static func _looks_like_base64(s: String) -> bool:
	if s.length() < 20:
		return false
	for c in s:
		var code := ord(c)
		var is_alnum := (code >= 48 and code <= 57) or (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		# "-" and "_" count only at the length of an agent ID, as long names hold them too
		var is_url_safe := s.length() == 64 and (c == "-" or c == "_")
		if not (is_alnum or is_url_safe or c == "+" or c == "/" or c == "="):
			return false
	return true

## Returns the joint/limb name as-is. Full display text must come from backend (display_name or custom_name).
static func expand_joint_to_limb_description(joint_name: String) -> String:
	return str(joint_name).strip_edges()

## Reads genome / regions_members `description` as plain text. Null or missing is empty.
static func brain_region_description_from_json(dict: Dictionary) -> StringName:
	if not dict.has("description"):
		return &""
	var raw: Variant = dict["description"]
	if raw == null:
		return &""
	return StringName(str(raw))


## Tooltip body for a region description. Empty after trim means do not show a tooltip.
static func brain_region_description_tooltip_text(description: StringName) -> String:
	return String(description).strip_edges()


## Region-description side-caret layout. Top-bar tooltips keep their own shorter defaults.
const REGION_DESCRIPTION_TOOLTIP_MAX_LINES: int = 12
const REGION_DESCRIPTION_TOOLTIP_WRAP_WIDTH_PX: float = 480.0


static func region_description_tooltip_max_lines() -> int:
	return REGION_DESCRIPTION_TOOLTIP_MAX_LINES


static func region_description_tooltip_wrap_width_px() -> float:
	return REGION_DESCRIPTION_TOOLTIP_WRAP_WIDTH_PX


## True when this Brain Monitor should synthesize hover each frame (region description, plate hover).
## Root stays active while tabs exist; it only yields when a tab viewport currently has the cursor.
static func should_synthesize_brain_monitor_hover(
	is_root_bm: bool,
	tab_viewport_has_mouse: bool,
	mouse_hovering_viewport: bool,
	mouse_in_subviewport: bool
) -> bool:
	if not mouse_in_subviewport:
		return false
	if is_root_bm:
		return not tab_viewport_has_mouse
	return true


## Gap from title baseline to description, in title font heights. Not camera distance.
const REGION_DESCRIPTION_GAP_FONT_HEIGHTS: float = 1.0


## Label3D pixel offset for a left-justified description under a center-aligned title.
## Gap is [constant REGION_DESCRIPTION_GAP_FONT_HEIGHTS] times [param font_height_px].
## [param title_pixel_size] / [param description_pixel_size] keeps that gap in title-font units
## when the two labels use different pixel_size values.
static func region_title_description_pixel_offset(
	title_size_px: Vector2,
	font_height_px: float,
	title_pixel_size: float,
	description_pixel_size: float
) -> Vector2:
	var px_scale: float = title_pixel_size / description_pixel_size
	return Vector2(
		-title_size_px.x * 0.5 * px_scale,
		-(title_size_px.y * 0.5 + font_height_px * REGION_DESCRIPTION_GAP_FONT_HEIGHTS) * px_scale
	)


## Axis-aligned bounds of projected 2D points. Empty input is an empty rect.
static func axis_aligned_rect_from_points(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var min_p: Vector2 = points[0]
	var max_p: Vector2 = points[0]
	for i in range(1, points.size()):
		var p: Vector2 = points[i]
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	return Rect2(min_p, max_p - min_p)


## Visible glyph box for a fixed-size Label3D, in label-local units.
## [param text_size_px] is [method Font.get_string_size]. [param outline_px] is [member Label3D.outline_size].
## Billboard [method Label3D.get_aabb] is a cube as wide as the line and must not be used for picking.
static func fixed_size_label_glyph_mesh_xy(text_size_px: Vector2, pixel_size: float, outline_px: float) -> Vector2:
	if pixel_size <= 0.0 or text_size_px.x <= 0.0 or text_size_px.y <= 0.0:
		return Vector2.ZERO
	var ink: float = maxf(outline_px, 0.0) * 2.0
	return (text_size_px + Vector2(ink, ink)) * pixel_size


## Godot FLAG_FIXED_SIZE scales a billboard by camera-space depth. Corners are camera-facing.
static func fixed_size_billboard_world_corners(
	origin: Vector3,
	mesh_size_xy: Vector2,
	camera_depth: float,
	camera_right: Vector3,
	camera_up: Vector3
) -> PackedVector3Array:
	var depth: float = maxf(absf(camera_depth), 0.001)
	var hx: float = mesh_size_xy.x * 0.5 * depth
	var hy: float = mesh_size_xy.y * 0.5 * depth
	var corners := PackedVector3Array()
	corners.append(origin - (camera_right * hx) - (camera_up * hy))
	corners.append(origin + (camera_right * hx) - (camera_up * hy))
	corners.append(origin + (camera_right * hx) + (camera_up * hy))
	corners.append(origin - (camera_right * hx) + (camera_up * hy))
	return corners


## Screen-space hit rect from projected billboard corners. Empty points stay empty.
static func screen_rect_from_projected_corners(points: PackedVector2Array, pad_px: float) -> Rect2:
	var rect: Rect2 = axis_aligned_rect_from_points(points)
	if rect.size == Vector2.ZERO:
		return Rect2()
	return rect.grow(pad_px)


## Maps a rect from SubViewport pixels into the container's window-space rect.
static func scale_rect_into_container(local_rect: Rect2, source_size: Vector2, container_rect: Rect2) -> Rect2:
	if source_size.x <= 0.0 or source_size.y <= 0.0:
		return Rect2()
	var scale: Vector2 = container_rect.size / source_size
	if scale.x <= 0.0 or scale.y <= 0.0:
		return Rect2()
	return Rect2(container_rect.position + (local_rect.position * scale), local_rect.size * scale)


## Maps a Brain Monitor overlay rect into root-window space for the 2D tooltip canvas.
static func subviewport_rect_to_window_rect(
	container: SubViewportContainer,
	subviewport: SubViewport,
	local_rect: Rect2
) -> Rect2:
	if container == null or subviewport == null:
		return Rect2()
	return scale_rect_into_container(local_rect, Vector2(subviewport.size), container.get_global_rect())


## Turn StringName Array into CSV string
static func string_name_array_to_CSV(arr: Array[StringName]) -> StringName:
	var output: String = ""
	var length: int = len(arr)
	if length == 0:
		return output
	for i in (length - 1):
		output = output + arr[i] + ", "
	output = output + arr[length - 1]
	return output

## True when an open region tab still belongs to the genome now in cache.
## Empty IDs are stale. Missing IDs are leftover from a previous genome load.
static func region_tab_matches_loaded_genome(region_id: StringName, available_region_ids: Dictionary) -> bool:
	if region_id == &"":
		return false
	return available_region_ids.has(region_id)


## Region IDs among open tabs that are not in the newly loaded genome.
static func region_ids_missing_from_genome(open_region_ids: Array[StringName], available_region_ids: Dictionary) -> Array[StringName]:
	var missing: Array[StringName] = []
	for region_id in open_region_ids:
		if not region_tab_matches_loaded_genome(region_id, available_region_ids):
			missing.append(region_id)
	return missing


## Close the split pane when a genome replace left no Brain Monitor region tabs.
static func should_close_split_after_stale_region_tabs(remaining_secondary_tab_count: int) -> bool:
	return remaining_secondary_tab_count <= 0


## Cortical unit (group) index packed as little-endian u16 in bytes 6-7 of an 8-byte IO cortical ID.
static func io_cortical_unit_index_from_id_bytes(raw_id: PackedByteArray) -> int:
	if raw_id.size() != 8:
		return -1
	return int(raw_id[6]) | (int(raw_id[7]) << 8)

## Cortical sub-unit index packed in flag bits 4-7 of bytes 4-5 of an 8-byte IO cortical ID.
static func io_cortical_sub_unit_index_from_id_bytes(raw_id: PackedByteArray) -> int:
	if raw_id.size() != 8:
		return -1
	var flags: int = int(raw_id[4]) | (int(raw_id[5]) << 8)
	return (flags >> 4) & 0xF
