extends RefCounted
class_name UI_BrainMonitor_SceneStyle
## The look of the 3D scene in one place: neutral grays, a teal edge for inputs, a violet
## edge for outputs, white for what is selected, and bright red for firing. Lines are light gray, and red when they inhibit.

const SKY_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/SceneSky.gdshader")
const FLOOR_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/SceneFloor.gdshader")
const FIRING_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/NeuronFiring.gdshader")
const CIRCUIT_WALL_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/CircuitWall.gdshader")
const CIRCUIT_SHADOW_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/CircuitShadow.gdshader")
const CIRCUIT_INSIDE_SOLID_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/CircuitInsideSolid.gdshader")
const CIRCUIT_INSIDE_DEEP_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/CircuitInsideDeep.gdshader")
const PLATE_EDGE_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/PlateEdge.gdshader")

## An area at rest.
const AREA_COLOR := Color(0.56, 0.56, 0.56)
const AREA_EDGE_COLOR := Color(0.70, 0.70, 0.70)
const HOVER_EDGE_COLOR := Color(0.93, 0.93, 0.93)
const SELECTED_EDGE_COLOR := Color(1.0, 1.0, 1.0)
## Outline of an area while it is firing.
const FIRING_EDGE_COLOR := Color(1.0, 0.47, 0.34, 0.95)

const BASE_COLOR := Color(0.40, 0.40, 0.40)
const PLATE_COLOR := Color(0.47, 0.47, 0.47)
## The front edge of the floor that inputs or outputs stand on.
const INPUT_COLOR := Color(0.30, 0.66, 0.63)
const OUTPUT_COLOR := Color(0.62, 0.52, 0.84)
const COUNT_LABEL_COLOR := Color(0.80, 0.80, 0.80)
## The input and output counts under a circuit's name.
const INPUT_TEXT_COLOR := Color(0.55, 0.84, 0.81)
const OUTPUT_TEXT_COLOR := Color(0.78, 0.71, 0.96)

## A longer lens than Godot's 75 degrees, so boxes far from the middle of the view are not stretched.
const CAMERA_FOV: float = 40.0

## Depth of the colored edge of an input or output floor.
const PLATE_EDGE: float = 0.4
const PLATE_LIP: float = 0.22

## Gap between the lowest thing in the scene and the floor.
const FLOOR_DROP: float = 14.0
const FLOOR_MIN_RADIUS: float = 400.0


static func make_environment() -> Environment:
	var sky_material := ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.7, 0.7)
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	return environment


## The key light: from above, over the viewer's left shoulder in the front view. Areas are shaded in their own shader to match.
static func make_light() -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = "SceneKeyLight"
	light.light_energy = 0.85
	light.light_specular = 0.0
	light.shadow_enabled = false
	light.look_at_from_position(Vector3(-0.3, 0.85, 0.55), Vector3.ZERO, Vector3.UP)
	return light


static func make_floor() -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = FLOOR_SHADER
	material.render_priority = -100
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.name = "SceneFloor"
	floor_mesh.mesh = plane
	floor_mesh.material_override = material
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return floor_mesh


## Puts the floor under [param bounds], wide enough to run well past it.
static func fit_floor(floor_mesh: MeshInstance3D, bounds: AABB) -> void:
	var center: Vector3 = bounds.get_center()
	var radius: float = maxf(FLOOR_MIN_RADIUS, maxf(bounds.size.x, bounds.size.z) * 0.9)
	floor_mesh.position = Vector3(center.x, bounds.position.y - FLOOR_DROP, center.z)
	floor_mesh.scale = Vector3(radius * 2.5, 1.0, radius * 2.5)
	var material := floor_mesh.material_override as ShaderMaterial
	material.set_shader_parameter("center_xz", Vector2(center.x, center.z))
	material.set_shader_parameter("fade_radius", radius)


## Lit, opaque material for plates and bases.
static func make_solid_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color, 1.0)
	material.roughness = 1.0
	material.metallic_specular = 0.0
	return material


## A floor for inputs or outputs: gray with a hint of its edge's color.
static func make_plate_material(color: Color) -> StandardMaterial3D:
	return make_solid_material(PLATE_COLOR.lerp(color, 0.22))


