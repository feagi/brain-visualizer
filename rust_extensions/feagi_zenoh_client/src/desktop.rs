//! FEAGI Zenoh Client GDExtension
//!
//! Connects Brain Visualizer to a feagi-core server over zenoh websocket, as the fallback when
//! the legacy websocket agent can't connect. Uses feagi-interop's zenoh worker to join the
//! network and announce Brain Visualizer with a liveliness token. There is no heartbeat: the
//! server counts as connected for as long as its liveliness token is seen, and the server sees
//! Brain Visualizer for as long as this client's token is up.
//!
//! Connecting blocks on network round trips, so it runs on a background thread. Godot polls the
//! state with `poll_state` each frame.

use feagi::feagi_basis::parallelism::block_on_thread;
use feagi::feagi_basis::parallelism::feagi_worker::feagi_worker_builder::FeagiWorkerBuilder;
use feagi::feagi_basis::parallelism::feagi_worker::worker_internals::worker_spawner_implementation::impl_std::FeagiStdThreadSpawner;
use feagi::interop::transport::zenoh::zenoh_configuration::ZenohConfigurationBuilder;
use feagi::interop::transport::zenoh::zenoh_liveliness_path::FEAGI_KEY_ROOT;
use feagi::interop::transport::zenoh::zenoh_visualization_key::ALL_NEURON_VISUALIZATION_WILDCARD_KEY;
use feagi::interop::transport::zenoh::zenoh_worker_builder::{ZenohStdWorker, ZenohWorkerBuilder};
use crate::link::{brain_visualizer_flags, is_brain_liveliness_key, visualization_key_of};
use godot::prelude::*;
use std::collections::HashSet;
use std::net::{SocketAddr, ToSocketAddrs};
use std::sync::{Arc, Mutex};
use std::thread;
use zenoh::sample::SampleKind;
use zenoh::Wait;

//region State

/// Where the client is in connecting. Read by Godot as `poll_state()["state"]`
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum ClientState {
    /// Not connected, and not trying to
    Idle,
    /// Opening the session and announcing Brain Visualizer
    Connecting,
    /// On the network, but no FEAGI brain's liveliness token is seen
    WaitingForServer,
    /// On the network, and a FEAGI brain's liveliness token is seen
    Connected,
    /// Connecting failed. The error is in `poll_state()["error"]`
    Failed,
}

impl ClientState {
    fn as_str(self) -> &'static str {
        match self {
            ClientState::Idle => "idle",
            ClientState::Connecting => "connecting",
            ClientState::WaitingForServer => "waiting_for_server",
            ClientState::Connected => "connected",
            ClientState::Failed => "failed",
        }
    }
}

/// Shared between Godot's thread, the connecting thread, and zenoh's callbacks
#[derive(Default)]
struct SharedState {
    connecting: bool,
    /// Set when the client left while still connecting: what connecting opens is closed again
    cancelled: bool,
    error: Option<String>,
    /// Set once the connecting thread is done, and taken by `disconnect_zenoh`
    connection: Option<ZenohConnection>,
    /// Liveliness keys of the FEAGI brains currently on the network
    brain_keys: HashSet<String>,
    /// The key the brain whose activity is shown streams its neuron visualization on. Stays with that
    /// brain for as long as it is on the network, even if others join
    visualization_key: Option<String>,
    /// Newest sample of that brain, older ones are dropped like the websocket does
    newest_visualization_packet: Option<Vec<u8>>,
    received_packet_count: u64,
    /// Those of them that came through shared memory instead of the network
    shared_memory_packet_count: u64,
}

impl SharedState {
    fn add_brain(&mut self, liveliness_key: &str) {
        self.brain_keys.insert(liveliness_key.to_string());
        if self.visualization_key.is_none() {
            self.visualization_key = visualization_key_of(liveliness_key);
        }
    }

    fn remove_brain(&mut self, liveliness_key: &str) {
        self.brain_keys.remove(liveliness_key);
        if self.visualization_key == visualization_key_of(liveliness_key) {
            self.visualization_key = self
                .brain_keys
                .iter()
                .find_map(|key| visualization_key_of(key));
            self.newest_visualization_packet = None;
        }
    }

    fn clear_network(&mut self) {
        self.brain_keys.clear();
        self.visualization_key = None;
        self.newest_visualization_packet = None;
    }

