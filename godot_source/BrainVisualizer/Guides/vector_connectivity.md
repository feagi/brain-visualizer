# Vector Connectivity

A vector rule is a list of steps `[dx, dy, dz]`. Every source neuron connects to the neuron that many steps away from its own place in the destination area.

| Step | Connects to |
|---|---|
| `0, 0, 0` | The same place |
| `1, 0, 0` | One step along +X |
| `-1, 0, 0` | One step along -X |
| `0, 0, 1` | The next layer along Z |

Several rows add up: `1, 0, 0` and `-1, 0, 0` together connect to both neighbors. If a step leads out of the area, that connection is not made.

A row is a step, not a coordinate. For a rule such as "only X 1 to 98", use a [pattern](pattern_connectivity.md).

## Visual editor

The visual editor shows the steps as cells on a grid, one Z slice at a time. The cross marks the center `(0, 0)`: a cell two to the right of it is the step `2, 0`.

- **Click a cell** to add or remove that step
- **Z < >** moves between slices. Each slice has its own cells
- **Grid − / Grid +** shows fewer, larger cells or more, smaller ones. Cells outside the visible grid are kept, and a note counts them
- **Rotate** turns the slice 90° around the center
- **Shrink / Enlarge** halves or doubles each cell's distance from the center. Cells right beside the center stay where they are when you shrink
- **Copy slice / Copy all / Paste** also work between rules. Paste adds to what is there
- **Clear** empties the slice
- **Undo / Redo** go through your changes since you opened the editor

After a click inside the editor these keys work: **Ctrl+Z**, **Ctrl+Y**, **Ctrl+C** (slice) and **Ctrl+V**.

**Save** writes every slice back to the rule. **Cancel** drops all changes.
