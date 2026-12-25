# Brain Monitor

The Brain Monitor is a real-time 3D visualization system that displays your genome as volumetric structures with live neural activity. It provides an immersive way to understand your neural architecture and watch your artificial brain in action.

## Overview

Brain Monitor renders cortical areas as 3D volumes positioned in space. As neurons fire, you'll see visual indicators showing the activity patterns throughout your genome. This provides intuitive insight into how information flows through your neural circuits.

## Interface Components

### 3D Viewport

The main area displays:
- **Cortical Volume Meshes**: 3D boxes representing cortical areas
- **Neural Activity**: Colored highlights showing neuron firing
- **Connection Lines**: Visual indicators of mappings between areas
- **Region Boundaries**: Spatial organization of brain circuits
- **Grid Floor**: Optional reference grid for spatial orientation

### Camera Controls

The camera allows free movement through 3D space:
- **Orbit**: Rotate around a point of interest
- **Pan**: Move laterally through space
- **Zoom**: Move closer or farther from objects
- **Focus**: Automatically frame specific objects

### Activity Indicators

Neural activity is visualized through:
- **Color Intensity**: Brightness indicates firing strength
- **Spatial Distribution**: Shows which voxels are active
- **Temporal Dynamics**: Activity changes in real-time
- **Connection Flow**: Lines show active pathways

## Basic Navigation

### Mouse Controls

**Orbit**
- **Middle mouse drag**, or **Option/Alt + left mouse drag**: Revolve the camera around the selected cortical areas
- With nothing selected, it orbits the area under the center of the screen, or else the whole brain
- An orbit drag does not select anything. See Orbit in [Camera Controls](camera_controls.md)

**Turn in Place**
- **Right mouse drag**: Turn the view without moving the camera

**Pan (Move Laterally)**
- **Left mouse drag**: Move left/right/up/down (Tank mode)
- **Shift + Left mouse drag** is box selection, not pan (see Multi-Selection below)

**Zoom**
- **Mouse wheel scroll**: Zoom in (scroll up) or out (scroll down). Steps are large from far away and get finer close to a circuit
- Get closer to see details or pull back for overview

**Focus on Object**
- **Click on cortical area**: Click a volume to focus on it
- Camera smoothly transitions to frame the object
- Useful for quick navigation to specific areas

### Keyboard Controls

- **W/S**: Move forward/backward
- **A/D**: Move left/right
- **Q/E**: Move down/up
- **Arrow Keys**: Move, like W/A/S/D
- **T**: Top view of the brain in this viewport
- **B**: Bottom view
- **F**: Front view
- **L**: Left view
- **R**: Right view
- **Home**: Frame the whole brain from the front
- **Hold Shift** over a cortical area: Keep its incoming and outgoing mapping lines after the pointer leaves. A button in the middle of each line shows how many mappings connect the two areas. Click that button to open the mapping editor. Release Shift and the lines hide, unless the pointer is still over the area
- **Shift + Click**: Toggle voxel selection inside a cortical volume
- **Shift + Left Drag**: Draw a rectangle to select multiple cortical areas
- **Space**: Fire (stimulate) currently selected voxels once
- **Shift + Space**: Continuously fire selected voxels until you press **Space** again
- **Escape**: Deselect voxels and cortical areas (also stops continuous firing and closes the quick menu). During a move, resize, or box select, Escape cancels that drag instead
- **Delete**: Clear all selected voxels (also stops continuous firing; cortical-area highlights stay)

See [Camera Controls](camera_controls.md) for advanced navigation, and [Navigation Basics](navigation.md) for the full voxel-selection workflow.

## Understanding Visual Elements

### Cortical Area Volumes

Each cortical area appears as a 3D box with:

**Size and Position:**
- Dimensions reflect the cortical area's voxel dimensions
- Position reflects 3D coordinates in the genome
- Larger areas contain more neurons

**Activity Visualization:**
- Active neurons highlight within the volume
- Color intensity shows firing rate
- Spatial patterns show which regions are processing

### Area Titles

Each cortical area that has room shows its name just below its volume, or just above when the space below is taken. Zoom in and more names appear; zoom out and they hide again. Names of circuits fade when a circuit gets too small to make out.

Names that don't fit are counted instead, one label per kind on each plate: "6 input areas", "4 output areas" or "5 areas". Areas off screen are not counted.

The area under the pointer, the area named in the bottom-left line, and selected areas always show their name. An area a red focus arrow points at gets its name before others when space is short.

### Inputs, Outputs and Axes

Two small teal chevrons point into an input area, and two purple ones point out of an output area. They move along with the area.