    fn client_state(&self) -> ClientState {
        if self.connecting {
            ClientState::Connecting
        } else if self.error.is_some() {
            ClientState::Failed
        } else if self.connection.is_none() {
            ClientState::Idle
        } else if self.brain_keys.is_empty() {
            ClientState::WaitingForServer
        } else {
            ClientState::Connected
        }
    }
}

/// Everything kept alive while connected. Dropping it leaves the network
struct ZenohConnection {
    /// Holds the session announcing Brain Visualizer, and its liveliness token
    worker: ZenohStdWorker,
    /// Watches the network for FEAGI brains and receives the visualization stream. A session of
    /// its own, as the worker does not expose its session
    observer: zenoh::Session,
    _brain_subscriber: zenoh::pubsub::Subscriber<()>,
    _visualization_subscriber: zenoh::pubsub::Subscriber<()>,
}

impl ZenohConnection {
    /// Withdraws the token and closes both sessions. Errors are ignored, the client is leaving
    /// either way
    fn close(self) {
        let ZenohConnection {
            mut worker,
            observer,
            _brain_subscriber,
            _visualization_subscriber,
        } = self;
        drop(_visualization_subscriber);
        drop(_brain_subscriber);
        let _ = observer.close().wait();
        let _ = block_on_thread(worker.stop());
        let _ = worker.join();
    }
}

//endregion

//region Godot Class

/// GDExtension class: a zenoh connection to a feagi-core server
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct FeagiZenohClient {
    #[base]
    _base: Base<RefCounted>,
    shared: Arc<Mutex<SharedState>>,
}

#[godot_api]
impl IRefCounted for FeagiZenohClient {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            _base: base,
            shared: Arc::new(Mutex::new(SharedState::default())),
        }
    }
}

#[godot_api]
impl FeagiZenohClient {
    /// Starts connecting to the zenoh websocket server at `server_address` (`host:port`,
    /// `ws/host:port`, or `ws://host:port`) on a background thread. Watch `poll_state()` for
    /// the outcome. The neuron visualization of the FEAGI brain found there is kept for
    /// `take_visualization_packet()`. Returns false if the address is invalid, or a connection is
    /// already up or being made
    #[func]
    pub fn connect_zenoh(&self, server_address: GString) -> bool {
        let address = match parse_server_address(&server_address.to_string()) {
            Ok(address) => address,
            Err(error) => {
                let mut shared = self.shared.lock().unwrap();
                shared.error = Some(error);
                return false;
            }
        };

        {
            let mut shared = self.shared.lock().unwrap();
            if shared.connecting || shared.connection.is_some() {
                return false;
            }
            shared.connecting = true;
            shared.cancelled = false;
            shared.error = None;
            shared.clear_network();
            shared.received_packet_count = 0;
            shared.shared_memory_packet_count = 0;
        }

        let shared = Arc::clone(&self.shared);
        let spawned = thread::Builder::new()
            .name("bv-feagi-zenoh-connect".to_string())
            .spawn(move || {
                let result = open_connection(address, &shared);
                finish_connecting(&shared, result);
            });
        if spawned.is_err() {
            let mut shared = self.shared.lock().unwrap();
            shared.connecting = false;
            shared.error = Some("Failed to spawn the zenoh connection thread".to_string());
            return false;
        }
        true
    }

    /// Leaves the network: withdraws Brain Visualizer's token and closes the sessions. Blocks
    /// until done. A connection still being made is closed once it is made
    #[func]
    pub fn disconnect_zenoh(&self) {
        leave_network(&self.shared);
    }

    /// Returns a Dictionary with: state (String: idle, connecting, waiting_for_server,
    /// connected, failed), error (String), server_count (int), received_packet_count (int),
    /// shared_memory_packet_count (int)
    #[func]
    pub fn poll_state(&self) -> VarDictionary {
        let shared = self.shared.lock().unwrap();
        vdict!(
            "state" => shared.client_state().as_str(),
            "error" => shared.error.clone().unwrap_or_default(),
            "server_count" => shared.brain_keys.len() as i64,
            "received_packet_count" => shared.received_packet_count as i64,
            "shared_memory_packet_count" => shared.shared_memory_packet_count as i64
        )
    }

