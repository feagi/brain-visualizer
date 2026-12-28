# UI Controls

What is in the menus, the panels, the status bar and the settings.

## Menus

| Menu | What is in it |
|---|---|
| **File** | New Project, Open..., Open Example, Save, Save As..., Change History, Settings... |
| **Edit** | Undo, Redo, Find, Select All, Duplicate, Rename..., Delete..., Organize Selection, Apply Compact Layout (gray when nothing would move), Connectivity Rules..., Modulators |
| **Add** | Circuit, Ready-Made Circuit..., Input Area..., Output Area..., Interconnect Area, Memory Area, Core Area, Classifier, Connectivity Rule..., Modulator... |
| **View** | Camera views, split, Circuit Builder, panels, All Area Names, Circuit Schematic, Camera Animations..., Interface Size, Scroll Speed |
| **Inspect** | The inspectors, Voxel Selection Capture, and Area Firing Recorder |
| **Help** | This guide, and Keyboard Shortcuts |

Beside the menus are undo, redo and save, and the name of the project. Click the name to change it. A `*` means there are changes that are in no file yet.

**N new changes** at the right end appears when something changed the brain and you have not looked yet. It opens **Change History**: when, who and what, for this session.

## Text Size

**View > Interface Size** makes everything larger or smaller. **Automatic** follows your screen.

## Side Panels

- **O** shows or hides the explorer, **N** the properties
- Drag the edge of a panel to change its width, or drag it shut. A round arrow button brings it back
- BV remembers the widths, and where you left each window

## Status Bar

A narrow BV window leaves some of these out.

- **Circuit Contents**: shows the areas inside the circuits in the main view
- **Compact**: draws areas that are very far away close to the rest. It does not change the brain
- **Connections**: shows every connection, not only those of the area under the pointer. Backtick does it for the view under the pointer
- **Firing Chain**: shows only connections that carry firing now
- What the pointer is on, and how many neurons and synapses the brain has
- **Neural step rate**: steps per second. Type a number and press **Enter**. Fast brains need more computing power
- FPS, and whether BV is **Connected** to FEAGI

## Inspectors

Open them in the **Inspect** menu. **Escape** stops one.

- **Connection Inspector**: the same as **Connections** in the status bar
- **Voxel Inspector**: the neurons in one voxel: charge, threshold, and their synapses
- **Memory Inspector**: the short-term and long-term neurons of a memory area
- **Cortical Inspector**: sliders for the firing and signal settings of one area. A slider changes the brain at once. Core areas can only be read

For one neuron it is quicker to select it and read the properties panel, see [Brain Monitor](brain_monitor.md).

## Circuit Schematic

**View > Circuit Schematic** shows the whole brain as one flat diagram. You cannot edit in it.

- Double-click a circuit to open it in place. Click its header to close it. **Show all** and **Hide all** do this for all circuits
- Rest the pointer on an area to light up everything before and after it
- **Filter areas or circuits** finds names
- **Shift** and click shows an area in the 3D view
- **Export** saves a PNG image, a JPG image or a PDF document

## Settings

**File > Settings...** has two tabs. **Accept** keeps your changes, **Cancel** drops them.

- **General**: the version, **Interface Size**, and **Advanced Mode**, which shows more settings in the properties panel
- **Network**: the addresses BV uses. You can only read them

## Windows

Drag a window by its title. **Escape** closes the front one.
