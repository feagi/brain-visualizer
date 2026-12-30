//! What is firing right now, across every cortical area, ready to draw in one call.
//!
//! Bursts go in with [`FiringActivity::push_burst`], any number per screen frame. [`FiringActivity::fill`] writes the
//! voxels to show into one instance buffer. Nothing here touches Godot, so it can be tested on its own.
//!
//! A voxel is shown while it is part of the newest burst, and for at least [`MIN_SHOWN_MS`] after it fired. The first
//! rule keeps slow rates exact; the second keeps a single firing visible when bursts are shorter than a screen frame.

use base64::{engine::general_purpose::STANDARD, Engine};
use std::collections::{HashMap, VecDeque};

pub type AreaId = [u8; 8];

/// The id in FEAGI's text form: base64, standard (+ /) or URL safe (- _).
pub fn area_id(text: &str) -> Option<AreaId> {
    STANDARD
        .decode(text.trim().replace('-', "+").replace('_', "/"))
        .ok()?
        .try_into()
        .ok()
}

/// Shortest time one firing stays on screen.
pub const MIN_SHOWN_MS: u64 = 50;
/// Floats per instance: a 3x4 transform, then four custom values: how many voxels show in the same area, how deep this
/// voxel sits (0 at the front, 1 at the back), and two unused.
pub const FLOATS_PER_INSTANCE: usize = 16;

const TYPE_11: u8 = 11;
const TYPE_11_VERSION: u8 = 1;
const HEADER_BYTES: usize = 4;
const AREA_HEADER_BYTES: usize = 16;
const BYTES_PER_NEURON: usize = 16;
const REMEMBERED_BURSTS: usize = 256;
/// Areas with more voxels than this keep a map of the ones that fired instead of one slot per voxel.
const MAX_DENSE_VOXELS: u64 = 1 << 22;

/// The burst in which each voxel last fired. Burst numbers start at 1; 0 means never.
enum LastFired {
    Dense(Vec<u32>),
    Sparse(HashMap<u64, u32>),
}

struct Area {
    dims: [u32; 3],
    last_fired: LastFired,
    /// Voxels showing or about to be dropped, each once.
    live: Vec<u64>,
}

impl Area {
    fn new(dims: [u32; 3]) -> Self {
        let voxels = dims.iter().map(|d| *d as u64).product::<u64>();
        let last_fired = if voxels <= MAX_DENSE_VOXELS {
            LastFired::Dense(vec![0; voxels as usize])
        } else {
            LastFired::Sparse(HashMap::new())
        };
        Self {
            dims,
            last_fired,
            live: Vec::new(),
        }
    }

    fn fired(&mut self, x: u32, y: u32, z: u32, burst: u32) {
        let [dx, dy, dz] = self.dims;
        let voxel = x.min(dx - 1) as u64
            + dx as u64 * (y.min(dy - 1) as u64 + dy as u64 * z.min(dz - 1) as u64);
        let before = match &mut self.last_fired {
            LastFired::Dense(slots) => std::mem::replace(&mut slots[voxel as usize], burst),
            LastFired::Sparse(map) => map.insert(voxel, burst).unwrap_or(0),
        };
        if before == 0 {
            self.live.push(voxel);
        }
    }

    /// Forget voxels that last fired before `oldest_shown`. Returns whether any were dropped.
    fn drop_older_than(&mut self, oldest_shown: u32) -> bool {
        let before = self.live.len();
        let last_fired = &mut self.last_fired;
        self.live.retain(|voxel| match last_fired {
            LastFired::Dense(slots) => {
                let slot = &mut slots[*voxel as usize];
                let keep = *slot >= oldest_shown;
                if !keep {
                    *slot = 0;
                }
                keep
            }
            LastFired::Sparse(map) => {
                let keep = map.get(voxel).is_some_and(|burst| *burst >= oldest_shown);
                if !keep {
                    map.remove(voxel);
                }
                keep
            }
        });
        self.live.len() != before
    }
}

