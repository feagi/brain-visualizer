//! Thread-free, socket-free registration + heartbeat session (the web build's engine).
//!
//! A [`WebSession`] runs the feagi-agent `CommandControlAgent` over a [`BridgeHandle`]; the
//! caller (the Godot-facing `FeagiAgentWebClient`) shuttles bytes and calls [`WebSession::tick`]
//! once per frame. It is plain Rust so it is tested natively against a real FEAGI agent server.
//!
//! Order of events (architect change 1): connect first, register second. `tick` polls until the
//! bridge reports an active link, only then sends the registration request, waits for the
//! response, then hands the session to the shared [`HeartbeatTicker`].

use crate::agent_link::{
    decode_agent_descriptor, decode_auth_token, endpoint_to_string, AgentLink,
};
use crate::bridge::BridgeHandle;
use crate::heartbeat::{HeartbeatConfig, HeartbeatTicker, SessionLink, TickStatus};
use base64::Engine;
use feagi_agent::clients::{AgentRegistrationStatus, CommandControlAgent};
use feagi_agent::{AgentCapabilities, AgentDescriptor, AuthToken};
use feagi_io::traits_and_enums::shared::FeagiEndpointState;
use std::time::{Duration, Instant};

/// Registration budget, the same 30 s the native worker polls for.
pub const REGISTRATION_TIMEOUT: Duration = Duration::from_secs(30);

/// Coarse session state reported to GDScript.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WebState {
    /// Connecting or waiting for the registration response.
    Pending,
    /// Registered; heartbeating.
    Registered,
    /// Registration failed, or the session ended (reason in the report).
    Failed,
}

/// Result of one [`WebSession::tick`].
#[derive(Debug, Clone)]
pub struct TickReport {
    pub state: WebState,
    pub visualization_ws_url: String,
    pub agent_id_b64: String,
    pub error: String,
}

enum Phase {
    /// Waiting for the link to be active, then the registration response.
    Registering {
        started: Instant,
        request_sent: bool,
    },
    /// Registered and heartbeating.
    Registered {
        ticker: HeartbeatTicker,
        visualization_ws_url: String,
        agent_id_b64: String,
    },
    /// Ended; the error is empty for a clean end.
    Ended { error: String },
}

/// One bridged registration session.
pub struct WebSession {
    bridge: BridgeHandle,
    link: AgentLink,
    config: HeartbeatConfig,
    phase: Phase,
    /// Registration inputs, consumed when the request is sent.
    pending: Option<(AgentDescriptor, AuthToken)>,
    dereg_confirmed: bool,
}

impl WebSession {
    /// Validate inputs, build the agent over the bridge and start connecting (non-blocking).
    pub fn begin(
        url: &str,
        agent_b64: &str,
        token_b64: &str,
        config: HeartbeatConfig,
        now: Instant,
    ) -> Result<Self, String> {
        if url.trim().is_empty() {
            return Err("registration_ws_url is empty".to_string());
        }
        let descriptor = decode_agent_descriptor(agent_b64)?;
        let token = decode_auth_token(token_b64)?;
        let bridge = BridgeHandle::new(url.trim()).map_err(|e| format!("WebSocket URL: {e}"))?;
        let mut agent = CommandControlAgent::new(bridge.properties());
        agent
            .request_connect()
            .map_err(|e| format!("Connect: {e}"))?;
        Ok(Self {
            bridge,
            link: AgentLink { agent },
            config,
            phase: Phase::Registering {
                started: now,
                request_sent: false,
            },
            pending: Some((descriptor, token)),
            dereg_confirmed: false,
        })
    }

    /// URL GDScript must open for the carrier socket.
    pub fn url(&self) -> &str {
        self.bridge.url()
    }

    /// The carrier socket is open.
    pub fn link_opened(&self) {
        self.bridge.link_opened();
    }

    /// The carrier socket failed to open or broke.
    pub fn link_failed(&self, reason: &str) {
        self.bridge.link_failed(reason);
    }

    /// The carrier socket closed.
    pub fn link_closed(&self) {
        self.bridge.link_closed();
    }

    /// One frame received from the carrier socket.
    pub fn push_inbound(&self, frame: Vec<u8>) {
        self.bridge.push_inbound(frame);
    }

    /// Frames the SDK wants sent, oldest first.
    pub fn take_outbound(&self) -> Vec<Vec<u8>> {
        self.bridge.take_outbound()
    }

    /// True once when the SDK asked to close the carrier socket.
    pub fn take_close_request(&self) -> bool {
        self.bridge.take_close_request()
    }

    /// Whether the registered session is heartbeating.
    pub fn is_alive(&self) -> bool {
        matches!(self.phase, Phase::Registered { .. })
    }