The small voxel in the bottom right corner turns with the view and shows where the axes point. Click one of its faces to look straight at that side, or **X**, **Y** or **Z** to look along that axis. Drag it to turn the scene.

### Connection Lines

When the pointer is over a cortical area, that area's incoming and outgoing mapping lines are drawn.

Hold **Shift** to keep those lines after the pointer leaves the area. While Shift is held, each line has a button at its midpoint with the number of mappings between the two areas. When there are more than 60 lines, the 60 nearest to the pointer get one. Click the button to open the mapping editor, the same window Circuit Builder opens from its connection button. Release Shift and the lines hide again, unless the pointer is still over the area.

- **Outgoing connections**: Lines from this area to others
- **Incoming connections**: Lines from other areas to this
- **Direction**: a line gets brighter toward the area it ends in, and ends in an arrow there. A flat bar instead of an arrow means it inhibits
- **Signals**: while the source fires, short streaks run along the line, green when the connection excites, red when it inhibits and yellow for memory connections
- **Connection type**: Light gray is excitatory, red is inhibitory, dotted is episodic (`episodic_memory` and `episodic_scan`). Dashed lines are plastic. Dash and dot is associative memory, or two areas that learn from each other
- **Reward and punishment**: a small plus or minus on the line
- **Mixed polarity**: Brain Monitor does not roll the colour up into one. If the mappings between two areas differ in polarity, it draws one arc for each polarity present. Circuit Builder draws a single line instead, see [Circuit Builder](circuit_builder.md)

### Brain Circuits

Regions organize cortical areas spatially:
- Dotted or wireframe boundaries (optional)
- Hierarchical nesting of sub-circuits
- Helps understand organizational structure

## Interacting with Objects

### Selection

**Single Selection:**
- **Click** on a cortical area to select it
- Selected area highlights with an indicator
- Properties panel updates (if visible)

**Multi-Selection:**
- **Shift + Ctrl + Click** (Shift + Command + Click on macOS) on a cortical area opens a floating 3D view of that area alone. On macOS, Control + click is delivered as a right-click and still opens this view. Left-drag tumbles the area on every axis, right-drag rolls it, and the scroll wheel zooms. Ctrl + 1, 2, or 3 then click snaps that view to the XY, XZ, or YZ axis. Shift + Click still toggles voxels inside the panel. The panel opens at the point you clicked, and its bottom-right corner resizes it. Click anywhere else in Brain Visualizer to close it. A drag with those keys still box-selects areas
- **Ctrl + Click** (Cmd + Click on macOS) to add or remove a cortical area
- **Shift + Left Drag** to draw a rectangle; every cortical area whose volume intersects that rectangle is selected
- Camera pan is paused while the box is being drawn
- A Shift+click that does not drag still toggles voxels (see below)
- **Escape** cancels an in-progress box; leaving the viewport also cancels it. When nothing is being dragged, **Escape** clears the selected voxels and cortical areas
- Box select replaces the current area highlight set and opens the shared multi-edit quick menu
- With 2 or more areas from the same circuit selected, that menu includes **Arrange** (Align and Distribute on X, Y, or Z)
- Useful for comparing multiple areas and bulk operations
- **Ctrl+Z** (Cmd+Z on macOS) undoes the last saved 3D move, Arrange, or area delete. **Shift+Ctrl+Z** (Shift+Cmd+Z) redoes it. See [Navigation Basics](navigation.md)

**Plane Focus Shortcuts:**
- **Ctrl + 1 + Click**: Focus clicked cortical area on XY plane
- **Ctrl + 2 + Click**: Focus clicked cortical area on XZ plane
- **Ctrl + 3 + Click**: Focus clicked cortical area on YZ plane

### Selecting and Stimulating Voxels

Hold **Shift** and **click** voxels inside a cortical volume to toggle them on or off. Selected voxels stay highlighted across one or more cortical areas. **Shift + Left Drag** is different: it box-selects whole cortical areas, not voxels.

**One-shot fire:** Release Shift, then press **Space**. FEAGI stimulates the current selection once.

**Continuous fire:** Press **Shift + Space**. FEAGI stimulates the same selection once per burst until you press **Space** again (with or without Shift). A notification confirms start and stop.

**Stop continuous fire:**
- Press **Space** (or **Shift + Space**)
- Press **Escape** to deselect voxels and cortical areas
- Press **Delete** to clear the voxel selection
- Clear the last selected voxel so nothing remains selected

If you still hold Shift from voxel picking, **Space** is **Shift + Space** and starts continuous fire. Release Shift first when you want a single pulse.

See [Navigation Basics](navigation.md) and [Navigation Action Reference](navigation_actions_reference.md).