/// Where one drawn copy of an area sits. An area on several plates has one placement per copy.
#[derive(Clone, Copy)]
pub struct Placement {
    pub area: AreaId,
    /// World position of the centre of voxel (0, 0, 0).
    pub origin: [f32; 3],
    /// World offset to the next voxel along x, y and z.
    pub step: [[f32; 3]; 3],
    /// World edge vectors of the drawn voxel along x, y and z.
    pub edge: [[f32; 3]; 3],
}

#[derive(Default)]
struct View {
    placements: HashMap<i64, Placement>,
    /// Value of `FiringActivity::revision` when this view was last filled.
    drawn_revision: u64,
}

#[derive(Default)]
pub struct FiringActivity {
    areas: HashMap<AreaId, Area>,
    /// (burst, neurons) from the last burst each area fired in, drawn or not.
    counts: HashMap<AreaId, (u32, u32)>,
    views: HashMap<i64, View>,
    /// (burst number, arrival time in ms), oldest first.
    bursts: VecDeque<(u32, u64)>,
    burst: u32,
    oldest_shown: u32,
    revision: u64,
}

impl FiringActivity {
    /// Add or move one drawn copy of an area. A change of size forgets what was firing in it.
    pub fn place(&mut self, view: i64, key: i64, dims: [u32; 3], placement: Placement) {
        let dims = dims.map(|d| d.max(1));
        match self.areas.get(&placement.area) {
            Some(area) if area.dims == dims => {}
            _ => {
                self.areas.insert(placement.area, Area::new(dims));
            }
        }
        self.views
            .entry(view)
            .or_default()
            .placements
            .insert(key, placement);
        self.revision += 1;
    }

    /// Remove one drawn copy. The area itself is forgotten with its last copy.
    pub fn unplace(&mut self, view: i64, key: i64) {
        let Some(removed) = self
            .views
            .get_mut(&view)
            .and_then(|v| v.placements.remove(&key))
        else {
            return;
        };
        self.revision += 1;
        let still_drawn = self
            .views
            .values()
            .any(|v| v.placements.values().any(|p| p.area == removed.area));
        if !still_drawn {
            self.areas.remove(&removed.area);
        }
    }

    pub fn drop_view(&mut self, view: i64) {
        let keys: Vec<i64> = match self.views.get(&view) {
            Some(v) => v.placements.keys().copied().collect(),
            None => return,
        };
        for key in keys {
            self.unplace(view, key);
        }
        self.views.remove(&view);
    }

    /// Start a burst that arrived at `now_ms`. Follow with [`Self::push_area`] or use [`Self::push_burst`].
    pub fn begin_burst(&mut self, now_ms: u64) {
        self.burst += 1;
        self.bursts.push_back((self.burst, now_ms));
        while self.bursts.len() > REMEMBERED_BURSTS {
            self.bursts.pop_front();
        }
        self.revision += 1;
    }

    pub fn push_area(&mut self, id: &AreaId, neurons: impl ExactSizeIterator<Item = [u32; 3]>) {
        let burst = self.burst;
        self.counts.insert(*id, (burst, neurons.len() as u32));
        let Some(area) = self.areas.get_mut(id) else {
            return;
        };
        for [x, y, z] in neurons {
            area.fired(x, y, z, burst);
        }
    }

    /// Add what fired in one area as one bit per voxel: x first, then y, then z, lowest bit first. Bits past the last
    /// voxel are ignored. False, with nothing taken, when there are too few bytes.
    pub fn push_bits(&mut self, id: &AreaId, bits: &[u8], dims: [u32; 3]) -> bool {
        let [dx, dy, dz] = dims.map(u64::from);
        let Some(voxels) = dx.checked_mul(dy).and_then(|n| n.checked_mul(dz)) else {
            return false;
        };
        let Some(bytes) = usize::try_from(voxels.div_ceil(8))
            .ok()
            .and_then(|n| bits.get(..n))
        else {
            return false;
        };
        let burst = self.burst;
        let mut area = self.areas.get_mut(id);
        let mut count = 0;
        for (at, byte) in bytes.iter().enumerate() {
            let mut left = *byte;
            while left != 0 {
                let voxel = at as u64 * 8 + u64::from(left.trailing_zeros());
                left &= left - 1;
                if voxel >= voxels {
                    break;
                }
                count += 1;
                if let Some(area) = area.as_deref_mut() {
                    let [x, y, z] = [voxel % dx, voxel / dx % dy, voxel / (dx * dy)];
                    area.fired(x as u32, y as u32, z as u32, burst);
                }
            }
        }
        self.counts.insert(*id, (burst, count));
        true
    }

