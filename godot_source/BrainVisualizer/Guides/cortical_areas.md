# Cortical Areas

A cortical area is a block of neurons. Its size is given in voxels along X, Y and Z, with one neuron per voxel unless you change that. Areas do nothing on their own: they work through the [mappings](mapping_connections.md) between them.

| Kind | What it is for |
|---|---|
| Input (IPU) | What a sensor or camera sends into the brain |
| Output (OPU) | What a motor, screen or speaker reads from the brain |
| Interconnect (Custom) | The working areas in between |
| Memory | Learns patterns and recognizes them again |
| Core | Built into every brain, such as Brain Power and Pain |

## Creating Cortical Areas

**An input or output**

1. Choose **Add > Input Area...** or **Add > Output Area...**
2. Pick a template, such as Simple Vision or Rotary Motor
3. Set **Device Count**, **Unit Index** and **Location**. **Advanced** has the size of one device
4. Click **Add**

Faster: press **Shift+A** and type what you need, such as `camera`, `microphone` or `servo`. **Enter** takes the marked row.

A connected robot or program usually brings its own inputs and outputs, so you do not have to add them.

**An interconnect or memory area**

1. Open a circuit. These areas go inside one
2. Choose **Add > Interconnect Area** or **Add > Memory Area**. The area is there at once, one neuron large, and selected
3. Change its name, size and place in the panel on the right. Or press **F2** for the name, and drag the arrows in the 3D view

To set the name, size and place before it is made, right-click empty space in the Circuit Builder and choose **Create Cortical Area**.

**A copy**: press **Ctrl+C** and **Ctrl+V**. For more choices, select the area and press **Ctrl+D**. **Copy Connections** decides whether the copy gets the same connections. Only interconnect and memory areas can be copied.

To change an area later, select it. Its settings are in the panel on the right, see [Cortical Area Details](cortical_area_details.md).

## Input and Output Settings

- **Device Count**: how many of the same device, for example 4 motors. Each one adds its width along X. Height and depth stay
- **Unit Index**: tells units of the same kind apart. It must match what the robot or program uses
- **Data Type**, **Frame Mode**, **Positioning**: how a value becomes firing. The robot or program must use the same
- **Advanced**: width, height and depth of one device. What the template fixes cannot be changed

**How a number becomes firing**

- **Linear**: one neuron fires along Z, and its place is the value. Z 0 is the top of the range, the last Z the bottom. More depth means finer steps
- **Fractional**: several neurons along Z fire together. Z 0 is worth a half, Z 1 a quarter, Z 2 an eighth, and so on. Their sum is the value
- **Unsigned** values go from 0 to 100%. **Signed** values go from full forward at Z 0, through zero in the middle, to full reverse at the last Z. Some templates use two columns instead, one for plus and one for minus
- **Absolute** is the value now. **Incremental** is a change, with one column for more and one for less
- **Pictures**: X and Y are the pixel, from the top left. Z is the color channel. How strongly a neuron fires is the brightness

## Types of Cortical Areas

Sizes are the defaults for one device: X x Y x Z.

### Input Processing Unit (IPU)

An input is where the outside world enters the brain.

| Template | Size | Use it for |
|---|---|---|
| Simple Vision | 128 x 128 x 3 | A camera or screen, as one picture |
| Segmented Vision | center 128 x 128 x 3, eight others 32 x 32 x 1 | A camera with a sharp center and coarse edges, in nine areas |
| Depth Map | 64 x 64 x 1 | A depth camera. Firing strength is the distance. No firing means no reading |
| Object Segmentation | 32 x 32 x 1 | Labels per pixel from a vision program. Firing strength stands for the class |
| Audio Input | 513 x 16 x 1 | A microphone. X is the pitch, firing strength the loudness |
| MIDI Input | 128 x 1 x 1 and 5 x 1 x 10 | A MIDI keyboard or controller |
| Text Input (English) | 1 x 1 x 16 | Text, one token per burst. Each Z is one bit |
| Count Input | 1 x 1 x 10 | One amount, such as a score |
| Infrared, Proximity, Shock, Battery | 1 x 1 x 10 | One reading from a sensor |
| Force Sensor | 1 x 1 x 20 | One force reading |
| Servo Encoder | 1 x 1 x 20 | Where a joint really is |
| Analog GPIO Sensor | 8 x 8 x 1 | Analog pins. Raise the depth, because depth 1 has only one step |
| Digital GPIO Sensor | 1 x 1 x 1 | A switch. Firing means on |
| Raw IMU | three times 6 x 1 x 10 | Acceleration, rotation and magnetic field, each in its own area |
| Smart IMU | 8 x 1 x 10 | An orientation the device has worked out (w, x, y, z) |
| Cartesian Position Sensor | 3 x 1 x 100 | A position in space: x, y, z |
| Miscellaneous Input | 8 x 8 x 1 | Anything else. You decide what each neuron means |

### Output Processing Unit (OPU)

An output is what the outside world reads from the brain.

