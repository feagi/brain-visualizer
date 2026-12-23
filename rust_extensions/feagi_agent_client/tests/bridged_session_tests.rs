//! Bridged (thread-free, socket-free) registration against a real FEAGI agent server.
//!
//! The server is the same `FeagiAgentHandler` as in `heartbeat_liveness_tests.rs`. The "browser"
//! is played by this test: it owns a real client socket (the newer SDK's std requester, standing
//! in for Godot's `WebSocketPeer`) and shuttles bytes in-process between that socket and a
//! [`WebSession`], the same loop `FeagiAgentWebLink.gd` runs per frame.

use std::net::{Ipv4Addr, TcpListener};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use base64::Engine;
use feagi_agent_client::heartbeat::HeartbeatConfig;
use feagi_agent_client::web_session::{WebSession, WebState};
use feagi_agent_server::server::auth::DummyAuth;
use feagi_agent_server::server::{AgentLivenessConfig, FeagiAgentHandler};
use feagi_io_server::protocol_implementations::websocket::websocket_std::{
    FeagiWebSocketClientRequesterProperties, FeagiWebSocketServerPublisherProperties,
    FeagiWebSocketServerRouterProperties,
};
use feagi_io_server::traits_and_enums::client::{
    FeagiClientRequester, FeagiClientRequesterProperties,
};
use feagi_io_server::traits_and_enums::shared::FeagiEndpointState;

const SERVER_HEARTBEAT_TIMEOUT: Duration = Duration::from_millis(600);
const SERVER_STEP: Duration = Duration::from_millis(2);

fn reserve_free_port() -> u16 {
    TcpListener::bind((Ipv4Addr::LOCALHOST, 0))
        .expect("bind")
        .local_addr()
        .expect("addr")
        .port()
}

#[derive(Default)]
struct ServerProbe {
    registered: Mutex<Vec<String>>,
    stop: AtomicBool,
    force_deregister_all: AtomicBool,
}

struct TestServer {
    probe: Arc<ServerProbe>,
    thread: Option<JoinHandle<()>>,
    registration_url: String,
}

impl TestServer {
    fn start() -> Self {
        let registration_bind = format!("{}:{}", Ipv4Addr::LOCALHOST, reserve_free_port());
        let registration_url = format!("ws://{registration_bind}");
        let visualization_bind = format!("{}:{}", Ipv4Addr::LOCALHOST, reserve_free_port());
        let visualization_url = format!("ws://{visualization_bind}");
        let probe = Arc::new(ServerProbe::default());
        let probe_t = Arc::clone(&probe);
        let url_t = registration_url.clone();
        let (ready_tx, ready_rx) = std::sync::mpsc::channel::<Result<(), String>>();
        let thread = thread::spawn(move || {
            let mut handler = FeagiAgentHandler::new_with_liveness_config(
                Box::new(DummyAuth {}),
                AgentLivenessConfig {
                    heartbeat_timeout: SERVER_HEARTBEAT_TIMEOUT,
                    stale_check_interval: SERVER_HEARTBEAT_TIMEOUT / 12,
                },
            );
            let started = (|| -> Result<(), String> {
                let router = FeagiWebSocketServerRouterProperties::new_with_remote(
                    &registration_bind,
                    &url_t,
                )
                .map_err(|e| e.to_string())?;
                handler
                    .add_and_start_command_control_server(Box::new(router))
                    .map_err(|e| e.to_string())?;
                let publisher = FeagiWebSocketServerPublisherProperties::new(
                    &visualization_bind,
                    &visualization_url,
                )
                .map_err(|e| e.to_string())?;
                handler.add_publisher_server(Box::new(publisher));
                Ok(())
            })();
            let ok = started.is_ok();
            let _ = ready_tx.send(started);
            if !ok {
                return;
            }
            while !probe_t.stop.load(Ordering::SeqCst) {
                if probe_t.force_deregister_all.swap(false, Ordering::SeqCst) {
                    handler.force_deregister_all_agents("integration test");
                }
                let _ = handler.poll_command_and_control();
                let ids: Vec<String> = handler
                    .get_all_registered_agents()
                    .keys()
                    .map(|id| id.to_base64())
                    .collect();
                if let Ok(mut slot) = probe_t.registered.lock() {
                    *slot = ids;
                }
                thread::sleep(SERVER_STEP);
            }
        });
        ready_rx
            .recv_timeout(Duration::from_secs(5))
            .expect("server ready")
            .expect("server start");
        Self {
            probe,
            thread: Some(thread),
            registration_url,
        }
    }

    fn registered(&self) -> Vec<String> {
        self.probe
            .registered
            .lock()
            .map(|v| v.clone())
            .unwrap_or_default()
    }
}

