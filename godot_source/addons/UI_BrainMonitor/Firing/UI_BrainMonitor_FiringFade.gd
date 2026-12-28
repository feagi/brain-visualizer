extends MultiMeshInstance3D
class_name UI_BrainMonitor_FiringFade
## Lets many neurons that stop firing at once go dark slowly. A large area that turns from red to its light grey in one
## frame is a flash, and flashes can cause seizures.

const FADE_SEC: float = 0.7
const FADE_FROM_COUNT: int = 64 ## Fewer neurons than this that stop together just go out
const FADE_FROM_SHARE: float = 0.15 ## and so does a smaller share of what is lit

var is_running: bool:
	get: return _left > 0.0

var _left: float = 0.0
var _set_strength: Callable ## Gets how much of the red is left, 1 to 0


## [param voxels] is an empty mesh like the one that shows the firing.
func _init(voxels: MultiMesh, material: Material, set_strength: Callable) -> void:
	name = "FiringFade"
	multimesh = voxels
	material_override = material
	_set_strength = set_strength
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6) # never culled, and spares Godot measuring every voxel


## True when so many of [param before] neurons went out at once that it would be seen as a flash.
static func is_flash(before: int, now: int) -> bool:
	return before - now >= maxi(FADE_FROM_COUNT, int(before * FADE_FROM_SHARE))


## Fades out what [param voxels] shows. Gives back a mesh to write to in its place.
func start(voxels: MultiMesh) -> MultiMesh:
	var free := multimesh
	multimesh = voxels
	_left = FADE_SEC
	_set_strength.call(1.0)
	visible = true
	return free


func advance(delta: float) -> void:
	if _left <= 0.0:
		return
	_left -= minf(delta, 0.05) # a slow frame must not skip it
	_set_strength.call(smoothstep(0.0, FADE_SEC, _left))
	visible = _left > 0.0


func stop() -> void:
	_left = 0.0
	visible = false
