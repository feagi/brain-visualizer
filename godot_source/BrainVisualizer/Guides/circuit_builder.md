# Circuit Builder

The Circuit Builder is the 2D view of one circuit. Areas and circuits are boxes, connections are lines. Inputs of a box are on its left, outputs on its right.

Show it with **View > Show Circuit Builder**. To open a circuit in it, right-click the circuit and choose **Open Circuit in 2D (Circuit Builder)**.

## Moving Around

- **Move the view**: left-drag on empty space, or middle-drag
- **Zoom**: wheel, two-finger scroll, pinch, or the **-**, **1** and **+** buttons
- **See everything**: right-click empty space and choose **Fit All**
- **Open a circuit**: double-click its box. A classifier does not open

## Selecting and Moving Boxes

- **Click** selects. **Ctrl** or **Shift** and click adds
- **Shift** and drag selects everything in a rectangle. **Ctrl** and drag adds it to the selection
- **Drag** a box to move it. All selected boxes move together. The place is saved, and **Ctrl+Z** takes it back
- **Arrange...** puts all boxes in order: inputs left, outputs right. Right-click empty space for it, or use the **Edit** menu

The place in 2D and the place in 3D are separate. Moving a box here does not move the area in 3D.

## Adding

Right-click empty space and choose **Create Cortical Area** or **Create Circuit**. The new object goes into this circuit.

## Connecting

1. Drag from the port on the right of one box to the port on the left of another
2. The **Mapping Editor** opens. Choose a rule and click **Set Mapping**

If you drop it on a classifier, **Quick Connect** opens instead.

**An area to itself**: such a connection has no line. It is a row in the box. Click the row to edit it.

**Edit or remove a connection**: click the number on its line. Far zoomed out, numbers and the rows in the boxes are hidden. Zoom in to see them. The number says how many mappings the line stands for. See [Mapping Connections](mapping_connections.md).

## Colors and Lines

The **Key** button at the bottom left shows what every color and line means:

| Line | Meaning |
|---|---|
| Light gray | Excites |
| Red | Inhibits |
| Sand | Episodic, into a memory area |
| Dashed | Plastic: it can learn |
| Dashed and wavy | Associative memory |
| Fainter | Partial: it came with an imported circuit and is not a real connection yet |

One line stands for all mappings between two boxes. It is sand if all of them are episodic, red if any of them inhibits, and dashed if any can learn. In 3D, mappings that excite and mappings that inhibit get a line each.

## If Something Is Wrong

- **An area is missing**: it is in another circuit. Find it with **Ctrl+F**
- **You cannot delete a line**: click its number and remove the mappings there
