# Camera Controls

This page is about the 3D view. For the 2D view, see [Circuit Builder](circuit_builder.md).

Keys work on the 3D view that the pointer is over, and not while you type in a field.

## Moving the Camera

| To do this | Mouse | Keys |
|---|---|---|
| Move sideways, up or down | Left-drag | **A** **D**, left and right arrow; **E** up, **Q** down |
| Move forward or back | Wheel | **W** **S**, up and down arrow |
| Turn in place | Right-drag | |
| Orbit | Middle-drag, or **Alt** and left-drag | |

- In an orbit you can let go of **Alt** once the drag has begun. On Linux, **Alt** and drag may move the BV window instead. Use the middle button there
- **Orbit** goes around the selected areas. With nothing selected it goes around the area in the middle of the screen, or the whole brain
- The **wheel** moves toward what is under the pointer, or straight ahead when nothing is there. Steps get smaller as you come close
- **Shift** with the wheel doubles the step. **Shift** with the movement keys is three times faster
- Zoom too fast or too slow? Choose another **View > Scroll Speed**

On macOS, use **Option** for **Alt**.

## Ready-made Views

| Key | View |
|---|---|
| **Home** | Everything, from the front |
| **T** / **B** | From the top / bottom |
| **F** | From the front |
| **L** / **R** | From the left / right |

The five side views show what is selected, or everything when nothing is. **View > Frame Selected** fits the selection.

To look along one axis at an area, hold **Ctrl** and **1**, **2** or **3** and click it. That gives the XY, XZ or YZ side.

The small cube at the bottom right of the view turns with the scene. Click a face to look straight at that side, or a letter to look along that axis. Drag it to turn the scene.

## Going to an Object

Double-click it in the explorer, or press **Ctrl+F**, type its name and press **Enter**. The camera moves to an area. A circuit opens in its own view.

Clicking an area in the 3D view selects it and opens the [quick menu](quick_menu.md). The camera stays where it is.

## Trackpad

- **Click and drag**: move sideways, up or down
- **Alt** (**Option**) and click-drag: orbit. Press the trackpad until it clicks and keep holding while you slide
- **Two-finger click-drag**: turn in place
- **Two-finger scroll up or down**, or **pinch**: forward or back. **Shift** doubles the scroll
- **Two-finger scroll left or right**: move sideways

BV does not react to touch screens.

Tapping cannot orbit, because a tap lets go at once. On macOS you can turn on three-finger drag instead: **System Settings > Accessibility > Pointer Control > Trackpad Options**, then **Use trackpad for dragging** and **Three Finger Drag**.

## If You Are Lost

- Press **Home** with the pointer over the view
- If the whole view flies when you type, click into the text field first
- If keys do nothing, move the pointer over the view and leave the text field with **Escape**

See also [Camera Animations](camera_animations.md) and the [Navigation Actions Reference](navigation_actions_reference.md).
