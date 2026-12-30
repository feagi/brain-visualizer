# Camera Animations

Save camera positions one after another and play them back as one smooth movement. Useful for a demo or a recording.

## Make an Animation

1. Choose **View > Camera Animations...**
2. Move the camera to the first position and click **Add Current Position**
3. Move the camera again and click **Add Current Position** again, as often as you like
4. Click **Launch Animation Controller**

- **Transition Time**: seconds from this position to the next. Set it before you add the position
- **Movement Interp** and **Rotation Interp**: how the camera moves and turns. They go for the whole animation, and count when you launch it
- **clear** removes all positions

**Number Saved Positions** counts what you have.

## Play It

The controller appears at the bottom right, and the window closes. Its buttons, from left to right:

- **Reset**: back to where the camera was before you launched
- **Play / Pause**: runs from the current position to the end. Pause leaves the camera exactly where it is
- **<** and **>**: one position back or forward, while it is not playing
- **X**: leave the controller. The camera goes back to where it was before

## Keep an Animation

The field **Exported Animation JSON** always holds the current animation. It is remembered until you close BV. To keep it longer, copy the text into a file. To use it again, paste it back into the field. You can also change it by hand: every position has `position`, `rotation` and `time`. If BV cannot read the text, it says "Unable to parse JSON!".

If **Launch Animation Controller** is gray, the field is empty.

See also [Camera Controls](camera_controls.md).