    /// Add one burst in FEAGI's Type 11 layout. The whole packet is checked before any of it is used.
    pub fn push_burst(&mut self, bytes: &[u8], now_ms: u64) -> Result<(), String> {
        let sections = read_sections(bytes)?;
        self.begin_burst(now_ms);
        for (id, data) in sections {
            let n = data.len() / BYTES_PER_NEURON;
            let at =
                |i: usize| u32::from_le_bytes([data[i], data[i + 1], data[i + 2], data[i + 3]]);
            self.push_area(
                &id,
                (0..n).map(|i| [at(i * 4), at((n + i) * 4), at((2 * n + i) * 4)]),
            );
        }
        Ok(())
    }

    /// How many neurons of `id` fired in the newest burst.
    pub fn firing_now(&self, id: &AreaId) -> u32 {
        match self.counts.get(id) {
            Some((burst, neurons)) if *burst == self.burst => *neurons,
            _ => 0,
        }
    }

    /// How many copies of areas are placed, over all views.
    pub fn placed(&self) -> usize {
        self.views.values().map(|v| v.placements.len()).sum()
    }

    /// Write every voxel to show in `view` into `out`. Returns false, leaving `out` alone, when nothing changed since
    /// the last call for this view.
    pub fn fill(&mut self, view: i64, now_ms: u64, timestep_ms: f64, out: &mut Vec<f32>) -> bool {
        let oldest = self.oldest_shown(now_ms, timestep_ms);
        if oldest != self.oldest_shown {
            self.oldest_shown = oldest;
            let mut dropped = false;
            for area in self.areas.values_mut() {
                dropped |= !area.live.is_empty() && area.drop_older_than(oldest);
            }
            if dropped {
                self.revision += 1;
            }
        }
        let Some(view) = self.views.get_mut(&view) else {
            return false;
        };
        if view.drawn_revision == self.revision {
            return false;
        }
        view.drawn_revision = self.revision;
        out.clear();
        for place in view.placements.values() {
            let Some(area) = self.areas.get(&place.area) else {
                continue;
            };
            let [dx, dy, dz] = area.dims.map(|d| d as u64);
            let deepest = (dz - 1).max(1) as f32;
            let count = area.live.len() as f32;
            let ([ex, ey, ez], [sx, sy, sz], o) = (place.edge, place.step, place.origin);
            out.reserve(area.live.len() * FLOATS_PER_INSTANCE);
            for voxel in &area.live {
                let x = (voxel % dx) as f32;
                let y = (voxel / dx % dy) as f32;
                let z = (voxel / (dx * dy)) as f32;
                let at = |i: usize| o[i] + sx[i] * x + sy[i] * y + sz[i] * z;
                out.extend_from_slice(&[
                    ex[0],
                    ey[0],
                    ez[0],
                    at(0),
                    ex[1],
                    ey[1],
                    ez[1],
                    at(1),
                    ex[2],
                    ey[2],
                    ez[2],
                    at(2),
                    count,
                    z / deepest,
                    0.0,
                    0.0,
                ]);
            }
        }
        true
    }

    /// The oldest burst still on screen.
    fn oldest_shown(&self, now_ms: u64, timestep_ms: f64) -> u32 {
        let Some((newest, newest_at)) = self.bursts.back().copied() else {
            return self.burst + 1;
        };
        if let Some((burst, _)) = self
            .bursts
            .iter()
            .find(|(_, at)| now_ms.saturating_sub(*at) < MIN_SHOWN_MS)
        {
            return *burst;
        }
        // The newest burst stays until the next one is clearly late, so a neuron firing on every burst does not blink.
        let expected = timestep_ms.max(self.usual_gap_ms());
        if (now_ms.saturating_sub(newest_at) as f64) < expected * 1.5 + MIN_SHOWN_MS as f64 {
            newest
        } else {
            newest + 1
        }
    }

