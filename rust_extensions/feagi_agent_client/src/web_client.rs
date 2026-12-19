//! Godot class for the web build: bridged registration + heartbeat (no threads, no sockets).
//!
//! GDScript (`FeagiAgentWebLink.gd`) owns the `WebSocketPeer` and each frame: reports the peer's
//! open/close, pushes received packets in, sends `take_outbound()` frames, closes the peer when
//! `take_close_request()` says so, and calls `tick()`. The class compiles on every target so the
//! engine ([`crate::web_session::WebSession`]) is testable natively; it is used only on web.

use crate::heartbeat::HeartbeatConfig;
use crate::web_session::{WebSession, WebState};
use godot::prelude::*;
use std::time::Instant;

/// One bridged FEAGI registration session. A new `begin_registration` replaces the previous one.
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct FeagiAgentWebClient {
    #[base]
    _base: Base<RefCounted>,
    session: Option<WebSession>,
}

#[godot_api]
impl IRefCounted for FeagiAgentWebClient {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            _base: base,
            session: None,
        }
    }
}

#[godot_api]
impl FeagiAgentWebClient {
    /// Validate the inputs and start the (non-blocking) registration. Returns a Dictionary with
    /// success (bool), url (String, the registration WebSocket URL GDScript must open) and
    /// error (String). Heartbeat settings come from BV config and must both be > 0.
    #[func]
    pub fn begin_registration(
        &mut self,
        registration_ws_url: GString,
        agent_descriptor_b64: GString,
        auth_token_b64: GString,
        heartbeat_interval_s: f64,
        max_missed_heartbeat_acks: i64,
    ) -> VarDictionary {
        let failure = |error: String| vdict!("success" => false, "url" => "", "error" => error);
        let config = match HeartbeatConfig::new(heartbeat_interval_s, max_missed_heartbeat_acks) {
            Ok(config) => config,
            Err(error) => return failure(error),
        };
        self.session = None;
        match WebSession::begin(
            registration_ws_url.to_string().trim(),
            agent_descriptor_b64.to_string().trim(),
            auth_token_b64.to_string().trim(),
            config,
            Instant::now(),
        ) {
            Ok(session) => {
                let url = session.url().to_string();
                self.session = Some(session);
                vdict!("success" => true, "url" => url, "error" => "")
            }
            Err(error) => failure(error),
        }
    }

    /// The carrier WebSocket is open.
    #[func]
    pub fn link_opened(&mut self) {
        if let Some(s) = self.session.as_ref() {
            s.link_opened();
        }
    }

    /// The carrier WebSocket failed to open or broke.
    #[func]
    pub fn link_failed(&mut self, reason: GString) {
        if let Some(s) = self.session.as_ref() {
            s.link_failed(&reason.to_string());
        }
    }

    /// The carrier WebSocket closed.
    #[func]
    pub fn link_closed(&mut self) {
        if let Some(s) = self.session.as_ref() {
            s.link_closed();
        }
    }

    /// One binary packet received from the carrier WebSocket.
    #[func]
    pub fn push_inbound(&mut self, packet: PackedByteArray) {
        if let Some(s) = self.session.as_ref() {
            s.push_inbound(packet.to_vec());
        }
    }

    /// Frames the SDK wants sent on the carrier WebSocket, oldest first.
    #[func]
    pub fn take_outbound(&mut self) -> Array<PackedByteArray> {
        let mut out = Array::new();
        if let Some(s) = self.session.as_ref() {
            for frame in s.take_outbound() {
                out.push(&PackedByteArray::from(frame));
            }
        }
        out
    }

    /// True once when the SDK asked to close the carrier WebSocket.
    #[func]
    pub fn take_close_request(&mut self) -> bool {
        self.session
            .as_ref()
            .is_some_and(WebSession::take_close_request)
    }

    /// Advance the session by one pass. Returns a Dictionary with state ("pending", "registered"
    /// or "failed"), visualization_ws_url, agent_id_b64 and error.
    #[func]
    pub fn tick(&mut self) -> VarDictionary {
        let Some(session) = self.session.as_mut() else {
            return vdict!(
                "state" => "failed",
                "visualization_ws_url" => "",
                "agent_id_b64" => "",
                "error" => "no registration in progress"
            );
        };
        let report = session.tick(Instant::now());
        let state = match report.state {
            WebState::Pending => "pending",
            WebState::Registered => "registered",
            WebState::Failed => "failed",
        };
        vdict!(
            "state" => state,
            "visualization_ws_url" => report.visualization_ws_url,
            "agent_id_b64" => report.agent_id_b64,
            "error" => report.error
        )
    }

    /// Ask for a deregistration; later `tick` calls send it and wait for FEAGI's answer.
    #[func]
    pub fn request_deregistration(&mut self) {
        if let Some(s) = self.session.as_mut() {
            s.request_deregistration();
        }
    }

    /// True while the registered session is heartbeating.
    #[func]
    pub fn is_heartbeat_alive(&self) -> bool {
        self.session.as_ref().is_some_and(WebSession::is_alive)
    }

    /// Why the session ended. Empty while alive or after a clean end.
    #[func]
    pub fn get_heartbeat_error(&self) -> GString {
        match self.session.as_ref() {
            Some(s) => GString::from(s.error().as_str()),
            None => GString::new(),
        }
    }

    /// Synchronous stop. Queues the deregistration frame when registered (it is not awaited) and
    /// ends the session. Returns true when a frame was queued: the caller must then flush
    /// `take_outbound()` on the still-open WebSocket before closing it.
    #[func]
    pub fn stop_heartbeat(&mut self) -> bool {
        self.session.as_mut().is_some_and(WebSession::stop)
    }
}