## The colored front edge of a floor for inputs or outputs, with small chevrons behind it: into the circuit for inputs,
## toward the viewer for outputs. [param size] is the floor's, whose middle is the origin.
static func make_plate_edge(size: Vector3, color: Color, is_input: bool) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := size * 0.5
	var band: float = minf(PLATE_EDGE, size.z * 0.2)
	# A lip: its front, then its top. Each corner: right, risen, moved back.
	for face: Array in [[0.8, [[0, 0, 0], [1, 0, 0], [1, 1, 0], [0, 0, 0], [1, 1, 0], [0, 1, 0]]], [1.0, [[0, 1, 0], [1, 1, 0], [1, 1, 1], [0, 1, 0], [1, 1, 1], [0, 1, 1]]]]:
		for corner: Array in face[1]:
			tool.set_color(Color(face[0], 1.0, 1.0))
			tool.set_uv(Vector2(corner[2], corner[1]))
			tool.add_vertex(Vector3(half.x * (2 * corner[0] - 1), half.y + PLATE_LIP * corner[1], half.z + 0.03 - band * corner[2]))
	tool.set_color(Color.WHITE)
	tool.set_uv(Vector2.ZERO)
	var lift: float = 0.04
	var room: float = minf(1.3, size.z * 0.25)
	for i in clampi(int(size.x / (room * 1.6)), 1, 3):
		var at := Vector3(-half.x + room * (0.9 + 1.3 * i), half.y + lift, half.z - band - room * 0.75)
		var point := Vector3(0.0, 0.0, (-0.5 if is_input else 0.5) * room * 0.8)
		var thick := Vector3(0.0, 0.0, point.z * -0.45)
		for wing: Vector3 in [Vector3(room * 0.42, 0.0, 0.0), Vector3(room * -0.42, 0.0, 0.0)]:
			var bend: Vector3 = point * -0.5
			for corner: Vector3 in [point * 0.5, bend + wing, bend + wing + thick, point * 0.5, bend + wing + thick, point * 0.5 + thick]:
				tool.add_vertex(at + corner)
	var material := ShaderMaterial.new()
	material.shader = PLATE_EDGE_SHADER
	material.set_shader_parameter("color", color)
	material.set_shader_parameter("max_depth", size.z * 0.3)
	var edge := MeshInstance3D.new()
	edge.name = "PlateEdge"
	edge.mesh = tool.commit()
	edge.material_override = material
	edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return edge


## Bars along the twelve edges of a box.
static func box_outline(box: AABB) -> Mesh:
	var thick: float = clampf(box.get_longest_axis_size() * 0.006, 0.12, 2.0)
	var tool := SurfaceTool.new()
	var bar := BoxMesh.new()
	for axis in 3:
		var size := Vector3.ONE * thick
		size[axis] += box.size[axis]
		bar.size = size
		for corner in 4:
			var at := box.get_center()
			at[(axis + 1) % 3] += box.size[(axis + 1) % 3] * (0.5 if corner & 1 else -0.5)
			at[(axis + 2) % 3] += box.size[(axis + 2) % 3] * (0.5 if corner & 2 else -0.5)
			tool.append_from(bar, 0, Transform3D(Basis.IDENTITY, at))
	return tool.commit()


static func make_outline_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = SELECTED_EDGE_COLOR
	return material


static func make_circuit_wall_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CIRCUIT_WALL_SHADER
	return material


## [param base_size]: footprint of the base the shadow surrounds. [param reach]: how far it runs past it.
static func make_circuit_shadow_material(base_size: Vector2, reach: float, strength: float = 0.5) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CIRCUIT_SHADOW_SHADER
	material.render_priority = -90 # over the floor, under everything else see-through
	material.set_shader_parameter("half_size", base_size * 0.5)
	material.set_shader_parameter("reach", reach)
	material.set_shader_parameter("strength", strength)
	return material


static var _area_box: Mesh = null
static var _deep_area_box: ArrayMesh = null

## The unit box of an area. For a [param deep], see-through one the far walls come first in the mesh, turned inwards, so
## the near faces are always painted over them. UV.x is 1 on the near faces.
static func area_box(deep: bool) -> Mesh:
	if _area_box == null:
		_area_box = BoxMesh.new()
		var arrays := (_area_box as BoxMesh).get_mesh_arrays()
		var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var near := PackedInt32Array(arrays[Mesh.ARRAY_INDEX])
		var far := near.duplicate()
		far.reverse()
		for i in near.size():
			near[i] += count
		var uvs := PackedVector2Array()
		uvs.resize(count * 2)
		for i in count:
			uvs[count + i] = Vector2.RIGHT
		var both := []
		both.resize(Mesh.ARRAY_MAX)
		both[Mesh.ARRAY_VERTEX] = arrays[Mesh.ARRAY_VERTEX] + arrays[Mesh.ARRAY_VERTEX]
		both[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL] + arrays[Mesh.ARRAY_NORMAL]
		both[Mesh.ARRAY_TEX_UV] = uvs
		both[Mesh.ARRAY_INDEX] = far + near
		_deep_area_box = ArrayMesh.new()
		_deep_area_box.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, both)
	return _deep_area_box if deep else _area_box


## For all the areas inside a circuit. [param deep]: see-through, for areas more than one neuron deep.
static func make_circuit_inside_material(deep: bool) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = CIRCUIT_INSIDE_DEEP_SHADER if deep else CIRCUIT_INSIDE_SOLID_SHADER
	material.set_shader_parameter("area_color", AREA_COLOR)
	material.set_shader_parameter("edge_color", Color(AREA_EDGE_COLOR, 0.6))
	material.set_shader_parameter("firing_edge_color", FIRING_EDGE_COLOR)
	return material


static func make_firing_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FIRING_SHADER
	return material


const GROUND_LAYER: int = 20 ## What others stand on. A camera below it does not draw it, or it would see nothing else


static func put_on_ground_layer(part: GeometryInstance3D) -> void:
	part.layers = 1 << (GROUND_LAYER - 1)
	for child in part.get_children():
		if child is GeometryInstance3D:
			put_on_ground_layer(child)