    /// The newest visualization sample since the last call, or an empty array if none came
    #[func]
    pub fn take_visualization_packet(&self) -> PackedByteArray {
        let mut shared = self.shared.lock().unwrap();
        match shared.newest_visualization_packet.take() {
            Some(bytes) => PackedByteArray::from(bytes.as_slice()),
            None => PackedByteArray::new(),
        }
    }
}

impl Drop for FeagiZenohClient {
    fn drop(&mut self) {
        self.disconnect_zenoh();
    }
}

//endregion

//region Connecting

/// Closes the connection that is up, and marks one still being made to be closed
fn leave_network(shared: &Mutex<SharedState>) {
    let connection = {
        let mut state = shared.lock().unwrap();
        state.cancelled = state.connecting;
        state.error = None;
        state.clear_network();
        state.connection.take()
    };
    if let Some(connection) = connection {
        connection.close();
    }
}

/// Keeps what connecting gave, unless the client left meanwhile
fn finish_connecting(shared: &Mutex<SharedState>, result: Result<ZenohConnection, String>) {
    let unwanted = {
        let mut state = shared.lock().unwrap();
        state.connecting = false;
        match result {
            Ok(connection) if state.cancelled => {
                state.clear_network();
                Some(connection)
            }
            Ok(connection) => {
                state.connection = Some(connection);
                None
            }
            Err(error) => {
                if !state.cancelled {
                    state.error = Some(error);
                }
                None
            }
        }
    };
    // Outside the lock, as closing runs Zenoh's callbacks
    if let Some(connection) = unwanted {
        connection.close();
    }
}

/// Accepts `host:port`, `ws/host:port` and `ws://host:port`, resolving host names
fn parse_server_address(text: &str) -> Result<SocketAddr, String> {
    let text = text.trim();
    let host_port = text
        .strip_prefix("ws://")
        .or_else(|| text.strip_prefix("ws/"))
        .unwrap_or(text)
        .trim_end_matches('/');
    if host_port.is_empty() {
        return Err("zenoh server address is empty".to_string());
    }
    host_port
        .to_socket_addrs()
        .map_err(|error| format!("zenoh server address '{text}' is invalid: {error}"))?
        .next()
        .ok_or_else(|| format!("zenoh server address '{text}' did not resolve"))
}

/// Joins the network through the worker, then opens the observer session watching for FEAGI
/// brains and their neuron visualization
fn open_connection(
    address: SocketAddr,
    shared: &Arc<Mutex<SharedState>>,
) -> Result<ZenohConnection, String> {
    let mut configuration = ZenohConfigurationBuilder::new();
    configuration.set_ws_client_target(address);
    let configuration = configuration
        .build()
        .map_err(|error| format!("zenoh configuration: {error}"))?;
    let (worker, ()) = ZenohWorkerBuilder::new(configuration, brain_visualizer_flags())
        .build_worker(&FeagiStdThreadSpawner, None)
        .map_err(|error| format!("zenoh worker: {error}"))?;

    match open_observer(address, shared) {
        Ok((observer, brain_subscriber, visualization_subscriber)) => Ok(ZenohConnection {
            worker,
            observer,
            _brain_subscriber: brain_subscriber,
            _visualization_subscriber: visualization_subscriber,
        }),
        Err(error) => {
            let mut worker = worker;
            let _ = block_on_thread(worker.stop());
            let _ = worker.join();
            Err(error)
        }
    }
}

/// Matches what the worker connects with: a client of the server's websocket, no scouting.
///
/// Shared memory is offered. Zenoh uses it only if the server offers it too and runs on this computer, and
/// everything goes over the network otherwise
fn observer_configuration(address: SocketAddr) -> zenoh::Result<zenoh::Config> {
    let mut config = zenoh::Config::default();
    let settings = [
        ("mode", "\"client\"".to_string()),
        ("connect/endpoints", format!("[\"ws/{address}\"]")),
        ("scouting/multicast/enabled", "false".to_string()),
        ("transport/shared_memory/enabled", "true".to_string()),
    ];
    for (key, value) in settings {
        config.insert_json5(key, &value)?;
    }
    Ok(config)
}

type Observer = (
    zenoh::Session,
    zenoh::pubsub::Subscriber<()>,
    zenoh::pubsub::Subscriber<()>,
);

