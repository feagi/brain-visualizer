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

1. Connect a robot with a camera and four motors. The [MuJoCo rover](https://github.com/feagi/embodiment-controllers/tree/main/simulators/mujoco) fits this brain and drives to a lamp. Without a robot, select **vision_ML** and fire some of its neurons with **Space**.
2. Watch `turn_left` fire, and then the motor areas.
3. Select `turn_left` and look at its connections.

Motors 1 and 2 are on the left, 3 and 4 on the right. If your robot turns the wrong way, connect **vision_ML** to `turn_right` and **vision_MR** to `turn_left`.

## Make it yours

- Change the firing threshold of the vision areas. At 180 only bright things count. Lower it for a dark room.
- Delete `backward` if the robot should never reverse.
- **File > Save** asks where to keep your copy. The example itself does not change.
