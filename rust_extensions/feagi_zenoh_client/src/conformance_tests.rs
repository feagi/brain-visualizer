//! The session engine against a real Zenoh 1.10.1 router session, the version feagi-core runs.
//!
//! The router listens on `ws/127.0.0.1:<free port>`. The engine's bytes are carried over a blocking
//! `tungstenite` WebSocket, one binary message per Zenoh batch, as Godot's WebSocketPeer does on the
//! web. Native only: the web build has no sockets.

use crate::link::{brain_visualizer_flags, Link, LinkState};
use feagi::feagi_basis::feagi_id::feagi_id::FeagiID;
use feagi::interop::node::feagi_node_flags::FeagiNodeFlags;
use feagi::interop::node::feagi_node_id::FeagiNodeID;
use feagi::interop::node::feagi_role::{FeagiRole, FeagiRoles};
use feagi::interop::transport::zenoh::zenoh_liveliness_path::{
    FeagiNodeLivelinessPath, FeagiNodeLivelinessPathConfigurables,
};
use feagi::interop::transport::zenoh::zenoh_visualization_key::neuron_visualization_key;
use std::collections::BTreeSet;
use std::net::TcpListener;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tungstenite::stream::MaybeTlsStream;
use tungstenite::{Message, WebSocket};
use zenoh::qos::CongestionControl;
use zenoh::sample::SampleKind;
use zenoh::Wait;

const BIG_PACKET_BYTES: usize = 205_063;

fn free_port() -> u16 {
    let listener = TcpListener::bind("127.0.0.1:0").expect("a free port");
    listener.local_addr().expect("an address").port()
}

fn brain_flags() -> FeagiNodeFlags {
    let mut roles = FeagiRoles::new();
    roles.set_role(FeagiRole::FeagiBrainVisualizationGeneration, true);
    roles.set_role(FeagiRole::FeagiBrainDesignerMode, true);
    let mut flags = FeagiNodeFlags::new();
    flags.set_roles(roles);
    flags
}

fn session(port: u16) -> zenoh::Session {
    let mut config = zenoh::Config::default();
    for (key, value) in [
        ("mode", "\"router\"".to_string()),
        ("listen/endpoints", format!("[\"ws/127.0.0.1:{port}\"]")),
        ("scouting/multicast/enabled", "false".to_string()),
    ] {
        config.insert_json5(key, &value).expect("a setting");
    }
    zenoh::open(config)
        .wait()
        .expect("the router session opens")
}

/// The engine, with a WebSocket to carry its bytes
struct Client {
    link: Link,
    socket: WebSocket<MaybeTlsStream<std::net::TcpStream>>,
    started: Instant,
    /// Visualization packets taken, in order
    packets: Vec<Vec<u8>>,
}

impl Client {
    fn connect(port: u16) -> Client {
        let (socket, _) =
            tungstenite::connect(format!("ws://127.0.0.1:{port}")).expect("the WebSocket opens");
        if let MaybeTlsStream::Plain(stream) = socket.get_ref() {
            stream
                .set_read_timeout(Some(Duration::from_millis(5)))
                .expect("a read timeout");
        }
        let mut seed =
            0x9E37_79B9_7F4A_7C15u64 ^ Instant::now().elapsed().as_nanos() as u64 ^ u64::from(port);
        let link = Link::new(Box::new(move |buffer: &mut [u8]| {
            for byte in buffer {
                seed ^= seed >> 12;
                seed ^= seed << 25;
                seed ^= seed >> 27;
                *byte = seed.wrapping_mul(0x2545_F491_4F6C_DD1D).to_le_bytes()[3];
            }
        }));
        let mut client = Client {
            link,
            socket,
            started: Instant::now(),
            packets: Vec::new(),
        };
        client.link.prepare();
        let now = client.now();
        client.link.link_opened(now);
        client
    }

    fn now(&self) -> u64 {
        self.started.elapsed().as_millis() as u64
    }

