//! Godot side of [`FiringActivity`]: takes stream packets, fills a MultiMesh.

use crate::firing_activity::{area_id, AreaId, FiringActivity, Placement, FLOATS_PER_INSTANCE};
use feagi_serialization::FeagiByteContainer;
use godot::classes::multi_mesh::TransformFormat;
use godot::classes::MultiMesh;
use godot::prelude::*;

const MIN_CAPACITY: usize = 1024;

/// What is firing now in every cortical area. The visualization sink feeds it; each 3D scene draws it with one MultiMesh.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct FeagiFiringStore {
    activity: FiringActivity,
    container: Option<FeagiByteContainer>,
    instances: Vec<f32>,
}

#[godot_api]
impl FeagiFiringStore {
    /// Add or move one drawn copy of an area in `view`. `key` names the copy.
    /// `voxel_origin` is the world transform whose axes step from one voxel to the next, at the centre of voxel (0, 0, 0).
    /// `voxel_size` is the drawn voxel in voxel units. Returns false when the id or the transform cannot be used.
    #[func]
    fn place(
        &mut self,
        view: i64,
        key: i64,
        cortical_id: GString,
        dimensions: Vector3i,
        voxel_origin: Transform3D,
        voxel_size: Vector3,
    ) -> bool {
        let Some(area) = decode_id(&cortical_id) else {
            return false;
        };
        if !voxel_origin.is_finite() || !voxel_size.is_finite() {
            return false;
        }
        let axes = [
            voxel_origin.basis.col_a(),
            voxel_origin.basis.col_b(),
            voxel_origin.basis.col_c(),
        ];
        // FEAGI depth runs the other way, so the axes are usually mirrored. The voxel is symmetric: flip its own edge back
        // to keep its faces turned outward.
        let flip = if voxel_origin.basis.determinant() < 0.0 {
            -1.0
        } else {
            1.0
        };
        let size = [voxel_size.x, voxel_size.y, voxel_size.z * flip];
        let origin = voxel_origin.origin;
        let placement = Placement {
            area,
            origin: [origin.x, origin.y, origin.z],
            step: axes.map(|a| [a.x, a.y, a.z]),
            edge: std::array::from_fn(|i| {
                [
                    axes[i].x * size[i],
                    axes[i].y * size[i],
                    axes[i].z * size[i],
                ]
            }),
        };
        let dims = [dimensions.x, dimensions.y, dimensions.z].map(|d| d.max(1) as u32);
        self.activity.place(view, key, dims, placement);
        true
    }

    #[func]
    fn unplace(&mut self, view: i64, key: i64) {
        self.activity.unplace(view, key);
    }

    #[func]
    fn drop_view(&mut self, view: i64) {
        self.activity.drop_view(view);
    }

    /// Take one packet: a byte container holding firing data, or bare Type 11 data. Returns an error, empty when it worked.
    #[func]
    fn push_packet(&mut self, packet: PackedByteArray, now_ms: i64) -> GString {
        let bytes = packet.as_slice();
        let result = match bytes.first() {
            None => Err("the packet is empty".to_string()),
            Some(&11) => self.activity.push_burst(bytes, now_ms as u64),
            Some(_) => self.push_container(bytes, now_ms as u64),
        };
        GString::from(&result.err().unwrap_or_default())
    }

    /// The same for a decoder that hands over arrays: call `begin_burst` once, then this for each area.
    #[func]
    fn begin_burst(&mut self, now_ms: i64) {
        self.activity.begin_burst(now_ms as u64);
    }

    #[func]
    fn push_arrays(
        &mut self,
        cortical_id: GString,
        x: PackedInt32Array,
        y: PackedInt32Array,
        z: PackedInt32Array,
    ) -> bool {
        let Some(area) = decode_id(&cortical_id) else {
            return false;
        };
        let (x, y, z) = (x.as_slice(), y.as_slice(), z.as_slice());
        if x.len() != y.len() || x.len() != z.len() {
            return false;
        }
        self.activity.push_area(
            &area,
            (0..x.len()).map(|i| [x[i], y[i], z[i]].map(|v| v.max(0) as u32)),
        );
        true
    }

