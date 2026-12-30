# Example: Drive Toward Light

This brain steers a robot with a camera and four motors toward the brightest thing it sees. Open it with **File > Open Example**.

## What it does

The camera picture is split into nine parts. Five of them decide where to go:

| Bright part of the picture | Area that fires | What the robot does |
|---|---|---|
| Middle or top middle | `forward` | All motors forward |
| Bottom middle | `backward` | All motors backward |
| Middle left | `turn_left` | Left motors backward, right motors forward |
| Middle right | `turn_right` | Left motors forward, right motors backward |

Each motor has two areas, `FW` and `BW`. **Motor Output** has one column per motor: its first voxel is full speed forward, its last is full reverse. If both fire, the motor stops.

## Try it

1. Open **Drive Toward Light** in the explorer on the left and click **vision_ML**. Without a robot you have to choose neurons yourself: in the **Neurons** section of the properties panel, drag a rectangle over some cells of the grid.
2. Press **Space** to fire them once, or **Shift+Space** to fire them again and again until you press **Space** again.
3. Watch `turn_left` fire, and then the motor areas.
4. Point at `turn_left` in 3D to see its connections.

Nothing happens if you press **Space** with only the area selected. Neurons must be selected.

With a robot, connect one that has a camera and four motors. The [MuJoCo rover](https://github.com/feagi/embodiment-controllers/tree/main/simulators/mujoco) fits this brain and drives to a lamp.

Motors 1 and 2 are on the left, 3 and 4 on the right. If your robot turns the wrong way, connect **vision_ML** to `turn_right` and **vision_MR** to `turn_left`.

## Make it yours

- Change the firing threshold of the vision areas. At 180 only bright things count. Lower it for a dark room.
- Delete `backward` if the robot should never reverse.
- **File > Download** asks where to keep your copy. The example itself does not change.