    /// Why the session ended; empty while alive or after a clean end.
    pub fn error(&self) -> String {
        match &self.phase {
            Phase::Ended { error } => error.clone(),
            _ => String::new(),
        }
    }

    /// Whether FEAGI confirmed a requested deregistration.
    pub fn deregistration_confirmed(&self) -> bool {
        self.dereg_confirmed
    }

    /// Ask for a deregistration; later ticks send it and wait for the answer.
    pub fn request_deregistration(&mut self) {
        if let Phase::Registered { ticker, .. } = &mut self.phase {
            ticker.request_deregistration();
        }
    }

    /// Synchronous stop: queue the deregistration frame (when registered) without waiting for the
    /// answer, mark the session ended, and return whether a frame was queued. The caller must
    /// flush [`WebSession::take_outbound`] on the open socket before closing it.
    pub fn stop(&mut self) -> bool {
        let queued = self.is_alive() && self.link.send_deregistration().is_ok();
        if !matches!(self.phase, Phase::Ended { .. }) {
            self.phase = Phase::Ended {
                error: String::new(),
            };
        }
        queued
    }

    /// One pass: poll the SDK, advance registration or heartbeat, report the state.
    pub fn tick(&mut self, now: Instant) -> TickReport {
        match &self.phase {
            Phase::Registering {
                started,
                request_sent,
            } => {
                let (started, request_sent) = (*started, *request_sent);
                self.tick_registering(now, started, request_sent);
            }
            Phase::Registered { .. } => self.tick_registered(now),
            Phase::Ended { .. } => {}
        }
        self.report()
    }

    fn tick_registering(&mut self, now: Instant, started: Instant, request_sent: bool) {
        if now.duration_since(started) >= REGISTRATION_TIMEOUT {
            self.end("Registration timeout".to_string());
            return;
        }
        let state = match self.link.agent.poll_for_messages() {
            Ok((state, _)) => state.clone(),
            Err(e) => {
                self.end(format!("Poll: {e}"));
                return;
            }
        };
        if !request_sent
            && matches!(
                state,
                FeagiEndpointState::ActiveWaiting | FeagiEndpointState::ActiveHasData
            )
        {
            if let Some((descriptor, token)) = self.pending.take() {
                if let Err(e) = self.link.agent.request_registration(
                    descriptor,
                    token,
                    vec![AgentCapabilities::ReceiveNeuronVisualizations],
                ) {
                    self.end(format!("Registration request: {e}"));
                    return;
                }
                if let Phase::Registering { request_sent, .. } = &mut self.phase {
                    *request_sent = true;
                }
            }
        }
        if let AgentRegistrationStatus::Registered(agent_id, endpoints) =
            self.link.agent.registration_status().clone()
        {
            let viz = endpoints
                .get(&AgentCapabilities::ReceiveNeuronVisualizations)
                .map(endpoint_to_string);
            match viz {
                Some(visualization_ws_url) => {
                    self.phase = Phase::Registered {
                        ticker: HeartbeatTicker::new(self.config, now),
                        visualization_ws_url,
                        agent_id_b64: base64::engine::general_purpose::STANDARD
                            .encode(agent_id.bytes()),
                    };
                }
                None => self.end(
                    "Registration succeeded but missing ReceiveNeuronVisualizations endpoint"
                        .to_string(),
                ),
            }
        }
    }

    fn tick_registered(&mut self, now: Instant) {
        let Phase::Registered { ticker, .. } = &mut self.phase else {
            return;
        };
        match ticker.step(&mut self.link, now) {
            TickStatus::Running => {}
            TickStatus::Dead(reason) | TickStatus::DeregistrationFailed(reason) => {
                self.link.disconnect();
                self.end(reason);
            }
            TickStatus::DeregistrationConfirmed => {
                self.dereg_confirmed = true;
                self.link.disconnect();
                self.end(String::new());
            }
        }
    }

    fn end(&mut self, error: String) {
        self.phase = Phase::Ended { error };
    }

    fn report(&self) -> TickReport {
        match &self.phase {
            Phase::Registering { .. } => TickReport {
                state: WebState::Pending,
                visualization_ws_url: String::new(),
                agent_id_b64: String::new(),
                error: String::new(),
            },
            Phase::Registered {
                visualization_ws_url,
                agent_id_b64,
                ..
            } => TickReport {
                state: WebState::Registered,
                visualization_ws_url: visualization_ws_url.clone(),
                agent_id_b64: agent_id_b64.clone(),
                error: String::new(),
            },
            Phase::Ended { error } => TickReport {
                state: WebState::Failed,
                visualization_ws_url: String::new(),
                agent_id_b64: String::new(),
                error: error.clone(),
            },
        }
    }
}