fn open_observer(
    address: SocketAddr,
    shared: &Arc<Mutex<SharedState>>,
) -> Result<Observer, String> {
    let config = observer_configuration(address)
        .map_err(|error| format!("observer configuration: {error}"))?;
    let observer = zenoh::open(config)
        .wait()
        .map_err(|error| format!("observer session: {error}"))?;

    // Every node's token, with history so brains already on the network are seen too
    let brain_shared = Arc::clone(shared);
    let brain_subscriber = observer
        .liveliness()
        .declare_subscriber(format!("{FEAGI_KEY_ROOT}/**"))
        .history(true)
        .callback(move |sample| {
            let key = sample.key_expr().as_str();
            if !is_brain_liveliness_key(key) {
                return;
            }
            let mut state = brain_shared.lock().unwrap();
            match sample.kind() {
                SampleKind::Put => state.add_brain(key),
                SampleKind::Delete => state.remove_brain(key),
            }
        })
        .wait()
        .map_err(|error| format!("liveliness subscriber: {error}"))?;

    // Of every brain, as which are on the network changes while connected. A server restarting gets a
    // new node ID for one
    let packet_shared = Arc::clone(shared);
    let visualization_subscriber = observer
        .declare_subscriber(ALL_NEURON_VISUALIZATION_WILDCARD_KEY)
        .callback(move |sample| {
            let mut state = packet_shared.lock().unwrap();
            if state.visualization_key.as_deref() != Some(sample.key_expr().as_str()) {
                return;
            }
            // Copied, so that a packet in shared memory is given back to the server's pool at once
            state.newest_visualization_packet = Some(sample.payload().to_bytes().into_owned());
            state.received_packet_count += 1;
            state.shared_memory_packet_count += u64::from(sample.payload().as_shm().is_some());
        })
        .wait()
        .map_err(|error| format!("visualization subscriber: {error}"))?;

    Ok((observer, brain_subscriber, visualization_subscriber))
}

//endregion

#[cfg(test)]
mod tests {
    use super::*;
    use feagi::feagi_basis::feagi_id::feagi_id::FeagiID;
    use feagi::interop::node::feagi_node_flags::FeagiNodeFlags;
    use feagi::interop::node::feagi_node_id::FeagiNodeID;
    use feagi::interop::node::feagi_role::{FeagiRole, FeagiRoles};
    use feagi::interop::transport::zenoh::zenoh_liveliness_path::{
        FeagiNodeLivelinessPath, FeagiNodeLivelinessPathConfigurables,
    };
    use feagi::interop::transport::zenoh::zenoh_visualization_key::neuron_visualization_key;
    use std::time::{Duration, Instant};
    use zenoh::qos::CongestionControl;

    /// A stand-in for FEAGI: its token, and packets on its visualization key
    struct Server {
        session: zenoh::Session,
        _token: zenoh::liveliness::LivelinessToken,
        visualization_key: String,
    }

    impl Server {
        fn start(shared_memory: bool) -> (Server, SocketAddr) {
            let address = std::net::TcpListener::bind("127.0.0.1:0")
                .and_then(|listener| listener.local_addr())
                .expect("a free port");
            let mut config = zenoh::Config::default();
            for (key, value) in [
                ("mode", "\"router\"".to_string()),
                ("listen/endpoints", format!("[\"ws/{address}\"]")),
                ("scouting/multicast/enabled", "false".to_string()),
                ("transport/shared_memory/enabled", shared_memory.to_string()),
            ] {
                config.insert_json5(key, &value).expect("a setting");
            }
            let session = zenoh::open(config).wait().expect("the server opens");

            let brain = FeagiNodeID::try_from_id_bytes([0x42; 8]).expect("an id");
            let mut roles = FeagiRoles::new();
            roles.set_role(FeagiRole::FeagiBrainVisualizationGeneration, true);
            roles.set_role(FeagiRole::FeagiBrainDesignerMode, true);
            let mut flags = FeagiNodeFlags::new();
            flags.set_roles(roles);
            let token_key = FeagiNodeLivelinessPath::key(
                &FeagiNodeLivelinessPathConfigurables::new(brain),
                flags,
            );
            let token = session
                .liveliness()
                .declare_token(token_key.as_str().to_string())
                .wait()
                .expect("a token");
            let visualization_key = neuron_visualization_key(brain).as_str().to_string();
            (
                Server {
                    session,
                    _token: token,
                    visualization_key,
                },
                address,
            )
        }