### Quick Menu

**Right-click** on a cortical area to access context menu:
- Details - View/edit properties
- Quick Connect - Create connections
- Clone - Duplicate area
- Move 3D - Activate 3D gizmo for positioning
- Resize 3D - Activate 3D gizmo for resizing
- Add to Region - Move to different region
- Reset - Clear neural state
- Delete - Remove area (Ctrl+Z restores custom, memory, and input/output areas)

See [Quick Menu](quick_menu.md) for complete details.

### Hovering

**Hover** over a cortical area to:
- See all connections highlighted
- View tooltip with area information
- Temporarily highlight connected areas
- Understand data flow at a glance

## Viewing Neural Activity

### Activity Display Modes

Neural activity can be visualized in different ways:

**Voxel-Level Activity**
- Individual voxels light up when neurons fire
- Spatial patterns emerge showing processing

**Area-Level Activity**
- Only firing neurons turn red, not the area around them. The red you see in an area is the share of it that fires
- From far away, a neuron firing nearly alone is drawn a little larger, so that you can find it

**Connection Activity**
- White pulses run along a connection line while its source area is firing
- Shows information pathways
- Helps debug connectivity issues

### Global Neural Connections Toggle

Turn on **Connections** in the status bar. Outside a text field, the backtick key (`` ` ``) does the same thing:
- **Enable**: Show all mappings globally
- **Reading it**: with many connections, lines are thin and see-through. Lines that go the same way run together in a bundle, and a bundle with more lines is brighter. Point at or select an area to bring out its own connections at full strength. The others nearly disappear
- **Disable**: Show mappings only on hover. Press backtick again, press Escape, or use Stop Inspector
- Useful for understanding overall architecture
- Can be visually overwhelming with many connections

### Firing Chain

Turn on **Firing Chain** in the status bar to draw only the connections that carry firing now: both areas are firing, and the connection does not only inhibit. With an area selected, you see just the chains that lead to it and on from it.

### Why a Neuron Fires or Stays Silent

Select one neuron, in 3D or in the **Neurons** section of the properties. Below the layer you then see:
- One line on why it fired or stayed silent
- Its **Membrane Potential** and **Firing Threshold**
- **Inputs**: the areas that feed it, how many synapses each has on it, and what they add when they all fire. Areas that inhibit it have a minus. The amount includes the PSP multiplier, PSP Uniformity (when it is off, each neuron's output is divided among all its synapses), MP Driven PSP and any gain or gate modulators. "From" means a neuron that sends its own potential has not fired yet, so its threshold is used. Hover the amount to see what went into it. Click an area to go to it

## Camera Features

### Camera Animations

Record and play camera paths for:
- Demonstrations and presentations
- Consistent viewpoints for comparisons
- Documentation and screenshots
- Guided tours of complex genomes

See [Camera Animations](camera_animations.md) for detailed instructions.

### Saved Viewpoints

Quickly return to important views:
1. Position camera at desired viewpoint
2. Save camera animation with single frame
3. Play animation to instantly return

### Focus Operations

**Focus on Cortical Area:**
1. Double-click the area in the explorer
2. Or, with the mouse over Brain Monitor, press **Home** to frame the whole brain, or **T**, **B**, **F**, **L**, or **R** for one side

**Focus on Brain Circuit:**
1. Find the circuit in the explorer
2. Double-click it
3. The circuit opens in its own 3D view.

## Advanced Features

### 3D Gizmos

Manipulate objects directly in 3D space:

**Move Gizmo:**

![Relocate Icon](../UI/GenericResources/ButtonIcons/relocate_C.jpg)

1. Right-click cortical area → **Move 3D**
2. Colored arrows appear (X=Red, Y=Green, Z=Blue)
3. Click and drag arrows to move along that axis
4. Click central sphere to move freely

**Resize Gizmo:**

![Scale Icon](../UI/GenericResources/ButtonIcons/scale_C.jpg)

1. Right-click cortical area → **Resize 3D**
2. Colored handles appear on box corners and edges
3. Drag to resize along specific dimensions
4. Only available for areas that allow dimension editing

### Indicator Flashing

When you go to an object from the explorer:
- Selected object flashes briefly
- Helps locate object in busy scenes
- Visual confirmation of focus target

### Region Visualization

**3D Brain Monitor Tabs for Regions:**
1. Right-click region in Circuit Builder
2. Select **Open 3D Tab**
3. Opens dedicated 3D view for that region
4. Isolates region for focused work

## Split View Workflow

Best practice: Use Brain Monitor alongside Circuit Builder

**Setting Up Split View:**
1. Right-click brain circuit
2. Select **Open 3D Tab**
3. Circuit Builder and Brain Monitor appear side-by-side

**Benefits:**
- See 2D topology and 3D spatial layout simultaneously
- Selection syncs between views
- Edit in one, visualize in the other
- Different perspective aids understanding

See [Split View](split_view.md) for more details.

## Performance Considerations

### Optimizing Display

For large genomes:
- **Hide connections** when not needed (toggle off global connections)
- **Focus on sub-circuits** instead of viewing entire genome
- **Reduce activity rendering** if performance suffers
- **Close unused tabs** to free resources

### Activity Update Rate

Neural activity updates at the burst rate frequency:
- Higher burst rates = more frequent updates
- Lower rates reduce visual updates but save performance
- Adjust the burst rate in the status bar if needed

## Visual Customization

### Camera Settings

Adjust camera behavior in Options:
- Movement speed
- Rotation sensitivity
- Zoom speed
- Inertia and smoothing

### Display Options

Configure what's visible:
- Grid floor on/off
- Connection lines always/hover/never
- Activity rendering quality
- Transparency effects

Open **File**, then **Settings...**.

## Common Workflows

### Monitoring Neural Activity

1. Open Brain Monitor (use Split View)
2. Ensure burst rate > 0 Hz
3. Watch cortical areas light up as they process
4. Hover areas to see their connections
5. Look for unexpected patterns or dead zones

### Probing Voxels With Manual Stimulation

1. Hold **Shift** and click the voxels you want to test
2. Press **Space** for a single stimulation, or **Shift + Space** to keep stimulating every burst
3. Watch downstream areas for evoked activity
4. Press **Space** again to stop continuous stimulation
5. Press **Escape** to deselect the voxels and cortical areas, or **Delete** to clear only the voxels

### Exploring Genome Structure

1. Start with overview (zoom out to see all)
2. Identify major regions and their spatial layout
3. Focus on specific circuits of interest
4. Examine connections between areas
5. Navigate through regional hierarchy

### Debugging Connections

1. Select source cortical area
2. Note outgoing connections (lines)
3. Verify expected targets are connected
4. Check for unexpected connections
5. Edit mappings if needed

### Creating Documentation

1. Position camera for best view
2. Use camera animations to save position
3. Take screenshots (system screenshot tool)
4. Record camera animations for demos
5. Share viewpoints with team

## Troubleshooting

**"No activity showing"**
- Check burst rate is above 0 Hz
- Verify FEAGI is processing data
- Ensure cortical areas have input connections
- Check activity rendering is enabled

**"Can't see my cortical areas"**
- Zoom out to get overview
- Double-click a circuit in the explorer to open it
- Check you're in correct region tab
- Verify areas exist in FEAGI

**"Camera movement is too fast/slow"**
- Adjust camera speed in Options
- Use different navigation methods (keyboard vs mouse)
- Reset camera settings to defaults

**"Performance is poor"**
- Disable global neural connections
- Focus on smaller regions
- Close unnecessary tabs
- Reduce activity rendering quality

**"Lost my position"**
- Press **Home** to frame the whole brain from the front
- Press **T**, **B**, **F**, **L**, or **R** for top, bottom, front, left, or right
- Double-click a circuit in the explorer to open it

## Tips for Effective Monitoring

1. **Use Split View**: See structure and activity simultaneously
2. **Name Areas Clearly**: Helps identify volumes in 3D space
3. **Organize Spatially**: Position related areas near each other
4. **Save Camera Positions**: Record important viewpoints
5. **Watch for Patterns**: Look for expected vs unexpected activity
6. **Check Connections**: Hover to verify data flow paths
7. **Explore Regions**: Navigate hierarchically for large genomes
8. **Monitor Performance**: Adjust settings if visualization slows

## Integration with Circuit Builder

Brain Monitor and Circuit Builder work together:
- **Synchronized Selection**: Click in one, highlights in both
- **Synchronized Focus**: Focus operations affect both views
- **Complementary Perspectives**: 2D graph + 3D spatial
- **Cross-Navigation**: Jump between views seamlessly

Use both views to fully understand your genome's structure and behavior.

## Related Topics

- [Circuit Builder](circuit_builder.md) - 2D graph companion view
- [Navigation Basics](navigation.md) - Voxel selection, Space fire, and Shift+Space continuous fire
- [Navigation Action Reference](navigation_actions_reference.md) - Action-to-input lookup
- [Camera Controls](camera_controls.md) - Advanced navigation
- [Camera Animations](camera_animations.md) - Recording viewpoints
- [Split View](split_view.md) - Side-by-side workflow

[Back to Overview](index.md)
