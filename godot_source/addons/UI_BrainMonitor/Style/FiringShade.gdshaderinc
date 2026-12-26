const float CELL_PER_VOXEL = 1.25; // UI_BrainMonitor_FiringAnchor.VOXEL_SIZE is 0.8 of the cell
const float BACK_SHADE = 0.55; // of the last layer as shown on screen, the first is 1. As in the BV before this one

// depth: 0 in the first layer (z = 0), 1 in the last. An area of one layer is always at 0.
float layer_shade(float depth) {
	return mix(1.0, BACK_SHADE, clamp(depth, 0.0, 1.0));
}