    /// One pass: read what is waiting, tick, write what the engine wants written
    fn pass(&mut self) {
        match self.socket.read() {
            Ok(Message::Binary(bytes)) => {
                let now = self.now();
                self.link.push_inbound(&bytes, now);
            }
            Ok(Message::Close(_)) => self.link.link_closed(),
            Ok(_) => {}
            Err(tungstenite::Error::Io(error))
                if matches!(
                    error.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) => {}
            Err(_) => self.link.link_closed(),
        }
        let now = self.now();
        self.link.tick(now);
        for bytes in self.link.take_outbound() {
            let _ = self.socket.send(Message::Binary(bytes));
        }
        if let Some(packet) = self.link.take_visualization_packet() {
            self.packets.push(packet);
        }
    }

    fn pump_for(&mut self, duration: Duration) {
        let end = Instant::now() + duration;
        while Instant::now() < end {
            self.pass();
        }
    }

    fn pump_until(&mut self, what: &str, timeout: Duration, condition: impl Fn(&Client) -> bool) {
        let end = Instant::now() + timeout;
        while !condition(self) {
            assert!(
                Instant::now() < end,
                "timed out waiting for {what}, state {:?}",
                self.link.state()
            );
            self.pass();
        }
    }
}

/// Every packet carries its number, and the rest follows from it, so a broken one shows
fn big_packet(index: u32) -> Vec<u8> {
    let mut packet = Vec::with_capacity(BIG_PACKET_BYTES);
    packet.extend_from_slice(&index.to_le_bytes());
    packet.extend(
        (4..BIG_PACKET_BYTES).map(|at| (at as u32).wrapping_mul(31).wrapping_add(index) as u8),
    );
    packet
}

fn is_whole(packet: &[u8]) -> Option<u32> {
    let index = u32::from_le_bytes(packet.get(..4)?.try_into().ok()?);
    (packet == big_packet(index).as_slice()).then_some(index)
}