    /// The same for one bit per voxel: x first, then y, then z, lowest bit first. False when there are too few bytes.
    #[func]
    fn push_bits(
        &mut self,
        cortical_id: GString,
        bits: PackedByteArray,
        dimensions: Vector3i,
    ) -> bool {
        let Some(area) = decode_id(&cortical_id) else {
            return false;
        };
        let dims = [dimensions.x, dimensions.y, dimensions.z].map(|d| d.max(0) as u32);
        self.activity.push_bits(&area, bits.as_slice(), dims)
    }

    /// How many copies of areas the scenes draw.
    #[func]
    fn placed(&self) -> i64 {
        self.activity.placed() as i64
    }

    /// Neurons of one area that fired in the newest burst.
    #[func]
    fn firing_now(&self, cortical_id: GString) -> i64 {
        decode_id(&cortical_id).map_or(0, |id| self.activity.firing_now(&id) as i64)
    }

    /// Bring `mesh` up to date for `view`. Returns how many voxels it shows, or -1 when nothing changed.
    #[func]
    fn draw(&mut self, view: i64, mut mesh: Gd<MultiMesh>, now_ms: i64, timestep_ms: f64) -> i64 {
        if !self
            .activity
            .fill(view, now_ms as u64, timestep_ms, &mut self.instances)
        {
            return -1;
        }
        let shown = self.instances.len() / FLOATS_PER_INSTANCE;
        let mut capacity = mesh.get_instance_count() as usize;
        // Grow at once, shrink only when mostly unused, so the buffer is rarely reallocated.
        if capacity < shown.max(MIN_CAPACITY) || capacity > shown.max(MIN_CAPACITY) * 8 {
            capacity = shown.max(MIN_CAPACITY).next_power_of_two();
            mesh.set_instance_count(0);
            mesh.set_transform_format(TransformFormat::TRANSFORM_3D);
            mesh.set_use_colors(false);
            mesh.set_use_custom_data(true);
            mesh.set_instance_count(capacity as i32);
        }
        if shown > 0 {
            self.instances.resize(capacity * FLOATS_PER_INSTANCE, 0.0);
            mesh.set_buffer(&PackedFloat32Array::from(self.instances.as_slice()));
        }
        mesh.set_visible_instance_count(shown as i32);
        shown as i64
    }
}

impl FeagiFiringStore {
    fn push_container(&mut self, bytes: &[u8], now_ms: u64) -> Result<(), String> {
        let container = self
            .container
            .get_or_insert_with(FeagiByteContainer::new_empty);
        container
            .try_write_data_by_copy_and_verify(bytes)
            .map_err(|e| format!("{e:?}"))?;
        let count = container
            .try_get_number_contained_structures()
            .map_err(|e| format!("{e:?}"))?;
        // The container was verified above: every length fits inside it.
        let lengths_at = FeagiByteContainer::GLOBAL_BYTE_HEADER_BYTE_COUNT
            + FeagiByteContainer::AGENT_ID_BYTE_COUNT;
        let mut at = lengths_at
            + count * FeagiByteContainer::STRUCTURE_LOOKUP_HEADER_BYTE_COUNT_PER_STRUCTURE;
        let bytes = container.get_byte_ref();
        for i in 0..count {
            let l = lengths_at + i * 4;
            let len =
                u32::from_le_bytes([bytes[l], bytes[l + 1], bytes[l + 2], bytes[l + 3]]) as usize;
            if len > 0 && bytes[at] == 11 {
                self.activity.push_burst(&bytes[at..at + len], now_ms)?;
            }
            at += len;
        }
        Ok(())
    }
}

fn decode_id(cortical_id: &GString) -> Option<AreaId> {
    area_id(&cortical_id.to_string())
}