| Template | Size | Use it for |
|---|---|---|
| Rotary Motor | 1 x 1 x 9 | A wheel or propeller. Z 0 is full forward, the middle stops, the last Z is full reverse |
| Positional Servo | 1 x 1 x 20, and one area for the speed limit | A joint that goes to a position |
| Muscle Activation | 1 x 1 x 20 | A muscle, from 0 to 100% |
| Gaze Control | 8 x 8 x 1 and 1 x 1 x 10 | Where a camera looks, and how wide |
| Simple Vision | 128 x 128 x 3 | A picture |
| Image Enhancements | 3 x 1 x 10 | Difference, brightness and contrast of a camera picture |
| Object Segmentation | 32 x 32 x 1 | A class for each pixel |
| Pose Estimation | 64 x 64 x 17 | Joints of a body in a picture. Each Z is one joint |
| Audio Output | 513 x 16 x 1 | Sound, laid out like Audio Input |
| MIDI Output | 128 x 1 x 1 and 5 x 1 x 10 | A MIDI instrument |
| Text Output (English) | 1 x 1 x 16 | Text, laid out like Text Input |
| Count Output | 1 x 1 x 10 | One amount |
| Spatial Pointer | 3 x 1 x 10 | A position in space: x, y, z |
| Angular Pointer | 3 x 1 x 10 | A direction: yaw, pitch, roll |
| Miscellaneous Output | 8 x 8 x 1 | Anything else. The reading program decides what it means |

When nothing fires, motors, servos, counts and absolute pointers keep their last value. A muscle relaxes, audio goes silent, and text sends nothing. So to stop a motor, make its middle neuron fire.

### Exact Encodings

For writing your own connector. An output is read with the same layout that an input is written with.

- **Pictures**: the origin is the top left. Firing strength is the brightness of that channel
- **Segmented Vision**: all nine areas are pictures cut from the same frame
- **Depth Map**: firing strength is the distance, from just above 0 up to 1. Strength 0 means there was no reading, not "very near"
- **Object Segmentation**: firing strength is (class number + 1) divided by the number of classes. Strength 0 means no label
- **Text**: one token per burst, at X 0, Y 0. Z 0 is the highest bit. The bits are the token number plus one, so silence means "no token" and not token 0
- **Sound**: X runs from 0 Hz to half the sample rate, one column per frequency step. Y is the phase. With one row there is only loudness. Firing strength lies between the lowest and highest loudness, in decibels, that the device was registered with. If several phase rows fire in one column, the strongest counts
- **Fractional numbers**: for zero, only the last Z fires
- **Two-column axes** (Raw IMU, Smart IMU): the first column of each axis is the positive amount, the second the negative
- **Incremental pointers and image enhancements**: six columns, one for more and one for less per axis. No firing means no change
- **Incremental servo**: two columns, one per direction
- **Angular Pointer, absolute**: Z 0 is +1, the last Z is -1, the middle is the center
- **Pose Estimation**: the cluster that fires in a Z layer is where that joint is, from 0 to 1 across the area. Its average firing strength is how sure that is. No cluster means the joint was not found
- **Spatial Pointer, absolute** and **Cartesian Position Sensor** use the same units, so a command and a measurement can be compared

### Memory

A memory area looks at which neurons of its source areas fire. A new pattern makes a new neuron, and that neuron fires each time the pattern comes back. A memory that does not come back fades. One that comes back often enough becomes long-term and stays.

**Initial Neuron Lifespan** is how many bursts a new memory lasts, **Lifespan Growth Rate** what each return adds, and **Longterm Memory Threshold** the lifespan from which it stays for good. With 0 nothing is remembered. With BV's first values, a pattern stays for good after it came back twice.

Connecting an interconnect area to a memory area adds an area whose name ends in **_twin**. The memory replays there what it recognizes. You cannot fire its neurons yourself.

Connect the source area to it with **Quick Connect**. An interconnect area has one rule for this, **Episodic Memory**. How long memories last is set in the properties panel.

### Custom (Interconnect)

An interconnect area passes signals on, combines them or holds them back. What it does depends on its settings and connections.

### Core

Every brain has seven core areas: Brain Power, Death, Pain, Pleasure, Fear, Hope and Fatigue. They cannot be added, deleted or resized. **Add > Core Area** shows one that is not in view.

**Brain Power** fires on its own, at every burst. Connect it to an area that should be driven all the time.

## Modulators

A modulator changes neurons or connections while its trigger area fires. The trigger is an area of one neuron that is made with the modulator. Connect something to it to switch the modulator on.

**Add one**

1. Choose **Add > Modulator...**
2. Choose what it acts on: **Mappings** or **Areas**
3. Pick a type
4. Set **Name**, **Strength**, **Lasts** (how many bursts it works after its trigger fires) and **Cooldown** (how many bursts it then waits)
5. **Advanced** has **Graded**: the effect grows with the charge of the trigger neuron
6. Create it, then follow **Next steps**: connect something to the trigger, and choose which mappings or areas it acts on

To choose, use the **Modulators** column in the [Mapping Editor](mapping_connections.md#mapping-editor) for a mapping, and the **Modulators** section of the properties panel for an area.

| Acts on mappings | What it does |
|---|---|
| Reward / punishment | Teaches: a reward strengthens what was just active, a punishment weakens it |
| Gain | Makes the signal stronger or weaker |
| Gate | Lets the signal through only while the gate is open |
| Learning rate | Makes learning faster or slower |

| Acts on areas | What it does |
|---|---|
| Firing threshold | Makes neurons harder or easier to fire |
| Leak | Makes charge drain faster or slower |
| Firing probability | Changes the chance that a ready neuron fires |
| Memory formation | Forms fewer new memories, or none. Old ones still work |
| Memory freeze | Holds the memories as they are |
| Memory capture | Records what happens as memories |
| Memory forget | Fades memories |

If several modulators act on the same thing, their effects multiply. Rewards add up instead, and of several gates the strongest counts.

To change one later, choose it under **Edit > Modulators** or in the explorer. Its window also shows what triggers it and what uses it.

## If Something Is Wrong

- **"This name is already taken!"**: choose another name
- **Interconnect Area is gray**: open a circuit first
- **The size cannot be changed**: the template fixes it
- **The area never fires**: see [Brain Monitor](brain_monitor.md)