        /// Sends one packet, and waits until Brain Visualizer has it or `patience` is over
        fn send(
            &self,
            packet: &[u8],
            shared: &Mutex<SharedState>,
            patience: Duration,
        ) -> Option<Vec<u8>> {
            let put = self
                .session
                .put(self.visualization_key.clone(), packet.to_vec());
            put.congestion_control(CongestionControl::Block)
                .wait()
                .expect("a put");
            let started = Instant::now();
            while started.elapsed() < patience {
                if let Some(received) = shared.lock().unwrap().newest_visualization_packet.take() {
                    return Some(received);
                }
                thread::sleep(Duration::from_micros(20));
            }
            None
        }
    }

    /// Sends large activity packets for up to 5 seconds. Every one received has to be whole. Returns whether one
    /// came through shared memory
    fn large_packets_use_shared_memory(server_allows: bool) -> bool {
        let (server, address) = Server::start(server_allows);
        let shared = Arc::new(Mutex::new(SharedState::default()));
        let connection = open_connection(address, &shared).expect("connects");
        let started = Instant::now();
        // Zenoh sets shared memory up when it is first needed. The first packets go over the network meanwhile, or
        // come before the server knows of the subscription
        while started.elapsed() < Duration::from_secs(5)
            && shared.lock().unwrap().shared_memory_packet_count == 0
        {
            let seed = started.elapsed().as_micros() as usize;
            let packet: Vec<u8> = (0..205_063).map(|at| (at * 31 + seed) as u8).collect();
            if let Some(received) = server.send(&packet, &shared, Duration::from_millis(500)) {
                assert!(received == packet, "the packet arrives as it was sent");
            }
        }
        let (received, through_shared_memory) = {
            let state = shared.lock().unwrap();
            (
                state.received_packet_count,
                state.shared_memory_packet_count,
            )
        };
        connection.close();
        assert!(received > 0, "no packet arrived");
        through_shared_memory > 0
    }

    #[test]
    fn large_activity_packets_come_through_shared_memory() {
        assert!(large_packets_use_shared_memory(true));
    }

    #[test]
    fn large_activity_packets_come_over_the_network_when_feagi_has_shared_memory_off() {
        assert!(!large_packets_use_shared_memory(false));
    }

    /// Run with: `SHM=0 PACKET=205063 PACKETS=1000 cargo test --release measures_packets -- --ignored --nocapture`
    #[test]
    #[ignore = "a measurement, not a check"]
    fn measures_packets() {
        let setting = |name: &str, default: usize| {
            std::env::var(name)
                .ok()
                .and_then(|value| value.parse().ok())
                .unwrap_or(default)
        };
        let (shared_memory, bytes, packets) = (
            setting("SHM", 1) == 1,
            setting("PACKET", 205_063),
            setting("PACKETS", 1000),
        );
        let (server, address) = Server::start(shared_memory);
        let shared = Arc::new(Mutex::new(SharedState::default()));
        let connection = open_connection(address, &shared).expect("connects");
        let packet = vec![7_u8; bytes];
        for _ in 0..50 {
            let _ = server.send(&packet, &shared, Duration::from_millis(100));
        }
        let before = shared.lock().unwrap().shared_memory_packet_count;
        let mut times: Vec<Duration> = (0..packets)
            .map(|_| {
                let started = Instant::now();
                server
                    .send(&packet, &shared, Duration::from_secs(5))
                    .expect("the packet arrives");
                started.elapsed()
            })
            .collect();
        times.sort();
        let through_shared_memory = shared.lock().unwrap().shared_memory_packet_count - before;
        connection.close();
        println!(
            "MEASURE shm={shared_memory} bytes={bytes} packets={packets} median={:?} p95={:?} in_shared_memory={through_shared_memory}",
            times[packets / 2],
            times[packets * 95 / 100]
        );
    }

    /// Whether FEAGI comes to see Brain Visualizer's token as `present` within 5 seconds
    fn sees_brain_visualizer(server: &Server, present: bool) -> bool {
        let started = Instant::now();
        while started.elapsed() < Duration::from_secs(5) {
            let replies = server
                .session
                .liveliness()
                .get(format!("{FEAGI_KEY_ROOT}/**"))
                .wait()
                .expect("a liveliness query");
            let mut seen = false;
            while let Ok(reply) = replies.recv() {
                if let Ok(sample) = reply.result() {
                    seen |= !is_brain_liveliness_key(sample.key_expr().as_str());
                }
            }
            if seen == present {
                return true;
            }
            thread::sleep(Duration::from_millis(20));
        }
        false
    }