#[test]
fn engine_conforms_to_a_zenoh_router() {
    let port = free_port();
    let router = session(port);

    // The server's side: a brain with its token, streaming visualization
    let brain = FeagiNodeID::try_from_id_bytes([0x42; 8]).expect("an id");
    let brain_token_key = FeagiNodeLivelinessPath::key(
        &FeagiNodeLivelinessPathConfigurables::new(brain),
        brain_flags(),
    )
    .as_str()
    .to_string();
    let visualization_key = neuron_visualization_key(brain).as_str().to_string();
    let mut brain_token = Some(
        router
            .liveliness()
            .declare_token(&brain_token_key)
            .wait()
            .expect("a token"),
    );
    let publisher = router
        .declare_publisher(visualization_key.clone())
        .congestion_control(CongestionControl::Drop)
        .wait()
        .expect("a publisher");

    // The server sees who is on the network, with what already is
    let seen: Arc<Mutex<BTreeSet<String>>> = Arc::default();
    let seen_by_server = Arc::clone(&seen);
    let _watch = router
        .liveliness()
        .declare_subscriber("feagi/**")
        .history(true)
        .callback(move |sample| {
            let mut seen = seen_by_server.lock().expect("lock");
            match sample.kind() {
                SampleKind::Put => seen.insert(sample.key_expr().as_str().to_string()),
                SampleKind::Delete => seen.remove(sample.key_expr().as_str()),
            };
        })
        .wait()
        .expect("a liveliness subscriber");

    // Presence, both ways
    let mut client = Client::connect(port);
    client.pump_until("the brain's token", Duration::from_secs(10), |client| {
        client.link.state() == LinkState::Connected
    });
    assert_eq!(client.link.brain_count(), 1);
    let own_key = FeagiNodeLivelinessPath::key(
        &FeagiNodeLivelinessPathConfigurables::new(client.link.node_id().expect("a node id")),
        brain_visualizer_flags(),
    )
    .as_str()
    .to_string();
    let deadline = Instant::now() + Duration::from_secs(5);
    while !seen.lock().expect("lock").contains(&own_key) {
        assert!(
            Instant::now() < deadline,
            "the server never saw the client's token {own_key}"
        );
        client.pass();
        std::thread::sleep(Duration::from_millis(5));
    }

    // Small packets arrive, in order
    for index in 0..10u8 {
        publisher.put(vec![index; 100]).wait().expect("a put");
        client.pump_for(Duration::from_millis(30));
    }
    assert_eq!(client.packets.len(), 10, "small packets");
    assert!(client
        .packets
        .iter()
        .enumerate()
        .all(|(index, packet)| *packet == vec![index as u8; 100]));
    client.packets.clear();

    // 205,063-byte packets, 20 a second for 5 seconds, each joined from pieces and whole
    let started = Instant::now();
    for index in 0..100u32 {
        publisher.put(big_packet(index)).wait().expect("a put");
        let next = started + Duration::from_millis(50 * u64::from(index + 1));
        while Instant::now() < next {
            client.pass();
        }
    }
    client.pump_for(Duration::from_millis(300));
    let indexes: Vec<u32> = client
        .packets
        .iter()
        .map(|packet| is_whole(packet).expect("a whole packet"))
        .collect();
    assert_eq!(
        indexes,
        (0..100).collect::<Vec<u32>>(),
        "every packet whole and in order"
    );
    assert_eq!(client.link.received_packet_count(), 110);
    client.packets.clear();

    // The server's token withdrawn, and back
    brain_token
        .take()
        .expect("a token")
        .undeclare()
        .wait()
        .expect("withdrawn");
    client.pump_until("the token gone", Duration::from_secs(5), |client| {
        client.link.state() == LinkState::WaitingForServer
    });
    brain_token = Some(
        router
            .liveliness()
            .declare_token(&brain_token_key)
            .wait()
            .expect("a token"),
    );
    client.pump_until("the token back", Duration::from_secs(5), |client| {
        client.link.state() == LinkState::Connected
    });
    publisher.put(big_packet(7)).wait().expect("a put");
    client.pump_for(Duration::from_millis(300));
    assert_eq!(
        client
            .packets
            .iter()
            .map(|packet| is_whole(packet))
            .collect::<Vec<_>>(),
        vec![Some(7)]
    );

    // The server closing
    drop(brain_token);
    drop(publisher);
    router.close().wait().expect("the router closes");
    client.pump_until("the server closing", Duration::from_secs(10), |client| {
        matches!(client.link.state(), LinkState::Failed(_))
    });
    let LinkState::Failed(error) = client.link.state() else {
        panic!("failed")
    };
    assert!(
        matches!(error.name(), "link_closed" | "server_closed"),
        "{error}"
    );
}

#[test]
fn leaving_withdraws_the_clients_token() {
    let port = free_port();
    let router = session(port);
    let seen: Arc<Mutex<BTreeSet<String>>> = Arc::default();
    let seen_by_server = Arc::clone(&seen);
    let _watch = router
        .liveliness()
        .declare_subscriber("feagi/**")
        .history(true)
        .callback(move |sample| {
            let mut seen = seen_by_server.lock().expect("lock");
            match sample.kind() {
                SampleKind::Put => seen.insert(sample.key_expr().as_str().to_string()),
                SampleKind::Delete => seen.remove(sample.key_expr().as_str()),
            };
        })
        .wait()
        .expect("a liveliness subscriber");

    let mut client = Client::connect(port);
    client.pump_until("the session", Duration::from_secs(10), |client| {
        client.link.state() == LinkState::WaitingForServer
    });
    let deadline = Instant::now() + Duration::from_secs(5);
    while seen.lock().expect("lock").is_empty() {
        assert!(Instant::now() < deadline, "the server never saw the client");
        client.pass();
    }
    client.link.request_close();
    client.pass();
    let deadline = Instant::now() + Duration::from_secs(5);
    while !seen.lock().expect("lock").is_empty() {
        assert!(Instant::now() < deadline, "the token stayed after leaving");
        std::thread::sleep(Duration::from_millis(10));
    }
    assert_eq!(client.link.state(), LinkState::Idle);
}
