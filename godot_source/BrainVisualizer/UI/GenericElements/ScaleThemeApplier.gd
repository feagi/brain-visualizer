extends RefCounted
class_name ScaleThemeApplier
## Iterates over UI nodes (including recursively through children), and updates custom elements from theme automatically


const AUTHORED_SIZE := &"size_at_scale_1"
const APPLIED_SIZE := &"size_applied"

var _nodes_to_not_include_or_search: Array[Node] ## when searching and this node is encountered, stop. We may have custom things here instead
var _texture_buttons: Array[TextureButton] = []
var _text_buttons: Array[Button] = []
var _texture_rects: Array[TextureRect] = []
var _line_edits: Array[LineEdit] # applies for [FloatInput], [IntInput], and the other custom input types
var _layout_nodes: Array[Control] = [] ## Labels and containers whose scene gives them a fixed size at scale 1
#var _detailed_container_buttons: Array[DetailedPanelContainerButton] = []

## Call this when all children were added to the tree so the reference arrays can be built
func setup(starting_node: Node, nodes_to_not_include_or_search: Array[Node], current_loaded_theme: Theme) -> void:
	_nodes_to_not_include_or_search = nodes_to_not_include_or_search
	search_for_matching_children(starting_node)
	update_theme_customs(current_loaded_theme)
	BV.UI.theme_changed.connect(update_theme_customs)

## Recursive search to find all supported types and add them to arrays. ONLY call externally if structure changes, as this isnt efficient to keep rerunning
func search_for_matching_children(starting_node: Node) -> void:
	for child: Node in starting_node.get_children():
		#NOTE: When changing this, verify things like the top bar image drop down work as expected
		
		if child in _nodes_to_not_include_or_search:
			continue #skip
		
		if child is TitleBar:
			continue # Has its own sizing system
		
		if child is BooleanIndicator:
			continue # Has its own sizing system
		
		if child is OptionButton:
			continue # Has its own sizing system
		
		if child is ToggleButton:
			continue # Has its own sizing system
		
		if child is ScrollSectionGeneric:
			continue # Has its own sizing system
		
		elif child.has_meta(&"skip_scale_applier"):
			pass # Sizes itself (e.g. mapping editor row cells); still search its children
		
		elif child is TextureButton:
			_texture_buttons.append(child)
		
		elif child is Button:
			_text_buttons.append(child)
		
		elif child is TextureRect:
			_texture_rects.append(child)
		
		elif child is LineEdit:
			_line_edits.append(child)
		
		elif _has_fixed_layout_size(child):
			_layout_nodes.append(child)
			child.set_meta(AUTHORED_SIZE, child.custom_minimum_size)
			child.set_meta(APPLIED_SIZE, child.custom_minimum_size)

		
		
		search_for_matching_children(child) # Recursion!

## Nodes with a script are left alone: they may size themselves.
static func _has_fixed_layout_size(node: Node) -> bool:
	if not (node is Label or node is Container or node.get_class() == "Control"):
		return false
	return node.get_script() == null and node.custom_minimum_size != Vector2.ZERO and not node.has_meta(AUTHORED_SIZE)


## A size that somebody else changed since is theirs from then on.
static func _scale_layout_size(node: Control, scale: Vector2) -> void:
	if node.custom_minimum_size != node.get_meta(APPLIED_SIZE):
		return
	node.custom_minimum_size = (node.get_meta(AUTHORED_SIZE) * scale).round()
	node.set_meta(APPLIED_SIZE, node.custom_minimum_size)


#TODO this is pretty terrible, but until theme scale fixes come in to godot this is what we have to do
## Applies custom data changes from new theme to all cached references
func update_theme_customs(_updated_theme: Theme) -> void:
	
	for node in _layout_nodes:
		if is_instance_valid(node):
			_scale_layout_size(node, BV.UI.loaded_theme_scale)
	
	# TextureButton. Size comes from the control's theme type, TextureButton_TopBar on the top bar.
	# Combo + artwork is drawn at 80 percent of that slot.
	for tb: TextureButton in _texture_buttons:
		if tb == null:
			continue
		var button_size := Vector2(BV.UI.get_minimum_size_from_loaded_theme_variant_given_control(tb, "TextureButton"))
		tb.custom_minimum_size = button_size
		if bool(tb.get_meta("plus_icon", false)):
			ComboButtonStripStyler.apply_plus_icon_scale(tb)
	
	for but: Button in _text_buttons:
		if but == null:
			continue
		but.custom_minimum_size = BV.UI.get_minimum_size_from_loaded_theme_variant_given_control(but, "Button")
		
	var theme_button_size := Vector2(BV.UI.get_minimum_size_from_loaded_theme(ComboButtonStripStyler.TOP_BAR_CONTROL_THEME))
	for te: TextureRect in _texture_rects:
		if te == null:
			continue
		if bool(te.get_meta("category_icon", false)):
			var full_bleed := bool(te.get_meta("full_bleed_icon", false))
			te.custom_minimum_size = ComboButtonStripStyler.category_icon_size(theme_button_size, full_bleed)
			te.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			te.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			continue
		te.custom_minimum_size = BV.UI.get_minimum_size_from_loaded_theme_variant_given_control(te, "TextureRect")