impl Drop for TestServer {
    fn drop(&mut self) {
        self.probe.stop.store(true, Ordering::SeqCst);
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

fn descriptor_b64(name: &str) -> String {
    let mut bytes = [0u8; 48];
    bytes[4..14].copy_from_slice(b"neuraville");
    bytes[24..24 + name.len()].copy_from_slice(name.as_bytes());
    bytes[44..48].copy_from_slice(&1u32.to_le_bytes());
    base64::engine::general_purpose::STANDARD.encode(bytes)
}

fn token_b64() -> String {
    base64::engine::general_purpose::STANDARD.encode([0u8; 32])
}

/// Stand-in for Godot's WebSocketPeer + the per-frame loop of FeagiAgentWebLink.gd.
struct Shuttle {
    session: WebSession,
    socket: Box<dyn FeagiClientRequester>,
    opened: bool,
}

impl Shuttle {
    fn start(server: &TestServer, name: &str, interval: Duration, max_missed: i64) -> Self {
        let config = HeartbeatConfig::new(interval.as_secs_f64(), max_missed).expect("config");
        let session = WebSession::begin(
            &server.registration_url,
            &descriptor_b64(name),
            &token_b64(),
            config,
            Instant::now(),
        )
        .expect("begin");
        let props = FeagiWebSocketClientRequesterProperties::new(session.url()).expect("props");
        let mut socket = props.as_boxed_client_requester();
        socket.request_connect().expect("socket connect");
        Self {
            session,
            socket,
            opened: false,
        }
    }

    /// One frame of the link loop. Returns the session's tick state.
    fn frame(&mut self) -> WebState {
        let state = self.socket.poll().clone();
        match state {
            FeagiEndpointState::ActiveWaiting | FeagiEndpointState::ActiveHasData => {
                if !self.opened {
                    self.opened = true;
                    self.session.link_opened();
                }
                while matches!(self.socket.poll(), FeagiEndpointState::ActiveHasData) {
                    let data = self
                        .socket
                        .consume_retrieved_response()
                        .expect("data")
                        .to_vec();
                    self.session.push_inbound(data);
                }
            }
            FeagiEndpointState::Errored(e) => {
                self.session.link_failed(&e.to_string());
                let _ = self.socket.confirm_error_and_close();
            }
            _ => {}
        }
        let report = self.session.tick(Instant::now());
        self.flush();
        report.state
    }

    fn flush(&mut self) {
        for frame in self.session.take_outbound() {
            self.socket.publish_request(&frame).expect("send frame");
        }
        if self.session.take_close_request() {
            let _ = self.socket.request_disconnect();
            self.session.link_closed();
        }
    }

    fn run_until(&mut self, limit: Duration, done: impl Fn(&Self, &WebState) -> bool) -> bool {
        let deadline = Instant::now() + limit;
        while Instant::now() < deadline {
            let state = self.frame();
            if done(self, &state) {
                return true;
            }
            thread::sleep(Duration::from_millis(2));
        }
        false
    }
}

fn wait_until(limit: Duration, condition: impl Fn() -> bool) -> bool {
    let deadline = Instant::now() + limit;
    while Instant::now() < deadline {
        if condition() {
            return true;
        }
        thread::sleep(SERVER_STEP);
    }
    condition()
}

fn register(server: &TestServer, name: &str) -> (Shuttle, String) {
    let mut shuttle = Shuttle::start(server, name, SERVER_HEARTBEAT_TIMEOUT / 6, 3);
    assert!(
        shuttle.run_until(Duration::from_secs(5), |_, s| *s == WebState::Registered),
        "bridged registration must complete"
    );
    let report = shuttle.session.tick(Instant::now());
    assert!(report.visualization_ws_url.starts_with("ws://"));
    (shuttle, report.agent_id_b64)
}

#[test]
fn bridged_registration_registers_and_heartbeats_past_three_server_timeouts() {
    let server = TestServer::start();
    let (mut shuttle, agent_id) = register(&server, "web-hb");
    assert!(wait_until(SERVER_HEARTBEAT_TIMEOUT, || server
        .registered()
        .contains(&agent_id)));
    shuttle.run_until(SERVER_HEARTBEAT_TIMEOUT * 4, |_, _| false);
    assert!(
        server.registered().contains(&agent_id),
        "same id after 4x timeout"
    );
    assert!(
        shuttle.session.is_alive(),
        "error: {}",
        shuttle.session.error()
    );
}

#[test]
fn bridged_session_dies_after_missed_acks_when_server_deregisters() {
    let server = TestServer::start();
    let (mut shuttle, agent_id) = register(&server, "web-dead");
    assert!(wait_until(SERVER_HEARTBEAT_TIMEOUT, || server
        .registered()
        .contains(&agent_id)));
    server
        .probe
        .force_deregister_all
        .store(true, Ordering::SeqCst);
    let allowed = SERVER_HEARTBEAT_TIMEOUT / 6 * 8;
    assert!(
        shuttle.run_until(allowed, |s, _| !s.session.is_alive()),
        "session must end within {allowed:?}"
    );
    assert!(!shuttle.session.error().is_empty());
}

#[test]
fn synchronous_stop_flushes_the_deregistration_frame_before_the_stale_timeout() {
    let server = TestServer::start();
    let (mut shuttle, agent_id) = register(&server, "web-flush");
    assert!(wait_until(SERVER_HEARTBEAT_TIMEOUT, || server
        .registered()
        .contains(&agent_id)));
    // stop_heartbeat path: queue the frame, flush it on the still-open socket, then close.
    assert!(
        shuttle.session.stop(),
        "a deregistration frame must be queued"
    );
    shuttle.flush();
    // Removed well before the 600 ms stale prune could have done it.
    assert!(
        wait_until(SERVER_HEARTBEAT_TIMEOUT / 3, || !server
            .registered()
            .contains(&agent_id)),
        "server must deregister the agent from the flushed frame"
    );
}

#[test]
fn deregistration_request_ends_the_session_confirmed() {
    let server = TestServer::start();
    let (mut shuttle, agent_id) = register(&server, "web-dereg");
    assert!(wait_until(SERVER_HEARTBEAT_TIMEOUT, || server
        .registered()
        .contains(&agent_id)));
    shuttle.session.request_deregistration();
    assert!(shuttle.run_until(Duration::from_secs(2), |s, _| !s.session.is_alive()));
    assert!(shuttle.session.deregistration_confirmed());
    assert!(wait_until(SERVER_HEARTBEAT_TIMEOUT, || !server
        .registered()
        .contains(&agent_id)));
}
