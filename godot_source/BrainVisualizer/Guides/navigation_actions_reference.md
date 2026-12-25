# Navigation Action Reference

Use this quick lookup for navigation and camera actions currently implemented in Brain Visualizer.

## Global Navigation Actions

- **Go to Search** -> Ctrl+F (Cmd+F on macOS). Type part of a name. Click a row, or press Enter, to open it. Escape closes Search and leaves the 3D selection in place
- **Show or hide every mapping** -> Backtick (`` ` ``), or **Connections** in the status bar. Draws every mapping in Brain Monitor. Does not type into a text field. Press backtick again, press Escape, or use Stop Inspector to hide them
- **Jump to a searched cortical area** -> Search -> choose the area. The camera moves to it, a red 3D arrow points at it, and the area title stays visible while that arrow is showing. An area inside a sub-circuit opens that circuit's tab first
- **Jump to a searched circuit** -> Search -> choose the circuit. It opens in its own 3D view
- **Open a searched classifier** -> Search -> choose the classifier. The classifier editor opens
- **Jump to an input area** -> Explorer, Inputs -> double-click the area
- **Jump to a circuit** -> Explorer -> double-click the circuit. It opens in its own 3D view.
- **Jump to an output area** -> Explorer, Outputs -> double-click the area
- **Jump to an interconnect or memory area** -> Hover that title on a Circuit Builder or Brain Monitor tab bar -> choose area
- **Open one connectivity rule** -> Edit, Connectivity Rules -> choose the rule in the list
- **Deselect voxels and cortical areas** -> Escape. Also stops continuous voxel fire and closes the quick menu. If a move, resize, or box select is in progress, Escape cancels that instead. With nothing selected, Escape closes the front window.

## 2D Navigation

- **Pan** -> Left Drag on empty space, or Middle Drag
- **Select several** -> Shift + Left Drag a box, or Ctrl + Click
- **Zoom** -> Mouse Wheel
- **Fit all objects** -> Right-click empty space -> Fit All
- **Open region in Brain Monitor** -> Right-click region -> Open 3D Tab

## 3D Camera Controls

- **Pan camera** -> Left Drag
- **Rotate camera** -> Right Drag
- **Orbit around the selected areas** -> Middle Drag, or Option/Alt + Left Drag. With nothing selected, orbits the area under the screen center, or else the whole brain
- **Zoom camera** -> Mouse Wheel Up/Down
- **Zoom camera at double speed** -> Shift + mouse wheel, or Shift + trackpad scroll
- **Move camera in X/Z plane** -> W/A/S/D or Arrow Keys
- **Move camera down or up** -> Q or E
- **Move camera faster** -> Hold Shift while moving (speed boost)
- **Keep mapping lines and open one** -> Hold Shift over a cortical area. The lines stay after the pointer leaves. Click the count in the middle of a line to open the mapping editor. Release Shift and the lines hide, unless the pointer is still over the area
- **Frame the whole brain** -> Home (when mouse is over that Brain Monitor viewport). Faces the front
- **Top view** -> T (mouse over that viewport)
- **Bottom view** -> B (mouse over that viewport)
- **Front view** -> F (mouse over that viewport)
- **Left view** -> L (mouse over that viewport)
- **Right view** -> R (mouse over that viewport)

## 3D Focus Planes

- **Focus clicked cortical area on XY plane** -> Ctrl + 1 + Click
- **Focus clicked cortical area on XZ plane** -> Ctrl + 2 + Click
- **Focus clicked cortical area on YZ plane** -> Ctrl + 3 + Click
- **Focus clicked brain region frame** -> Ctrl + Click on region frame

## 3D Selection and Firing

- **Select cortical area** -> Left Click on cortical volume
- **Select brain region frame** -> Left Click on region frame
- **Add/remove cortical area from multi-selection** -> Ctrl + Click on cortical area (Cmd + Click on macOS)
- **Box-select multiple cortical areas** -> Shift + Left Drag a rectangle in the 3D scene
- **Open floating 3D view of one cortical area** -> Shift + Ctrl + Click on the area (Shift + Command + Click on macOS). Click elsewhere to close it
- **Toggle voxel selection (additive)** -> Hold Shift, then Click voxels
- **Fire selected voxels once** -> Space (release Shift first if you were picking voxels)
- **Start continuous fire of selected voxels** -> Shift + Space
- **Stop continuous fire** -> Space (or Shift + Space)
- **Deselect voxels and cortical areas** -> Escape (also stops continuous fire and closes the quick menu)
- **Clear all selected voxels** -> Delete (also stops continuous fire; cortical-area highlights stay)

## 3D Voxel Clipboard

- **Open Voxel Selection Capture panel** -> Select 2+ voxels with Shift + Click, or **Inspect > Voxel Selection Capture**
- **Copy selected voxels JSON to clipboard** -> Ctrl + C (Cmd + C on macOS), or Voxel Selection Capture panel -> Copy JSON to clipboard
- **Open Area Firing Recorder panel** -> Ctrl + Click one or more cortical areas
- **Record fired voxels during simulation** -> Area Firing Recorder -> Start Recording
- **Stop recording and copy fired voxels JSON** -> Area Firing Recorder -> Stop + Copy
- **Paste clipboard voxels into hovered cortical area** -> Hover target area, then Ctrl + V (Cmd + V on macOS)
- **Paste clipboard voxels into Quick Connect mapping step** -> Quick Connect Neuron window -> Paste button on source/destination side

## Arrange, Undo, and Redo

- **Align selected areas on X, Y, or Z** -> Multi-select 2 or more areas in one circuit -> Quick Menu -> Arrange -> Align
- **Distribute selected areas on X, Y, or Z** -> Multi-select 3 or more areas in one circuit -> Quick Menu -> Arrange -> Distribute
- **Save the brain to a file** -> Ctrl+S (Cmd+S on macOS). Shift+Ctrl+S saves to another file
- **Start a new project** -> Ctrl+N (Cmd+N on macOS)
- **Open a genome or connectome** -> Ctrl+O (Cmd+O on macOS)
- **Undo the last change** -> Ctrl+Z (Cmd+Z on macOS)
- **Redo that step** -> Ctrl+Y or Shift+Ctrl+Z (Cmd+Y or Shift+Cmd+Z)
- **Select everything in the circuit you see** -> Ctrl+A (Cmd+A)
- **Duplicate the selected area or circuit** -> Ctrl+D (Cmd+D)
- **Rename the selected area, circuit or classifier** -> F2
- **Delete the selected areas and circuits** -> Delete, with no voxels selected
- **Organize the selected areas evenly** -> S, then X, Y or Z, then 0

Align snaps the chosen axis to the lowest value in the selection. Distribute keeps the outermost areas fixed. Reserved core areas cannot be arranged. Text fields keep their own undo. History clears when another genome loads. See [Navigation Basics](navigation.md).

## Manipulation Shortcuts

- **Confirm manipulation** -> Enter
- **Cancel manipulation** -> Escape

## Notes

- **Home** frames the whole brain from the front while the mouse is over that Brain Monitor.
- Some controls are only active when the relevant panel/viewport has focus or hover.
- **Ctrl + C** voxel copy requires at least one selected voxel and does not run while a text field is focused.
- **Ctrl + V** voxel paste requires a cortical area under the mouse in Brain Monitor and does not run while a text field is focused.
- Clipboard paste into a hovered area unions voxels from all areas in the JSON and additively selects them (Shift+click behavior).

For additional behavior details, see [Navigation Basics](navigation.md), [Camera Controls](camera_controls.md), and [Brain Monitor](brain_monitor.md).

[Back to Overview](index.md)
