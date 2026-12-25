# Navigation Basics

Brain Visualizer provides multiple ways to navigate through your genome in both 2D and 3D views. This guide covers the fundamentals of moving around and finding what you need.

## Navigation Philosophy

Brain Visualizer uses two complementary views:
- **Circuit Builder (2D)**: Top-down graph view for structure and connections
- **Brain Monitor (3D)**: Spatial view for visualization and activity

Each has its own navigation system optimized for its purpose.

## Quick Navigation Methods

### Direct Navigation (Fastest)

Use the **explorer** on the left:

1. Find the area or circuit in the tree, or press **Ctrl+F** (**Cmd+F** on macOS) and type part of its name
2. Double-click it. The view moves to an area. A circuit opens in its own 3D view

A single click selects it without moving the view.

In a split view, the tab bars also have lists: hover **Circuits**, **Interconnect Areas** or **Memory Areas** while the pointer is on that tab.

### Manual Navigation

Pan, zoom, and rotate for exploration:

**In Circuit Builder (2D):**
- **Pan**: Left-drag on empty space, or middle-drag
- **Zoom**: Mouse wheel or two-finger trackpad drag
- **Reset**: Fit All (right-click → Fit All)

**In Brain Monitor (3D):**
- **Pan**: Left-drag
- **Rotate**: Right-drag
- **Orbit around the selection**: Middle-drag or Option/Alt+Left-drag
- **Zoom**: Mouse wheel
- **Box-select areas**: Shift+Left-drag a rectangle
- **Reset**: R (when the mouse is over that Brain Monitor viewport)

See [Camera Controls](camera_controls.md) for complete details.

## Finding Objects