    /// Median time between recent bursts. FEAGI may stream fewer bursts than it computes, so the timestep alone is not enough.
    fn usual_gap_ms(&self) -> f64 {
        let recent: Vec<u64> = self
            .bursts
            .iter()
            .rev()
            .take(9)
            .map(|(_, at)| *at)
            .collect();
        let mut gaps: Vec<u64> = recent
            .windows(2)
            .map(|w| w[0].saturating_sub(w[1]))
            .collect();
        gaps.sort_unstable();
        gaps.get(gaps.len() / 2).copied().unwrap_or(0) as f64
    }
}

fn read_sections(bytes: &[u8]) -> Result<Vec<(AreaId, &[u8])>, String> {
    if bytes.len() < HEADER_BYTES {
        return Err("firing data is shorter than its header".into());
    }
    if bytes[0] != TYPE_11 || bytes[1] != TYPE_11_VERSION {
        return Err(format!(
            "expected firing data type 11 version 1, got type {} version {}",
            bytes[0], bytes[1]
        ));
    }
    let areas = u16::from_le_bytes([bytes[2], bytes[3]]) as usize;
    if bytes.len() < HEADER_BYTES + areas * AREA_HEADER_BYTES {
        return Err(format!("firing data is too short for its {areas} areas"));
    }
    let u32_at = |i: usize| {
        u32::from_le_bytes([bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]]) as usize
    };
    (0..areas)
        .map(|i| {
            let head = HEADER_BYTES + i * AREA_HEADER_BYTES;
            let mut id = [0u8; 8];
            id.copy_from_slice(&bytes[head..head + 8]);
            let (start, len) = (u32_at(head + 8), u32_at(head + 12));
            if len % BYTES_PER_NEURON != 0 {
                return Err(format!(
                    "area {i} has {len} bytes, which is not a whole number of neurons"
                ));
            }
            let data = start
                .checked_add(len)
                .and_then(|end| bytes.get(start..end))
                .ok_or_else(|| format!("area {i} runs past the end of the firing data"))?;
            Ok((id, data))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use feagi_serialization::FeagiSerializable;
    use feagi_structures::genomic::cortical_area::CorticalID;
    use feagi_structures::neuron_voxels::xyzp::{
        CorticalMappedXYZPNeuronVoxels, NeuronVoxelXYZPArrays,
    };

    const A: AreaId = *b"cAAAAAAA";
    const B: AreaId = *b"cBBBBBBB";
    const VIEW: i64 = 1;

    fn unit(area: AreaId) -> Placement {
        let axes = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, -1.0]];
        Placement {
            area,
            origin: [10.0, 20.0, 30.0],
            step: axes,
            edge: axes,
        }
    }

    fn setup() -> FiringActivity {
        let mut a = FiringActivity::default();
        a.place(VIEW, 1, [4, 4, 2], unit(A));
        a.place(VIEW, 2, [4, 4, 2], unit(B));
        a
    }

    /// Bytes from FEAGI's own serializer.
    fn burst(areas: &[(AreaId, &[[u32; 3]])]) -> Vec<u8> {
        let mut all = CorticalMappedXYZPNeuronVoxels::new();
        for (id, neurons) in areas {
            let mut v = NeuronVoxelXYZPArrays::new();
            for n in *neurons {
                v.push_raw(n[0], n[1], n[2], 1.0);
            }
            all.insert(CorticalID::try_from_bytes(id).unwrap(), v);
        }
        let mut bytes = vec![0; all.get_number_of_bytes_needed()];
        all.try_serialize_struct_to_byte_slice(&mut bytes).unwrap();
        bytes
    }

    fn positions(a: &mut FiringActivity, now: u64, step: f64) -> Option<Vec<[f32; 3]>> {
        let mut out = Vec::new();
        a.fill(VIEW, now, step, &mut out).then(|| {
            let mut p: Vec<[f32; 3]> = out
                .chunks(FLOATS_PER_INSTANCE)
                .map(|c| [c[3], c[7], c[11]])
                .collect();
            p.sort_by(|a, b| a.partial_cmp(b).unwrap());
            p
        })
    }

    #[test]
    fn places_voxels_from_real_packets() {
        let mut a = setup();
        a.push_burst(&burst(&[(A, &[[0, 0, 0], [3, 2, 1]])]), 0)
            .unwrap();
        assert_eq!(
            positions(&mut a, 0, 100.0).unwrap(),
            vec![[10.0, 20.0, 30.0], [13.0, 22.0, 29.0]]
        );
        assert_eq!((a.firing_now(&A), a.firing_now(&B)), (2, 0));
    }

    #[test]
    fn slow_rates_show_only_the_newest_burst() {
        let mut a = setup();
        a.push_burst(&burst(&[(A, &[[0, 0, 0]])]), 0).unwrap();
        assert_eq!(positions(&mut a, 190, 200.0).unwrap().len(), 1);
        a.push_burst(&burst(&[(B, &[[1, 0, 0]])]), 200).unwrap();
        assert_eq!(
            positions(&mut a, 200, 200.0).unwrap(),
            vec![[11.0, 20.0, 30.0]]
        );
    }

    #[test]
    fn a_neuron_firing_every_burst_does_not_blink_when_a_burst_is_late() {
        let mut a = setup();
        let b = burst(&[(A, &[[0, 0, 0]])]);
        a.push_burst(&b, 0).unwrap();
        assert!(positions(&mut a, 0, 200.0).is_some());
        assert!(
            positions(&mut a, 260, 200.0).is_none(),
            "nothing changed, nothing redrawn"
        );
        a.push_burst(&b, 262).unwrap();
        assert_eq!(positions(&mut a, 262, 200.0).unwrap().len(), 1);
    }

    #[test]
    fn fast_rates_keep_every_firing_on_screen_long_enough() {
        let mut a = setup();
        for i in 0..8u32 {
            a.push_burst(&burst(&[(A, &[[i % 4, i / 4, 0]])]), i as u64 * 5)
                .unwrap();
        }
        assert_eq!(
            positions(&mut a, 35, 5.0).unwrap().len(),
            8,
            "all eight bursts between two frames show"
        );
        assert_eq!(
            positions(&mut a, 61, 5.0).unwrap().len(),
            5,
            "the first three are older than 50 ms"
        );
    }

    #[test]
    fn repeated_firing_draws_a_voxel_once() {
        let mut a = setup();
        for i in 0..5 {
            a.push_burst(&burst(&[(A, &[[2, 2, 0]])]), i * 5).unwrap();
        }
        assert_eq!(positions(&mut a, 21, 5.0).unwrap().len(), 1);
    }

    #[test]
    fn clears_after_the_engine_stops() {
        let mut a = setup();
        a.push_burst(&burst(&[(A, &[[0, 0, 0]])]), 0).unwrap();
        positions(&mut a, 0, 100.0);
        assert!(positions(&mut a, 199, 100.0).is_none());
        assert_eq!(positions(&mut a, 201, 100.0).unwrap().len(), 0);
    }

    #[test]
    fn a_slower_stream_than_the_timestep_does_not_blink() {
        let mut a = setup();
        let b = burst(&[(A, &[[0, 0, 0]])]);
        for i in 0..5 {
            a.push_burst(&b, i * 100).unwrap();
        }
        assert_eq!(positions(&mut a, 520, 10.0).unwrap().len(), 1);
    }

    #[test]
    fn resizing_and_removing_forget_old_firing() {
        let mut a = setup();
        a.push_burst(&burst(&[(A, &[[3, 3, 1]]), (B, &[[0, 0, 0]])]), 0)
            .unwrap();
        a.place(VIEW, 1, [2, 2, 1], unit(A));
        assert_eq!(positions(&mut a, 1, 100.0).unwrap().len(), 1);
        a.unplace(VIEW, 2);
        assert_eq!(positions(&mut a, 2, 100.0).unwrap().len(), 0);
        a.push_burst(&burst(&[(B, &[[0, 0, 0]])]), 10).unwrap();
        assert_eq!(
            positions(&mut a, 11, 100.0).unwrap().len(),
            0,
            "an area nobody draws is skipped"
        );
        assert_eq!(a.firing_now(&B), 1, "but its firing is still counted");
    }

    #[test]
    fn an_area_on_two_plates_is_drawn_twice() {
        let mut a = setup();
        a.place(
            VIEW,
            3,
            [4, 4, 2],
            Placement {
                origin: [0.0; 3],
                ..unit(A)
            },
        );
        a.push_burst(&burst(&[(A, &[[1, 1, 0]])]), 0).unwrap();
        assert_eq!(
            positions(&mut a, 0, 100.0).unwrap(),
            vec![[1.0, 1.0, 0.0], [11.0, 21.0, 30.0]]
        );
    }

    #[test]
    fn very_large_areas_work() {
        let mut a = FiringActivity::default();
        a.place(VIEW, 1, [2000, 2000, 1000], unit(A));
        a.push_burst(&burst(&[(A, &[[1999, 1999, 999]])]), 0)
            .unwrap();
        assert_eq!(
            positions(&mut a, 0, 100.0).unwrap(),
            vec![[2009.0, 2019.0, -969.0]]
        );
        assert_eq!(positions(&mut a, 1000, 100.0).unwrap().len(), 0);
    }

    /// Where the one voxel of a 5x3x2 area shows when only bit `bit` is set: x first, then y, then z.
    #[test]
    fn each_bit_lights_its_own_voxel_and_padding_is_ignored() {
        let mut a = FiringActivity::default();
        a.place(VIEW, 1, [5, 3, 2], unit(A));
        for bit in 0..32usize {
            let mut bits = [0u8; 4];
            bits[bit / 8] = 1 << (bit % 8);
            let now = bit as u64 * 1000;
            a.begin_burst(now);
            assert!(a.push_bits(&A, &bits, [5, 3, 2]));
            let expected = if bit < 30 {
                let (x, y, z) = (bit % 5, bit / 5 % 3, bit / 15);
                vec![[10.0 + x as f32, 20.0 + y as f32, 30.0 - z as f32]]
            } else {
                vec![]
            };
            assert_eq!(
                positions(&mut a, now, 100.0).unwrap(),
                expected,
                "bit {bit}"
            );
            assert_eq!(a.firing_now(&A), expected.len() as u32);
        }
    }

    #[test]
    fn too_few_bytes_are_refused_and_nothing_is_drawn() {
        let mut a = setup();
        a.begin_burst(0);
        assert!(!a.push_bits(&A, &[0xff; 3], [5, 3, 2]));
        assert_eq!(a.firing_now(&A), 0);
        assert_eq!(positions(&mut a, 0, 100.0).unwrap().len(), 0);
    }

    #[test]
    fn ids_are_read_in_both_base64_forms() {
        assert_eq!(
            area_id("-_8AAAAAAAA="),
            Some([0xfb, 0xff, 0, 0, 0, 0, 0, 0])
        );
        assert_eq!(area_id("+/8AAAAAAAA="), area_id("-_8AAAAAAAA="));
        assert_eq!(area_id("QUJD"), None);
    }

    #[test]
    fn broken_packets_are_refused_whole() {
        let mut a = setup();
        let good = burst(&[(A, &[[0, 0, 0]]), (B, &[[1, 1, 0]])]);
        for cut in 0..good.len() {
            assert!(a.push_burst(&good[..cut], 0).is_err(), "cut at {cut}");
        }
        let mut huge = good.clone();
        huge[12..16].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(a.push_burst(&huge, 0).is_err());
        assert_eq!(a.burst, 0);
    }
}
