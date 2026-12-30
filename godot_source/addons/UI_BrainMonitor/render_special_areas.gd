extends Node3D
## Look-check scene for special areas. Not shipped UI.
##   godot --path godot_source res://addons/UI_BrainMonitor/render_special_areas.tscn -- /abs/shots_dir

const Special = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SpecialArea.gd")
const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")

var _camera := Camera3D.new()


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = SceneStyle.make_environment()
	add_child(world)
	_camera.fov = SceneStyle.CAMERA_FOV
	add_child(_camera)
	for symbol in range(1, 12):
		for row in 3:
			var material := Special.make_block_material(symbol)
			material.set_shader_parameter("activity", 1.0 if row == 1 else 0.0)
			Special.set_outline(material, false, row == 2)
			var box := BoxMesh.new()
			_put(box, material, Vector3((symbol - 6) * 4.6, 0.0, row * 6.0 - 6.0), Vector3.ONE * 3.0)
	var column: int = 0
	for memories: int in [1, 12, 90, 400]:
		for lit in 2:
			var material := Special.make_block_material(Special.SYMBOL.MEMORY)
			material.set_shader_parameter("activity", float(lit))
			var size: float = Special.memory_size(memories)
			_put(BoxMesh.new(), material, Vector3(200.0 + column * 9.0, size * 0.5, 0.0), Vector3.ONE * size)
			column += 1
	await _shot("core", Vector3(0, 22, 34), Vector3.ZERO)
	await _shot("memory", Vector3(230, 24, 60), Vector3(230, 2, 0))
	get_tree().quit()


func _put(mesh: Mesh, material: Material, at: Vector3, size: Vector3) -> void:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	node.scale = size
	add_child(node)


func _shot(shot_name: String, from: Vector3, to: Vector3) -> void:
	_camera.look_at_from_position(from, to)
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [OS.get_cmdline_user_args()[0], shot_name])