Press **Ctrl+F** (**Cmd+F** on macOS) to search the loaded genome by name. The full behavior is in [Search](#search) below.

### Using the Explorer

The explorer shows every circuit with its areas inside it. Inputs, outputs and core areas have their own groups below the circuits. Connectivity rules are under **Edit > Connectivity Rules**. Click the arrow of a row to open it.

### Using Hierarchy

Navigate through region hierarchy:
1. Start at Main Circuit
2. Double-click regions to enter them
3. View contents
4. Navigate up/down through structure

### Inside a Circuit

A circuit opened in its own 3D tab shows the names of its areas wherever there is room. Zoom in to see more of them. In the view of the whole brain, a name appears when you hover, select or search.

### Areas Placed Far Away

Areas that the genome has far away or high up are shown close to the rest of their circuit. Only the picture changes. The coordinates in the area's details are the real ones, and they are what you see while you move or place something.

### Organizing a Circuit

1. Open the circuit in its own tab
2. Press **Ctrl+A** (Cmd+A) to select everything in it
3. Press **S**, then **X**, **Y** or **Z**, then **0**

Everything goes onto one level sheet with even gaps:

- **S Z 0**: an upright sheet, seen from the front
- **S X 0**: an upright sheet, seen from the side
- **S Y 0**: a flat sheet, on the floor

Order is kept: what was left stays left, and what was above stays above. Areas that were far away come in with the rest. Circuits inside the circuit move as one block. You can press one after another; the last one decides how the sheet lies.

This moves the areas in the genome. Each time is one **Ctrl+Z** step. In the view of the whole brain, circuits and core areas stay where they are.

### New Projects

Start one with **File > New Project**. When Neurorobotics Studio has just started FEAGI with its own demo brain, and nothing has changed in it or connected to it, BV starts with a new project by itself.

A new project has one empty circuit, which opens by itself. While it is empty, its view offers three choices:

- **Add an Area**, also on **Ctrl+Shift+A**
- **Connect a Robot or Sensor**: how to get the inputs and outputs of a device
- **Open an Example**: a small finished brain with a page that explains it. It is also under **File > Open Example**

The main view shows your circuits next to the inputs and outputs of each connected robot or program.

### Core Areas

Every brain has seven core areas: Brain Power, Death, Pain, Pleasure, Fear, Hope and Fatigue. Brain Power is always in the main view. The others stay out of the way until you use them.

- **Add > Core Area** puts one in the main view and in the explorer. BV shows it until you open another brain
- A core area with a connection shows by itself
- Searching by name finds the others too

### Unused Inputs and Outputs

An input or output that belongs to no robot or program stands on the base of the circuit it is connected to, and is listed under that circuit in the tree on the left. Areas of one unit stay together, so all nine areas of segmented vision stand in the circuit even when it uses only two of them. If several circuits use the same input, it stands in the one with the most connections to it, and every circuit still shows it under **External Connections** in its own tab.

Inputs and outputs that belong to nothing and are connected to no circuit stand together under the small name **Unused**. Click the name and choose **Open in 3D Tab** to see just those. The strip is not shown when everything is in use.

## Search

**Ctrl+F** (**Cmd+F** on macOS) goes to the search field above the explorer. If the explorer is hidden, it comes back. The tree then shows only what matches. The search bar inside this user guide is a separate control and only finds help topics.

### What a query matches

Type part of a name. Matching ignores letter case. A query also matches the kind of object, so these words list that kind:

- `input` lists inputs (IPUs)
- `output` lists outputs (OPUs)
- `memory` lists memory areas
- `interconnect` lists interconnect areas
- `modulator` lists modulator areas
- `circuit` lists circuits
- `core` lists cores
- `classifier` lists classifiers

An empty field shows the whole tree again.

To find one neuron, type the name of its area and the neuron's X, Y and Z, for example `MF_Mat 3 58 0`. **Enter** goes to the area and selects the neuron.

### Which areas to show

The list beside the search field works together with what you type:

- **Firing**: areas that fired in the last two seconds. The tree follows along live
- **Inhibited**: silent areas that a firing area inhibits
- **No Input**: areas that no other area connects to. Inputs and core areas are left out
- **No Output**: areas that connect to no other area. Outputs and core areas are left out
- **Learning**: areas with a plastic connection coming in

### Choosing a match

Double-click a row, or press **Enter**. Then one of these happens:

- **Cortical area** (core, input, output, memory, interconnect, or modulator): the camera moves to that area. An area that belongs to a sub-circuit opens that circuit's tab first, then the camera moves onto the area there. An area on the main circuit stays in the current view.
- A red 3D arrow points at the area. Its name is placed ahead of others while the arrow shows. See Area Titles in [Brain Monitor](brain_monitor.md) for how names are shown.
- **Circuit**: it opens in its own 3D view.
- **Classifier**: the classifier editor opens.

### Search keys

- **Ctrl+F** (**Cmd+F** on macOS): go to the search field
- **Enter**: go to the match
- **Escape**: clear the search and leave the field

## Selection Techniques

### Single Selection

**In Circuit Builder:**
- **Click** on cortical area node
- Selected object highlights
- Properties become available

**In Brain Monitor:**
- **Click** on cortical volume
- Selected object highlights
- Both views sync
- **Ctrl + Click** toggles cortical areas in multi-selection and opens one shared multi-edit quick menu

### Multi-Selection

**Add to Selection:**
- **Ctrl + Click** to add/remove objects
- In 3D, applies to cortical areas (and uses the shared multi-edit quick menu)
- In 3D camera focus mode, use **Ctrl + 1/2/3 + Click** for plane-based focus
- Useful for bulk operations

**Box Selection (Brain Monitor):**
- **Shift + Left Drag** draws a rectangle in the 3D scene
- All cortical areas whose volumes intersect that rectangle are selected
- The box replaces the current area highlight set and opens the shared multi-edit quick menu
- Camera pan is paused while the box is being drawn
- A Shift+click that does not drag still toggles voxels (see below)
- **Escape** or moving the mouse out of the viewport cancels an in-progress box

**Arrange (multi-area quick menu):**
- Select at least 2 cortical areas in the same circuit. The quick menu shows **Arrange**
- Hover or click **Arrange** to open **Align** and **Distribute**. Each has **X**, **Y**, and **Z**
- **Align** moves every selected area so the chosen axis matches the lowest value in the selection. The other two axes stay put
- **Distribute** needs at least 3 areas. The outermost areas stay fixed, and the areas between them are spaced evenly on that axis. Spacing uses whole voxels, so neighboring gaps differ by at most one
- Reserved core areas cannot be arranged. If the selection mixes circuits, or includes a reserved core area, Arrange stays disabled
- The quick menu stays open after a successful arrange
- Arrange is one undo step

**Undo and redo:**
- **Ctrl+Z** (Cmd+Z on macOS) reverses the last saved step
- **Shift+Ctrl+Z** (Shift+Cmd+Z) applies that step again
- You can step backward through several changes, then forward again
- One step is one 3D drag, Arrange, Circuit Builder move, automatic layout, properties edit, or delete
- A text field keeps its own undo. Ctrl+Z there does not change the genome
- Ctrl+Z is ignored while a 3D move is still being dragged
- The history lasts for this genome session and clears when another genome loads

**Undoing an area delete:**
- The area is created again with its properties and its mappings in and out
- FEAGI assigns a new id. A memory area's replay target is created again from those mappings
- Learned synapse weights are not restored
- One multi-select delete is one step. Only the areas FEAGI deleted are in that step
- Custom areas, memory areas, and input/output areas can be restored. Input and output areas need their device type to still be available
- A deleted circuit comes back with its areas and mappings
- Classifier deletes and core-area deletes are not undone

### Clear Selection

- Click empty space
- Press **Escape** to deselect voxels and cortical areas. If a move, resize, or box select is in progress, Escape cancels that drag instead. Clearing the selection also stops continuous voxel fire and closes the quick menu
- Select different object

## Voxel Selection and Clipboard

Use these workflows in the 3D Brain Monitor to pick voxels, copy their coordinates, and reuse them for mapping or further selection.

### Select Voxels (Shift + Click)

1. Hold **Shift** while the mouse is over a Brain Monitor viewport
2. **Click** individual voxels inside a cortical area to toggle them on or off
3. Selected voxels stay highlighted until you clear them
4. Selections can span **multiple cortical areas**

This is additive selection: each Shift+click toggles that voxel without clearing others.

### Fire Selected Voxels

With voxels selected in a Brain Monitor viewport:

- **Space**: Stimulate the selection once
- **Shift + Space**: Stimulate the selection once per burst until you press **Space** again
- **Delete**: Clear all selected voxels (also stops continuous stimulation)

If Shift is still held from picking voxels, **Space** is treated as **Shift + Space** and starts continuous stimulation. Release Shift first for a single pulse. Press **Space** (with or without Shift) to stop continuous stimulation.

See [Brain Monitor](brain_monitor.md) for the full probing workflow.

### Voxel Selection Capture Panel

When you have **2 or more voxels** selected, a **Voxel Selection Capture** panel appears at the bottom-right of the view. While the properties are shown, neurons of a single area appear in their **Neurons** section instead. **Inspect > Voxel Selection Capture** shows the panel for every selection.

The panel shows:
- Total voxel count and number of source areas
- A live JSON preview grouped by cortical area
- **Copy JSON to clipboard** — copies the selection in a standard format for mapping workflows

You can also copy at any time with **Ctrl + C** (Cmd + C on macOS) while voxels are selected. This works even when the panel is hidden, as long as a text field is not focused.

You can hide the panel with **X**; it reappears when your selection changes.

### Record Fired Voxels (Area Firing Recorder)

Capture voxels that fire during live simulation instead of picking them manually:

1. **Ctrl + Click** (Cmd + Click on macOS) one or more cortical areas to multi-select them
2. The **Area Firing Recorder** panel opens at the bottom-right
3. Click **Start Recording** while FEAGI is running
4. Fired voxels accumulate for all monitored areas as activity arrives
5. Click **Stop + Copy** to stop recording and copy the captured voxels as JSON to the clipboard

The recorder deduplicates voxels per area while recording. Use **X** to hide the panel when not recording.

### Paste Voxels onto a Hovered Area (Ctrl + V)

Paste copied voxel JSON directly into the 3D scene:

1. Copy voxels using **Voxel Selection Capture** or **Area Firing Recorder** (or any compatible JSON on the clipboard)
2. Hover the target cortical area in Brain Monitor (aqua outline / bottom-left context label)
3. Press **Ctrl + V** (Cmd + V on macOS)

**Paste behavior:**
- All voxels from **every area** in the clipboard JSON are **unioned** (duplicates removed by coordinate)
- The combined set is **additively selected** in the hovered area — same as Shift+click (existing selections are kept)
- A notification confirms how many voxels were added

Paste only runs when the mouse is over a Brain Monitor viewport and a cortical area is under the cursor. It does not run while a text field has focus.

### Use Copied Voxels in Quick Connect Mapping

The same JSON format works in **Quick Connect Neuron** mapping workflows:

1. Open Quick Connect from a cortical area's quick menu
2. Use the **Paste** button on the source or destination side when prompted for voxel selection
3. Clipboard JSON from manual selection or firing capture is applied to the mapping step

See [Mapping Connections](mapping_connections.md) for full Quick Connect mapping details.

### Clipboard JSON Format (Reference)

Copied payloads share one schema. Example structure:

```json
{
  "area_count": 2,
  "total_voxel_count": 5,
  "by_cortical_id": {
    "area_id_1": [[x, y, z], [x, y, z]],
    "area_id_2": [[x, y, z]]
  },
  "areas": [
    {
      "cortical_id": "area_id_1",
      "friendly_name": "Visual Cortex",
      "voxel_count": 2,
      "voxels": [[x, y, z], [x, y, z]]
    }
  ]
}
```

Coordinates are local `(x, y, z)` positions within each cortical area.

## Cross-View Navigation

Selections and focus sync between views:

**Example Workflow:**
1. Click cortical area in Circuit Builder
2. It highlights in Brain Monitor too

This tight integration helps you understand both structure and spatial layout.

## Navigation by Context

### Viewing Connections

To see what's connected to an area:

**In Circuit Builder:**
1. Click cortical area
2. Connection lines highlight
3. Follow lines to connected areas

**In Brain Monitor:**
1. Hover over cortical volume
2. Connection lines appear
3. See spatial relationships

### Following Data Flow

Trace information path:
1. Start at Input (IPU)
2. Note outgoing connections
3. Navigate to connected processing areas
4. Continue to Output (OPU)

Understanding flow helps navigate purposefully.

### Exploring Regions

Navigate hierarchically:
1. View Main Circuit (top level)
2. Identify major regions
3. Double-click a circuit in 3D or in the explorer to open it
4. Explore contents
5. Return to parent as needed

## Navigation Tips

### In Circuit Builder (2D)

**Finding Lost Objects:**
- Right-click → Fit All to see everything
- Double-click the object in the explorer
- Check you're in the correct region

**Organizing for Navigation:**
- Group related areas close together
- Use regions to organize hierarchically
- Name areas descriptively

**Quick Operations:**
- Double-click an area or circuit in the explorer to go to it
- Right-click empty space and choose **Fit All** to see everything
- Tabs keep multiple views open

### In Brain Monitor (3D)

**Getting Oriented:**
- Press **T**, **B**, **F**, **L**, or **R** for top, bottom, front, left, or right. With something selected, the view shows that. Front looks down a little when things stand behind one another
- Press **Home** to frame the whole brain from the front
- Zoom out for overview, in for details

**Understanding Spatial Layout:**
- Hover to see connections
- Notice which areas are close together
- Look for organizational patterns

**Efficient Movement:**
- Click-to-focus is fastest
- Orbit after focusing for different angles
- Save camera positions for important views

## Using Split View

Work with both views simultaneously:

**Benefits:**
- See 2D topology and 3D space together
- Edit structure while watching activity
- Understand both perspectives at once

**Setup:**
1. Right-click region → **Open 3D Tab**
2. Circuit Builder (left/top) + Brain Monitor (right/bottom)
3. Navigate independently or sync via selection

See [Split View](split_view.md) for more details.

## Navigation Shortcuts

### Essential Shortcuts

- **K**: Open or close the keyboard shortcuts table. Does not type into a text field. Escape also closes that window
- **Backtick** (`` ` ``): Show or hide the connection inspector. Every mapping is drawn in Brain Monitor. Does not type into a text field. Press it again, press Escape, or use Stop Inspector to hide the mappings
- **1**: Show only the main 3D scene. Closes a split and keeps its tabs for the next open. Does not type into a text field
- **2**: Vertical split. The main 3D scene sits beside the split tabs
- **3**: Horizontal split. The main 3D scene sits above the split tabs
- **Hold Shift** over a cortical area: Keep its mapping lines after the pointer leaves. Each line shows a count of the mappings between the two areas. Click the count to open the mapping editor. Release Shift and the lines hide, unless the pointer is still over the area
- **T / B / F / L / R**: Top, bottom, front, left, and right camera views in Brain Monitor, of the selection or else of everything. The mouse must be over that viewport
- **Home**: Frame the whole Brain Monitor from the front
- **W/A/S/D** or **Arrow Keys**: Move in 3D. **Q/E**: Down and up
- **Ctrl+F** (**Cmd+F** on macOS): Go to the search field. See [Search](#search)
- **O**: Show or hide the explorer on the left
- **N**: Show or hide the properties on the right
- **Escape**: Deselect voxels and cortical areas. Cancels an in-progress move, resize, or box select first. Also stops continuous voxel fire and closes the quick menu. With nothing selected, closes the front window. In the search field, Escape clears the search
- **Ctrl+S** (Cmd+S on macOS): Save the brain to a file. The first time asks where. Pick **genome** for the design, or **connectome** for the design and what it learned
- **Shift+Ctrl+S** (Shift+Cmd+S): Save to another file
- **Ctrl+N** (Cmd+N): Start a new, empty project. BV asks first, because it replaces the brain running in FEAGI
- **Ctrl+O** (Cmd+O): Open a genome or connectome. It replaces the brain running in FEAGI, so BV asks first
- BV asks before it closes when the brain has changes that are not in a file. It does not know about new learning, so save a **connectome** to keep that
- **Ctrl+Z** (Cmd+Z on macOS): Undo the last change
- **Shift+Ctrl+Z** (Shift+Cmd+Z): Redo that step
- **Ctrl+Y** (Cmd+Y): Also redo
- Undo, redo and save also have buttons in the menu bar
- **Ctrl+A** (Cmd+A): Select everything in the circuit you see
- **Ctrl+D** (Cmd+D): Duplicate the selected area or circuit
- **F2**: Rename the selected area, circuit or classifier
- **S, then X, Y or Z, then 0**: Organize the selected areas: level on that axis, in evenly spaced rows, nothing overlapping. Needs at least two areas of one circuit. While that many are selected, **S** does not move the camera. **Esc** cancels. See **Organizing a Circuit** below

### Brain Monitor Selection Shortcuts

- **Shift + Left Drag**: Draw a rectangle to select multiple cortical areas
- **Ctrl + Click**: Add or remove a cortical area from multi-selection
- **Hold Shift** over a cortical area: Keep its mapping lines, and click a line's count to open the mapping editor
- **Shift + Click**: Toggle voxel selection (hold Shift, then click voxels)
- **Space**: Fire selected voxels once (release Shift first if you were picking voxels)
- **Shift + Space**: Continuously fire selected voxels until Space
- **Delete**: Clear all selected voxels (also stops continuous fire). With no voxels selected, delete the selected areas and circuits after asking
- **Ctrl + C** (Cmd + C on macOS): Copy selected voxels JSON to clipboard
- **Ctrl + V** (Cmd + V on macOS): Paste clipboard voxels into hovered cortical area

### Mouse Shortcuts

- **Left Click**: Select object
- **Left Drag**: Pan camera (3D), move a node, or pan on empty space (2D)
- **Shift + Left Drag**: Box-select (3D and Circuit Builder)
- **Middle Drag**: Pan view (2D) or orbit around the selection (3D)
- **Option/Alt + Left Drag**: Orbit around the selection (3D)
- **Wheel**: Zoom in/out
- **Ctrl + Click**: Multi-select cortical areas (opens Area Firing Recorder when used in Brain Monitor)

See [Navigation Action Reference](navigation_actions_reference.md) for the complete list.

## Advanced Navigation

### Camera Animations

Save and replay camera paths:

1. Position camera at interesting views
2. Record waypoints
3. Play back for presentations or demos
4. Quick return to saved positions

See [Camera Animations](camera_animations.md) for details.

### Tab Management

Work on multiple areas simultaneously:

**Circuit Builder Tabs:**
- Open multiple regions in separate tabs
- Switch tabs to jump between views
- Independent navigation per tab

**Brain Monitor Tabs:**
- Dedicated 3D view per region
- Better performance
- Focused work environment

### Custom Views

Configure views for specific tasks:

**Developer Mode:**
- Additional camera controls
- Advanced visualization options
- Grid and overlay options

Access via **Options** → **Display** or **Developer Options**.

## Navigation Strategies

### For Small Genomes (< 20 areas)

- **Home** in Brain Monitor, or **Fit All** in Circuit Builder, shows everything
- Direct manual navigation works well
- Minimal region organization needed

### For Medium Genomes (20-100 areas)

- Use regions to organize
- Combine manual navigation with the explorer
- Split view for efficiency

### For Large Genomes (100+ areas)

- Heavy use of regions and hierarchy
- Primarily the explorer and its search
- Region-specific tabs
- Camera animations for presentations

## Troubleshooting

**"I'm lost and can't find anything"**
- In Brain Monitor, press **Home** to frame the whole brain, or **T**, **B**, **F**, **L**, or **R** for a side
- In Circuit Builder, right-click empty space and choose **Fit All**
- Close the region tab, or open the main circuit from its parent view. The explorer does not list the main circuit itself.
- Close all tabs and start over

**"Object isn't where I expected"**
- Check which region it is in. The explorer shows every circuit with its areas.
- Verify you're viewing correct region
- Press **Ctrl+F** (**Cmd+F** on macOS) and type the name. See [Search](#search)

**"Navigation is too slow"**
- Use the explorer instead of panning across the genome
- Learn and use keyboard shortcuts
- Increase camera speed in Options

**"Can't see connections"**
- Zoom out for overview
- Hover over areas to highlight connections
- Use Circuit Builder for clearer topology

**"Lost track of what I was looking at"**
- Use browser-style back button (if available)
- Maintain organization (descriptive names)
- Use camera animations to save positions

## Best Practices

1. **Learn Keyboard Shortcuts**: Much faster than mouse-only
2. **Use the Explorer for Long Distances**: Don't manually pan across large circuits
3. **Name Objects Clearly**: Makes the explorer easier to scan
4. **Organize with Regions**: Essential for large genomes
5. **Use Split View**: Best for understanding structure + activity
6. **Save Important Views**: Camera animations preserve your work
7. **Practice**: Navigation becomes intuitive with use

## Related Topics

- [Camera Controls](camera_controls.md) - Detailed camera operations
- [Camera Animations](camera_animations.md) - Saving and playing camera paths
- [Split View](split_view.md) - Working with multiple views
- [Circuit Builder](circuit_builder.md) - 2D navigation and editing
- [Brain Monitor](brain_monitor.md) - 3D visualization and navigation
- [Mapping Connections](mapping_connections.md) - Quick Connect and mapping workflows
- [Navigation Actions Reference](navigation_actions_reference.md) - Complete shortcut reference

[Back to Overview](index.md)