    #[test]
    fn leaving_while_connecting_leaves_no_token_behind() {
        let (server, address) = Server::start(false);
        for leaves in [false, true] {
            let shared = Arc::new(Mutex::new(SharedState {
                connecting: true,
                ..SharedState::default()
            }));
            if leaves {
                leave_network(&shared);
            }
            let result = open_connection(address, &shared);
            assert!(result.is_ok() && sees_brain_visualizer(&server, true));
            finish_connecting(&shared, result);
            assert_eq!(shared.lock().unwrap().connection.is_some(), !leaves);
            leave_network(&shared);
            assert!(sees_brain_visualizer(&server, false), "leaves={leaves}");
        }
    }

    #[test]
    fn brain_liveliness_keys_are_told_apart() {
        let mut roles = FeagiRoles::new();
        roles.set_role(FeagiRole::FeagiBrainDesignerMode, true);
        let mut brain_flags = FeagiNodeFlags::new();
        brain_flags.set_roles(roles);

        assert!(is_brain_liveliness_key(&format!(
            "feagi/AAAAAAAAAAA=/{}",
            brain_flags.to_base64()
        )));
        assert!(!is_brain_liveliness_key(&format!(
            "feagi/AAAAAAAAAAA=/{}",
            brain_visualizer_flags().to_base64()
        )));
        assert!(!is_brain_liveliness_key("feagi/AAAAAAAAAAA="));
        assert!(!is_brain_liveliness_key(&format!(
            "other/AAAAAAAAAAA=/{}",
            brain_flags.to_base64()
        )));
    }

    #[test]
    fn server_addresses_parse() {
        let expected: SocketAddr = "127.0.0.1:7446".parse().unwrap();
        for text in [
            "127.0.0.1:7446",
            "ws/127.0.0.1:7446",
            "ws://127.0.0.1:7446/",
            " 127.0.0.1:7446 ",
        ] {
            assert_eq!(parse_server_address(text), Ok(expected), "{text}");
        }
        assert!(parse_server_address("").is_err());
        assert!(parse_server_address("ws://").is_err());
    }

    /// Manual: connects to a running designer brain server (feagi-core
    /// `cargo run --example designer_brain_server`) and prints the state as it changes.
    /// Stop the server partway through to see its token go away.
    ///
    /// Run with: `cargo test connects_to_brain_server -- --ignored --nocapture`. `FEAGI_ZENOH_ENDPOINT` names
    /// another server than the one on 127.0.0.1:7446. Prints how many activity packets came, and how many of them
    /// through shared memory
    #[test]
    #[ignore = "manual: needs a running brain server on 127.0.0.1:7446"]
    fn connects_to_brain_server() {
        let shared = Arc::new(Mutex::new(SharedState::default()));
        let endpoint =
            std::env::var("FEAGI_ZENOH_ENDPOINT").unwrap_or_else(|_| "127.0.0.1:7446".to_string());
        let address = parse_server_address(&endpoint).unwrap();
        let mut largest = 0;
        let connection = open_connection(address, &shared).expect("connects to the brain server");
        let mut last = None;
        let started = std::time::Instant::now();
        while started.elapsed() < std::time::Duration::from_secs(10) {
            let state = {
                let mut shared = shared.lock().unwrap();
                shared.connection = None;
                largest = largest.max(
                    shared
                        .newest_visualization_packet
                        .take()
                        .map_or(0, |packet| packet.len()),
                );
                (
                    shared.brain_keys.len(),
                    shared.brain_keys.iter().next().cloned(),
                )
            };
            if last.as_ref() != Some(&state) {
                println!(
                    "{:.1}s: {} brain(s) seen {:?}",
                    started.elapsed().as_secs_f32(),
                    state.0,
                    state.1
                );
                last = Some(state);
            }
            thread::sleep(std::time::Duration::from_millis(100));
        }
        let (received, through_shared_memory) = {
            let state = shared.lock().unwrap();
            (
                state.received_packet_count,
                state.shared_memory_packet_count,
            )
        };
        println!("{received} packets, {through_shared_memory} through shared memory, largest {largest} bytes");
        connection.close();
    }
}
