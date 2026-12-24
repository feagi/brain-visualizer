# UI Controls

Brain Visualizer provides flexible interface controls to customize the appearance and scale of the application. This guide covers all UI customization options to optimize your workflow.

## UI Scaling

The interface scale affects all UI elements including text, buttons, windows, and panels.

### Choosing a Size

Open **View**, then **Interface Size**. **Automatic** follows the display scale set in your system. The other entries are fixed sizes. A change applies at once.

### Scale Persistence

- Your chosen scale is remembered between sessions
- Applies to all windows and UI elements
- Consistent across different views

## Theme System

### Current Theme

Brain Visualizer currently uses:
- **Dark Theme**: Default and recommended
- Dark backgrounds reduce eye strain
- High contrast for readability
- Professional appearance

### Theme Components

The theme affects:
- **Background Colors**: Window and panel backgrounds
- **Text Colors**: All text and labels
- **Accent Colors**: Highlights and selections
- **Button Styles**: All interactive elements
- **Panel Styles**: Window frames and separators

## The Window

**Menu bar (top):** **File**, **Edit**, **Add**, **View**, **Inspect** and **Help**, then undo, redo and download, which writes the brain to a file like **Save** does. Next to them is the title of the brain. Click it to change it: the next save then suggests it as the name of a new file, and the file under the old name stays as it is. A `*` after the title means there are changes that are not saved.

- **File**: open, save, change history and settings
- **Edit**: undo and redo, find, select all, duplicate, rename, delete, organize the selection, **Apply Compact Layout**, connectivity rules and modulators
- **Add**: input, output, interconnect and memory areas, circuits, classifiers, connectivity rules and modulators. **Ctrl+Shift+A** opens this menu at the pointer, and **Ctrl+Shift+R** starts a new connectivity rule. Interconnect and memory areas go inside a circuit, so open one first
- **View**: camera sides, scroll speed, split view, the panels, the circuit schematic, camera animations and interface size
- **Inspect**: the voxel, memory and cortical inspectors
- **Help**: this guide and the keyboard shortcuts

**Explorer (left):** a search field and a tree of everything in the genome. Circuits come first, with their areas inside them. Inputs, outputs and core areas have their own groups. Connectivity rules are under **Edit > Connectivity Rules**.

