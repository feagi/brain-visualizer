class_name UIColors
## Every color of the interface. Scripts take colors from here, and ThemeBuilder.gd builds the theme files from here.
## After a change run: godot --headless --path godot_source -s res://BrainVisualizer/UI/Themes/build_themes.gd
## The look of the 3D scene is in UI_BrainMonitor_SceneStyle.gd.

#region Surfaces, dark to light
const CLEAR := Color(0.0, 0.0, 0.0, 0.0)
const FIELD := Color(0.205, 0.205, 0.205) ## Something to type in
const CANVAS := Color(0.243, 0.243, 0.243)
const PANEL := Color8(67, 67, 67) # the background painted into the icon files
const RAISED := Color(0.3, 0.3, 0.3) ## A section or row on a panel
const FLOATING := Color(0.316, 0.316, 0.316, 0.94) ## A box over the 3D view
const TOOLTIP := Color(0.0, 0.0, 0.0, 0.78)
const BUTTON := Color(0.38, 0.38, 0.38)
const BUTTON_DISABLED := Color(0.3, 0.3, 0.3)
const BUTTON_HOVER := Color(0.45, 0.45, 0.45)
const BUTTON_PRESSED := Color(0.86, 0.86, 0.86) ## Also a toggle that is on: white means selected, as in the 3D scene
#endregion

#region Lines and washes
const BORDER := Color(0.437, 0.437, 0.437)
const BORDER_STRONG := Color(0.66, 0.66, 0.66)
const BORDER_FAINT := Color(1.0, 1.0, 1.0, 0.14)
const HOVER_WASH := Color(1.0, 1.0, 1.0, 0.08)
const SELECTED_WASH := Color(1.0, 1.0, 1.0, 0.22)
const GRIP := Color(0.75, 0.75, 0.75, 0.9)
const SHADOW := Color(0.0, 0.0, 0.0, 0.45)
#endregion

#region Text
const TEXT := Color(0.94, 0.94, 0.94)
const TEXT_STRONG := Color(1.0, 1.0, 1.0)
const TEXT_DIM := Color(0.8, 0.8, 0.8)
const TEXT_FAINT := Color(0.71, 0.71, 0.71)
const TEXT_DISABLED := Color(0.55, 0.55, 0.55)
const TEXT_ON_LIGHT := Color(0.1, 0.1, 0.1)
const TEXT_OUTLINE := Color(0.0, 0.0, 0.0)
const LINK := Color(0.66, 0.79, 1.0)
const ERROR := Color(1.0, 0.6, 0.53)
const WARNING := Color(0.95, 0.8, 0.4)
const GOOD := Color(0.5, 0.88, 0.64)
#endregion

#region Shades laid over a whole control
const MODULATE_NONE := Color(1.0, 1.0, 1.0)
const MODULATE_OFF := Color(0.6, 0.6, 0.6)
const MODULATE_HIDDEN := Color(1.0, 1.0, 1.0, 0.0)
#endregion

#region Kinds of area. Inputs teal and outputs violet, as the plate edges in the 3D scene
const INPUT := Color(0.13, 0.42, 0.41)
const OUTPUT := Color(0.38, 0.30, 0.58)
const CUSTOM := Color(0.42, 0.42, 0.42)
const CORE := Color(0.33, 0.33, 0.33)
const MEMORY := Color(0.50, 0.30, 0.38)
const MODULATOR := Color(0.44, 0.39, 0.20)
const CLASSIFIER := Color(0.27, 0.42, 0.29)
const CIRCUIT := Color(0.36, 0.36, 0.36)
const RULE := Color(0.41, 0.36, 0.31)
#endregion

#region Connections in the 2D view, as in the 3D scene
const WIRE_EXCITATORY := Color(0.72, 0.72, 0.72)
const WIRE_INHIBITORY := Color(0.86, 0.24, 0.22)
const WIRE_EPISODIC := Color(0.84, 0.72, 0.42)
const WIRE_MIXED := Color(0.52, 0.52, 0.52)
#endregion

#region What a modulator does to a mapping
const REWARD := Color(0.3, 0.78, 0.4)
const PUNISHMENT := Color(0.9, 0.32, 0.32)
const GATE := Color(0.35, 0.6, 1.0)
const GAIN := Color(0.65, 0.65, 0.65)
const LEARNING_RATE := Color(0.98, 0.82, 0.3)
#endregion

#region Grid editors
const CELL_BORDER := Color(0.5, 0.5, 0.5, 0.8)
const CELL_ON := Color(0.88, 0.88, 0.88, 0.9)
const CELL_OFF := Color(0.15, 0.15, 0.15, 0.5)
const CELL_ORIGIN := Color(1.0, 0.5, 0.5)
const CELL_REFERENCE := Color(1.0, 0.8, 0.2, 0.9)
#endregion

#region Whose genome this is
const MINE := Color(0.25, 0.55, 0.95)
const SHARED := Color(0.93, 0.76, 0.18)
const FORK := Color(0.8, 0.45, 0.9)
const NOBODY := Color(0.6, 0.6, 0.6)
#endregion


## WCAG contrast between two opaque colors, 1 to 21. Text needs 4.5.
static func contrast(a: Color, b: Color) -> float:
	var light := maxf(_luminance(a), _luminance(b))
	var dark := minf(_luminance(a), _luminance(b))
	return (light + 0.05) / (dark + 0.05)


static func _luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b
