//! Godot class for the web build: the Zenoh session without sockets or threads.
//!
//! GDScript (`FEAGIZenohWebLink.gd`) owns the `WebSocketPeer`. Each frame it reports the peer's open
//! and close, pushes every received message in, writes what `take_outbound()` returns, and calls
//! `tick()`. The class compiles on every target so the engine ([`crate::link::Link`]) is tested
//! natively; it is used on the web only.

use crate::link::{parse_ws_url, Entropy, Link, LinkState};
use godot::classes::Crypto;
use godot::prelude::*;

/// One Zenoh client session over a WebSocket that GDScript carries
#[derive(GodotClass)]
#[class(base=RefCounted)]
pub struct FeagiZenohWebClient {
    #[base]
    _base: Base<RefCounted>,
    link: Link,
}

#[godot_api]
impl IRefCounted for FeagiZenohWebClient {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            _base: base,
            link: Link::new(godot_entropy()),
        }
    }
}

/// Random bytes from Godot's own generator (the browser's crypto on the web)
fn godot_entropy() -> Entropy {
    Box::new(|buffer: &mut [u8]| {
        let mut crypto = Crypto::new_gd();
        let bytes = crypto.generate_random_bytes(i32::try_from(buffer.len()).unwrap_or(0));
        for (target, source) in buffer.iter_mut().zip(bytes.as_slice()) {
            *target = *source;
        }
    })
}

fn millis(now_ms: i64) -> u64 {
    u64::try_from(now_ms).unwrap_or(0)
}

#[godot_api]
impl FeagiZenohWebClient {
    /// Checks the server address (`host:port`, `ws/host:port`, `ws://host:port`, `wss://host:port`,
    /// a host name is not resolved) and prepares a session. Returns a Dictionary with success (bool),
    /// url (String, the WebSocket URL GDScript must open) and error (String)
    #[func]
    pub fn begin(&mut self, server_address: GString) -> VarDictionary {
        match parse_ws_url(&server_address.to_string()) {
            Ok(url) => {
                self.link.prepare();
                vdict!("success" => true, "url" => url, "error" => "")
            }
            Err(error) => vdict!("success" => false, "url" => "", "error" => error),
        }
    }

    /// The WebSocket is open: starts a new attempt, forgetting any earlier one
    #[func]
    pub fn link_opened(&mut self, now_ms: i64) {
        self.link.link_opened(millis(now_ms));
    }

    /// The WebSocket closed or failed to open
    #[func]
    pub fn link_closed(&mut self) {
        self.link.link_closed();
    }

    /// One binary message received on the WebSocket
    #[func]
    pub fn push_inbound(&mut self, bytes: PackedByteArray, now_ms: i64) {
        self.link.push_inbound(bytes.as_slice(), millis(now_ms));
    }

    /// The messages to send on the WebSocket, one binary message each, oldest first
    #[func]
    pub fn take_outbound(&mut self) -> Array<PackedByteArray> {
        let mut out = Array::new();
        for message in self.link.take_outbound() {
            out.push(&PackedByteArray::from(message.as_slice()));
        }
        out
    }

    /// Checks the server's lease and sends a KeepAlive when it is time. Call every frame
    #[func]
    pub fn tick(&mut self, now_ms: i64) {
        self.link.tick(millis(now_ms));
    }

    /// Returns a Dictionary with: state (String: idle, connecting, waiting_for_server,
    /// connected, failed), error (String), server_count (int), received_packet_count (int)
    #[func]
    pub fn poll_state(&self) -> VarDictionary {
        let state = self.link.state();
        let error = match &state {
            LinkState::Failed(error) => error.to_string(),
            _ => String::new(),
        };
        vdict!(
            "state" => state.as_str(),
            "error" => error,
            "server_count" => self.link.brain_count() as i64,
            "received_packet_count" => self.link.received_packet_count() as i64
        )
    }

    /// The newest visualization sample since the last call, or an empty array if none came
    #[func]
    pub fn take_visualization_packet(&mut self) -> PackedByteArray {
        match self.link.take_visualization_packet() {
            Some(bytes) => PackedByteArray::from(bytes.as_slice()),
            None => PackedByteArray::new(),
        }
    }

    /// Leave the network: queues a Close message, which `take_outbound()` returns. The state reads idle
    #[func]
    pub fn request_close(&mut self) {
        self.link.request_close();
    }
}
