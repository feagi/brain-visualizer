extends TextureRect
class_name UIMorphologyImage

#TODO add morphology images
const MORPHOLOGY_ICON_PATH: StringName = &"res://BrainVisualizer/UI/GenericResources/MorphologyIcons/"

var _loaded_morphology: BaseMorphology


## The picture of a connection rule, or null if it has none.
## Asks the loader and not the folder: an exported BV does not list the .png files.
static func picture_of(morphology_name: StringName) -> Texture2D:
	var path: String = String(MORPHOLOGY_ICON_PATH) + String(morphology_name) + ".png"
	return load(path) if ResourceLoader.exists(path) else null

func load_morphology(morphology: BaseMorphology) -> void:
	_loaded_morphology = morphology
	_update_image_with_morphology(_loaded_morphology.name)

func clear_morphology() -> void:
	_loaded_morphology = null
	visible = false

# TODO maybe instead render an empty area? as an option?

## Updates the image of the morphology (if no image, just hides this object)
func _update_image_with_morphology(morphology_name: StringName) -> void:
	var picture: Texture2D = picture_of(morphology_name)
	visible = picture != null
	if picture != null:
		texture = picture
