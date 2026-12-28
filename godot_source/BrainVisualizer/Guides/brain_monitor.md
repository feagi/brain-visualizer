# Brain Monitor

The Brain Monitor is the 3D view. Every area is a box of voxels, and neurons turn red when they fire. To move around, see [Camera Controls](camera_controls.md). To select and fire neurons, see [Navigation Basics](navigation.md).

## What You See

**Areas** are boxes with one cell per voxel. Only the neurons that fire turn red, so the red you see is the share of the area that fires. From far away, a single firing neuron is drawn a little larger so that you can find it.

**Circuits** are plates with a frame. Double-click one to open it in its own tab.

**Names** show in a circuit's own view wherever there is room. Zoom in to see more of them. In the view of the whole brain a label counts the areas, such as "6 input areas", and names appear for the area under the pointer, for selected areas, and for areas connected to those. **View > All Area Names** names areas there too, wherever a name fits.

**Teal arrows** point into an input, **purple arrows** point out of an output.

**The small cube** at the bottom right shows where X, Y and Z point. Click a face or a letter to look from that side.

## Connection Lines

Rest the pointer on an area to see its connections.

| What you see | What it means |
|---|---|
| Line gets brighter, ends in an arrow | The direction the signal goes |
| Flat bar instead of an arrow, red | Inhibits |
| Light gray | Excites |
| Dotted | Into a memory area (episodic) |
| Dashed | Plastic: it can learn |
| Dash and dot | Associative memory, or two areas that learn from each other |
| Small plus or minus | Has a reward or punishment |
| Streaks along the line | The source fires now. Green excites, red inhibits, yellow is memory |

If two areas are joined by a connection that excites and one that inhibits, you see two lines.

**To edit a connection**: hold **Shift** over an area. The lines stay, and each has a number: how many mappings it stands for. Click the number to open the [Mapping Editor](mapping_connections.md#mapping-editor). With more than 60 lines, only the 60 nearest to the pointer have a number.

**Many connections**: lines become thin and see-through, and lines that go the same way run together in a bundle. Point at an area or select it to bring out its own.

**All connections**: turn on **Connections** in the status bar, or press backtick.

**Firing Chain** in the status bar shows only the connections that carry firing now: both areas fire, and the connection does more than inhibit. Select an area to see just the chain that leads to it and on from it.

## Why a Neuron Fires

Select one neuron, in 3D or in the **Neurons** section of the properties. Below the grid you then read:

- One line that says why it fired or stayed silent
- Its **Membrane Potential** and **Firing Threshold**
- **Inputs**: the areas that feed it, how many synapses each has on it, and how much they add when they all fire. A minus means the area inhibits. Rest the pointer on an amount to see how it is made up. "From" before an amount means that the source sends its own charge and has not fired yet, so BV reckons with its threshold. Click an area to go there

## Moving and Resizing

1. Right-click the area and choose the relocate or resize button
2. Drag an arrow or handle
3. Press **Enter** or click the tick. **Escape** or the cross cancels

You can also type the numbers in the properties panel. Where an area stands does not change how it works. Its size does: it sets how many neurons there are.

## One Area Alone

**Shift+Ctrl** and click an area to see it in a small window. Left-drag tumbles it, right-drag rolls it, and the wheel zooms. Drag the bottom right corner to resize the window. **Ctrl** and **1**, **2** or **3** and click looks at the XY, XZ or YZ side. **Shift** and click picks neurons. Click anywhere else to close it.

## If Something Is Wrong

**Nothing fires**

- Is the **Neural step rate** in the status bar above 0?
- Do the areas have connections coming in? Choose **No Input** in the list beside the explorer's search field
- Does the source fire? Pick some of its neurons and press **Space**
- Select a neuron that should fire and read why it stays silent

**Everything fires all the time.** Look for areas that excite themselves or each other in a loop. Raise the **Firing Threshold**, or add an inhibitory connection.

**An area is not where you look for it.** Press **Ctrl+F**, type its name, press **Enter**.

**It is slow.** Turn off **Connections**, press **1** to hide the other views, or lower the **Neural step rate**.
