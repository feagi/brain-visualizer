# Navigation Basics

How to find things, select them, and work with single neurons. For moving the camera, see [Camera Controls](camera_controls.md).

## The Explorer

The explorer on the left (**O**) lists every circuit with its areas inside. Inputs, outputs, core areas and modulators have their own groups below. An input or output that a circuit uses, and that belongs to no robot or program, is listed in that circuit instead.

- **Click** an area or circuit to select it. The view does not move
- **Double-click** a row to go there. The view moves to an area, and opens the tab of its circuit first if it is inside one. A circuit opens in its own 3D view. A classifier or modulator opens its window
- **Drag** areas or circuits onto a circuit to move them into it
- **Right-click** an area or circuit for the [Quick Menu](quick_menu.md)

Connectivity rules are not in the explorer. They are under **Edit > Connectivity Rules...**

## Search

**Ctrl+F** (**Cmd+F** on macOS) goes to the search field above the explorer. Pressed again, it goes back. The tree then shows only what matches.

- Type part of a name. Capital letters do not matter
- Or type a kind: `input`, `output`, `memory`, `interconnect`, `modulator`, `circuit`, `core` or `classifier`
- To find one neuron, type the area's name and X, Y and Z, for example `MF_Mat 3 58 0`. **Enter** goes there and selects the neuron

**Enter** goes to the first match. In 3D a red arrow points at the area. **Escape** clears the search and leaves the field.

The list beside the field shows only some areas:

- **Firing**: areas that fired in the last two seconds. It keeps up with the brain
- **Inhibited**: silent areas that a firing area inhibits
- **No Input**: areas that no other area connects to
- **No Output**: areas that connect to no other area
- **Learning**: areas with a plastic connection coming in

## Selecting

| To do this | Do this |
|---|---|
| Select one area or circuit | Click it |
| Add or remove an area | **Ctrl** and click (**Cmd** on macOS) |
| Select only what is in a rectangle | **Shift** and left-drag |
| Select everything in the circuit under the pointer | **Ctrl+A** |
| Select nothing | **Escape**. In the Circuit Builder also a click on empty space |

A selection is shared by all views and the explorer.

## Picking and Firing Neurons

Every neuron sits in a small cube called a voxel.

1. Hold **Shift** and click voxels in the 3D view. Each click adds or removes one. They can be in several areas. You can also pick them in the **Neurons** grid of the properties panel. There a click picks one neuron alone, and **Shift** adds more, see [Cortical Area Details](cortical_area_details.md)
2. Let go of **Shift** and press **Space** to fire them once
3. Or press **Shift+Space** to fire them again and again. You can look at other neurons meanwhile. **Space** stops it

**Escape** and **Delete** clear the picked neurons and also stop the firing.

Watch out: with no neurons picked, **Delete** deletes the selected areas. It asks first.

## Voxel Selection and Clipboard

- **Ctrl+C** copies the picked neurons as text (JSON)
- **Ctrl+V** picks the copied neurons again in the area under the pointer. It adds to what is already picked. If the copy has several areas, all their positions go into this one area
- The paste buttons in the neuron Quick Connect windows take the same text, see [Mapping Connections](mapping_connections.md)

**Voxel Selection Capture**: turn it on with **Inspect > Voxel Selection Capture**. The panel at the bottom right lists the neurons you have picked, from one or several areas, and has a copy button. It needs at least two neurons. **Ctrl+C** works without the panel, also for one. Close it with **X** or the same menu entry.

**Area Firing Recorder**: collects the neurons that fire, instead of the ones you pick.

1. Turn it on with **Inspect > Area Firing Recorder** and select one or more areas
2. Click **Start Recording**
3. Click **Stop + Copy**. Every neuron that fired is now on the clipboard, each one once

The text looks like this. Coordinates count from 0 inside each area:

```json
{
  "area_count": 1,
  "total_voxel_count": 2,
  "by_cortical_id": { "area_id_1": [[0, 0, 0], [1, 0, 0]] },
  "areas": [
    {
      "cortical_id": "area_id_1",
      "friendly_name": "Vision",
      "voxel_count": 2,
      "voxels": [[0, 0, 0], [1, 0, 0]]
    }
  ]
}
```

## Tidying Up a Circuit

**Everything at once**

1. Open the circuit in its own tab
2. Press **Ctrl+A**
3. Press **S**, then **X**, **Y** or **Z**, then **0**

All areas go onto one sheet with even gaps, and none overlap:

- **S Z 0**: an upright sheet, seen from the front
- **S X 0**: an upright sheet, seen from the side
- **S Y 0**: a flat sheet on the floor

What was left stays left, and what was above stays above. Circuits inside the circuit move as one block. **Escape** cancels after **S**. The same is under **Edit > Organize Selection**.

**A few areas**: select at least two areas of one circuit, right-click and choose **Arrange**.

- **Align** gives them all the lowest X, Y or Z of the group
- **Distribute** needs three or more. The outer two stay, and the rest get even gaps

Core areas cannot be organized or arranged. In the view of the whole brain, circuits stay where they are too.

## What Stands Where

**Areas placed far away.** With **Compact** on in the status bar, areas that are very far away are drawn close to the rest. Only the picture changes. The position in the properties panel is the real one. **Edit > Apply Compact Layout** makes the picture real.

**Core areas.** Every brain has seven: Brain Power, Death, Pain, Pleasure, Fear, Hope and Fatigue. Brain Power is always in the main view. The others appear when they have a connection, or when you choose them under **Add > Core Area**. The search finds the others too.

**Inputs and outputs of a robot or program** stand in the main view on a plate: under its name when the program gives FEAGI a permanent ID, otherwise on **Unused** until something is connected to them. Then they move to the circuit that uses them.

**Inputs and outputs without a robot or program.** If a circuit is connected to them, they stand at that circuit, or at the one with the most connections to them. The areas of one unit stay together, such as all nine of segmented vision. Without a circuit they stand together under the name **Unused**, or **Inputs and Outputs** when some are connected to each other. Click that name and then **Open in 3D Tab** to see them in their own tab.

## Undo and Redo

- **Ctrl+Z** takes back the last change to the brain, **Ctrl+Y** or **Shift+Ctrl+Z** does it again
- It covers settings, moves, connections, connectivity rules, and adding or deleting areas and circuits
- One drag, one arrange or one deletion of several things is one step
- BV keeps up to 50 steps. They are gone when another brain is loaded
- In a text field, **Ctrl+Z** only changes the text

What does not come back:

- **What was learned.** A restored area has its settings and connections, but not its learned weights
- **Classifiers**, and a deletion that takes a modulator along. The question before the deletion says when it cannot be undone
- A restored area gets a new Cortical ID
