# How firing is drawn

One record of what is firing, one draw call per 3D scene.

1. A transport (WebSocket, shared memory, zenoh) hands **every** burst to `FEAGIVisualizationSink.ingest_packet`, not only the newest one.
2. The sink passes the packet to `FeagiFiringStore` (Rust, `firing_store.rs`; the logic and its tests are in `firing_activity.rs`). The store remembers in which burst each voxel last fired. The new feagi-core streams one bit per voxel instead: `BitFrameDecoder` hands each area's bits to the store (`push_bits`).
3. Every drawn copy of an area has a `UI_BrainMonitor_FiringAnchor`. It tells the store where the area sits, and only again when the area moves, is resized, hidden or shown.
4. Each 3D scene has one `UI_BrainMonitor_FiringField`, a MultiMesh. Once per screen frame it asks the store for the voxels to show. When nothing changed, nothing is uploaded.

A voxel shows while it belongs to the newest burst, and for at least 50 ms after it fired. The first rule keeps slow burst rates exact. The second keeps one firing visible when a burst is shorter than a screen frame.

Power, memory, fatigue-style and classifier-stamp areas have their own animation. They have no anchor and are told through `AbstractCorticalArea.BV_notify_firing`.

The Rust extension must be rebuilt for every platform after a change to the store. Without it, firing voxels are not drawn and BV logs a warning.