- **Click** selects an area or circuit. What you select in 3D is selected here too
- **Double-click** moves the view to an area, or opens a circuit in its own 3D view
- **Right-click** opens its quick menu
- **O** shows or hides the explorer
- The list beside the search field picks which areas to show: **All**, **Firing**, **Inhibited**, **No Input**, **No Output** or **Learning**. See [Search](navigation.md#search)

**Properties (right):** the properties of the selected area. **N** shows or hides them. While they are hidden, the properties button of the quick menu opens them as a window that you can move and close, and that stays on its area when you select something else. See [Cortical Area Details](cortical_area_details.md).

**Status bar (bottom):** switches for **Circuit Contents**, **Compact**, **Connections** and **Firing Chain**, the number of areas, neurons and synapses, the **Burst Rate**, frames per second, and whether FEAGI is connected. A narrow window leaves out some of these.

**Compact** only changes how the view draws areas: it closes big empty gaps, and the genome keeps its positions. With it off, connection lines pass over the back walls of circuits. To make the genome match what you see, open the circuit and choose **Edit > Apply Compact Layout**. Ctrl+Z puts everything back. The item is grey when nothing would move.

**Floating windows** stay below the menus. One that is too tall for the screen scrolls inside.

Drag the edge of a panel to change its width. Drag it all the way to the side of the window to close the panel. A round arrow button then appears there and brings the panel back.

### Tab Bars in Split View

- Shown only while the pointer is on that tab. A menu opened from the bar stays up until it closes
- Circuits, Interconnect Areas, and Memory Areas, in that order. A tab opened on the main circuit also shows Inputs and Outputs
- Hover a title to open its list. Choosing an entry moves the view to it. **Add new** creates one, and the square info button to its left opens the guide

## Windows and Panels

### Window Management

**Moving Windows:**
- Click and drag title bar
- Position anywhere on screen
- Windows remember positions

**Resizing Windows:**
- Drag window edges (if resizable)
- Or corners for two-axis resize
- Some windows have fixed size

**Closing Windows:**
- Click **X** button in title bar
- Or press Escape (also deselects voxels and cortical areas)
- Can reopen from menus

### Window Types

**Modal Windows:**
- Block interaction with other elements
- Must complete or cancel
- Used for critical operations

**Non-Modal Windows:**
- Float above main interface
- Can interact with main view
- Can have multiple open simultaneously

**Panels:**
- Integrated into main interface
- Cannot be closed individually
- Part of main layout

### Z-Order (Window Layering)

Windows stack on top of each other:

**Bring to Front:**
- Click anywhere on window
- Automatically comes to front
- Or use window manager functions

**Behind:**
- Click different window to send current to back
- Or close to remove from stack

## Display Settings

Access via **Options** → **Display**:

### Visualization Options

**Grid Floor:**
- Show/hide reference grid in Brain Monitor
- Helps with spatial orientation
- On by default

**Connection Lines:**
- Always show
- Show on hover only
- Never show
- Affects performance

**Activity Rendering:**
- Quality level (Low/Medium/High)
- Affects visual fidelity and performance
- Balance quality vs. speed

**Transparency:**
- Transparent cortical volumes
- See-through effects
- Visual clarity options

### Performance Options

**Frame Rate Cap:**
- Limit maximum FPS
- Reduce power consumption
- Smoother vs. performance trade-off

**VSync:**
- Synchronize with monitor refresh
- Reduce screen tearing
- May increase input latency

**Anti-Aliasing:**
- Smooth edges
- Better visual quality
- Performance impact

## Accessibility Features

### Text and UI

**Large UI Scale:**
- Use larger scale settings
- Improves readability
- Better for vision impairment

**High Contrast:**
- Dark theme provides good contrast
- Clear text on backgrounds
- Easily distinguishable elements

### Interaction

**Keyboard Navigation:**
- Most operations have keyboard shortcuts
- Reduces mouse dependency
- Faster workflow

**Click Targets:**
- Buttons and controls have adequate size
- Easy to click/select
- Touch-friendly

## Workspace Layouts

### Single View

- One main panel showing Circuit Builder or Brain Monitor
- Full screen real estate for one view
- Simple and focused

### Split View

- Two panels side-by-side or top-bottom
- Circuit Builder + Brain Monitor
- Best for active work

See [Split View](split_view.md) for details.

### Tab System

- Multiple tabs in each panel
- Switch between different regions
- Keep multiple views accessible

### Multi-Window

- Drag tabs out to separate windows
- Position on multiple monitors
- Ultimate flexibility

## Customizing Your Workspace

### For Large Displays

**Recommendations:**
- Medium or Large UI scale
- Split View with 50/50 ratio
- Multiple tabs open
- Vertical split (side by side)

### For Small Displays

**Recommendations:**
- Small UI scale to maximize content
- Single view or heavily asymmetric split
- Minimize open windows
- Use the explorer for navigation

### For Presentations

**Recommendations:**
- Large or Very Large UI scale
- Clean, simple layout
- Hide unnecessary panels
- Full screen mode (if available)

### For Development

**Recommendations:**
- Medium UI scale
- Split View for editing + monitoring
- Multiple tabs for different regions
- Developer options enabled

## Shortcuts and Quick Actions

### UI Shortcuts

- **Ctrl + F** (**Cmd + F** on macOS): Go to the search field. See [Navigation Basics](navigation.md)
- **Escape**: Deselect voxels and cortical areas. With nothing selected, close the current window or dialog. In the search field, Escape clears the search and leaves the 3D selection in place
- **K**: All keyboard shortcuts

## Performance Optimization

### Improve Responsiveness

**Close Unused:**
- Close windows not in use
- Close extra tabs
- Minimize background processes

**Reduce Visual Quality:**
- Lower activity rendering quality
- Disable global connection lines
- Reduce anti-aliasing

**Focus on Region:**
- Open specific circuits in 3D tabs
- Don't visualize entire large genome
- Work on subsystems

### Balance Quality and Speed

**High-End Systems:**
- Can use highest quality settings
- Multiple windows and tabs
- Complex visualizations

**Low-End Systems:**
- Reduce UI scale slightly
- Lower rendering quality
- Single view workflow
- Close unnecessary elements

## Troubleshooting

**"UI is too small to read"**
- Click **+** button repeatedly to increase scale
- Or use Options → Display → UI Scale
- Consider monitor/display settings

**"UI is too large, can't see everything"**
- Click **-** button to decrease scale
- Adjust window positions
- Consider using higher resolution

**"Buttons are unresponsive"**
- Check if a modal window is open
- Ensure genome is loaded
- Try clicking again or using keyboard
- Restart application if persistent

**"Windows won't stay where I put them"**
- Some windows reset on close
- Try leaving them open instead
- Position may not persist between sessions

**"Can't find a feature"**
- Check all menus
- Look in Options menu
- Use this Guide system to search
- Feature may be version-specific

**"Interface is laggy"**
- Reduce UI scale slightly
- Close unnecessary windows
- Check system resources
- Disable visual effects

## Tips for Efficient UI Usage

1. **Learn the Menus**: Each entry shows its shortcut
2. **Use Keyboard Shortcuts**: Faster than mouse for many operations
3. **Optimize Scale**: Find your comfortable size and stick with it
4. **Close When Done**: Don't leave many windows open
5. **Organize Workspace**: Position windows logically
6. **Use Dropdowns**: Quick access is faster than manual navigation
7. **Practice**: UI becomes second nature with use

## Related Topics

- [Getting Started](getting_started.md) - Initial interface tour
- [Split View](split_view.md) - Multi-panel layouts
- [Camera Controls](camera_controls.md) - View navigation
- [Quick Menu](quick_menu.md) - Context operations
- [Navigation Basics](navigation.md) - Finding your way

[Back to Overview](index.md)
