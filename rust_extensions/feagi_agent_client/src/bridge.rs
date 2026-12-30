//! Byte bridge between the feagi-agent SDK and a transport Godot carries.
//!
//! The web export has no raw sockets and no threads, so the SDK's `CommandControlAgent` runs over
//! a [`BridgeRequester`]: a feagi-io `FeagiClientRequester` whose "socket" is a pair of queues
//! behind `Arc<Mutex<..>>`. GDScript owns the real `WebSocketPeer` and shuttles bytes:
//! inbound frames go in through [`BridgeHandle::push_inbound`], outbound frames come out of
//! [`BridgeHandle::take_outbound`]. Registration, heartbeat and deregistration messages stay the
//! SDK's own.
//!
//! Endpoint state mapping (the architect's contract):
//! - a fresh requester is `Inactive`; `request_connect` moves it to `Pending` and never blocks;
//! - `Pending` becomes `ActiveWaiting` once the link reports it opened; `publish_request` is
//!   only accepted while active, so callers connect first and register afterwards;
//! - queued inbound data makes it `ActiveHasData` until consumed;
//! - a failed link, or a link closed by the server while the requester is active, is `Errored`;
//! - `request_disconnect` / `confirm_error_and_close` ask GDScript to close the socket
//!   ([`BridgeHandle::take_close_request`]) and return the requester to `Inactive`.

use feagi_io::protocol_implementations::websocket::WebSocketUrl;
use feagi_io::traits_and_enums::client::{
    FeagiClient, FeagiClientRequester, FeagiClientRequesterProperties,
};
use feagi_io::traits_and_enums::shared::{FeagiEndpointState, TransportProtocolEndpoint};
use feagi_io::FeagiNetworkError;
use std::collections::VecDeque;
use std::sync::{Arc, Mutex, MutexGuard};

/// State of the carrier socket as reported by GDScript.
#[derive(Debug, Clone, PartialEq, Eq)]
enum LinkState {
    /// No socket (initial, or closed on purpose).
    Closed,
    /// Socket requested, not open yet.
    Connecting,
    /// Socket open.
    Open,
    /// Socket failed to open or dropped; the reason.
    Failed(String),
}

#[derive(Debug)]
struct BridgeQueues {
    outbound: VecDeque<Vec<u8>>,
    inbound: VecDeque<Vec<u8>>,
    link: LinkState,
    close_requested: bool,
}

impl BridgeQueues {
    fn new() -> Self {
        Self {
            outbound: VecDeque::new(),
            inbound: VecDeque::new(),
            link: LinkState::Closed,
            close_requested: false,
        }
    }
}

fn lock(shared: &Mutex<BridgeQueues>) -> MutexGuard<'_, BridgeQueues> {
    // A poisoned lock only means another holder panicked; the queues are still plain data.
    shared.lock().unwrap_or_else(|p| p.into_inner())
}

/// Carrier-side handle: what GDScript (through the web client) drives.
#[derive(Clone)]
pub struct BridgeHandle {
    shared: Arc<Mutex<BridgeQueues>>,
    url: WebSocketUrl,
}

impl BridgeHandle {
    /// New bridge for the registration URL (validated and normalized like a native endpoint).
    pub fn new(registration_ws_url: &str) -> Result<Self, FeagiNetworkError> {
        Ok(Self {
            shared: Arc::new(Mutex::new(BridgeQueues::new())),
            url: WebSocketUrl::new(registration_ws_url)?,
        })
    }

    /// The URL GDScript must open.
    pub fn url(&self) -> &str {
        self.url.as_str()
    }

    /// Properties object for `CommandControlAgent::new`.
    pub fn properties(&self) -> Box<dyn FeagiClientRequesterProperties> {
        Box::new(BridgeRequesterProperties {
            shared: Arc::clone(&self.shared),
            url: self.url.clone(),
        })
    }

    /// The socket is open.
    pub fn link_opened(&self) {
        let mut q = lock(&self.shared);
        if !(q.link == LinkState::Closed && q.close_requested) {
            q.link = LinkState::Open;
        }
    }

    /// The socket could not open or broke; `reason` is surfaced through the requester's `Errored`.
    pub fn link_failed(&self, reason: &str) {
        lock(&self.shared).link = LinkState::Failed(reason.to_string());
    }

    /// The socket closed. After a requested close this is the expected confirmation; otherwise
    /// the requester turns `Errored`.
    pub fn link_closed(&self) {
        let mut q = lock(&self.shared);
        if q.close_requested {
            q.link = LinkState::Closed;
        } else if q.link != LinkState::Closed {
            q.link = LinkState::Failed("connection closed by the server".to_string());
        }
    }

    /// One frame received from the socket.
    pub fn push_inbound(&self, frame: Vec<u8>) {
        lock(&self.shared).inbound.push_back(frame);
    }

    /// All frames the SDK queued for sending, oldest first.
    pub fn take_outbound(&self) -> Vec<Vec<u8>> {
        lock(&self.shared).outbound.drain(..).collect()
    }

    /// True once when the SDK asked to close the socket; GDScript must then close it.
    pub fn take_close_request(&self) -> bool {
        std::mem::take(&mut lock(&self.shared).close_requested)
    }

    /// Whether the SDK has frames waiting to be sent.
    pub fn has_outbound(&self) -> bool {
        !lock(&self.shared).outbound.is_empty()
    }
}

/// Properties half: hands out requesters that share the bridge queues.
struct BridgeRequesterProperties {
    shared: Arc<Mutex<BridgeQueues>>,
    url: WebSocketUrl,
}

impl FeagiClientRequesterProperties for BridgeRequesterProperties {
    fn as_boxed_client_requester(&self) -> Box<dyn FeagiClientRequester> {
        // Called on every connect/reset: each requester starts Inactive and must not see frames
        // that belong to an earlier one.
        {
            let mut q = lock(&self.shared);
            q.inbound.clear();
            q.outbound.clear();
        }
        Box::new(BridgeRequester {
            shared: Arc::clone(&self.shared),
            url: self.url.clone(),
            state: FeagiEndpointState::Inactive,
            current: Vec::new(),
        })
    }

    fn get_endpoint_target(&self) -> TransportProtocolEndpoint {
        TransportProtocolEndpoint::WebSocket(self.url.clone())
    }
}

/// The SDK-facing requester over the bridge queues.
pub struct BridgeRequester {
    shared: Arc<Mutex<BridgeQueues>>,
    url: WebSocketUrl,
    state: FeagiEndpointState,
    /// The frame handed out by `consume_retrieved_response` (the requester owns it).
    current: Vec<u8>,
}

impl BridgeRequester {
    fn close(&mut self) {
        let mut q = lock(&self.shared);
        q.close_requested = true;
        q.link = LinkState::Closed;
        q.inbound.clear();
        q.outbound.clear();
        self.state = FeagiEndpointState::Inactive;
    }
}

impl FeagiClient for BridgeRequester {
    fn poll(&mut self) -> &FeagiEndpointState {
        let q = lock(&self.shared);
        let active = match &self.state {
            FeagiEndpointState::Inactive => None,
            FeagiEndpointState::Errored(_) => None,
            FeagiEndpointState::Pending => match &q.link {
                LinkState::Open => Some(true),
                LinkState::Failed(reason) => {
                    self.state = FeagiEndpointState::Errored(FeagiNetworkError::CannotConnect(
                        reason.clone(),
                    ));
                    None
                }
                _ => None,
            },
            FeagiEndpointState::ActiveWaiting | FeagiEndpointState::ActiveHasData => {
                match &q.link {
                    LinkState::Failed(reason) => {
                        self.state = FeagiEndpointState::Errored(FeagiNetworkError::ReceiveFailed(
                            reason.clone(),
                        ));
                        None
                    }
                    LinkState::Closed => {
                        self.state = FeagiEndpointState::Errored(FeagiNetworkError::ReceiveFailed(
                            "link closed".to_string(),
                        ));
                        None
                    }
                    _ => Some(true),
                }
            }
        };
        if active.is_some() {
            self.state = if q.inbound.is_empty() {
                FeagiEndpointState::ActiveWaiting
            } else {
                FeagiEndpointState::ActiveHasData
            };
        }
        &self.state
    }

    fn request_connect(&mut self) -> Result<(), FeagiNetworkError> {
        if self.state != FeagiEndpointState::Inactive {
            return Err(FeagiNetworkError::CannotConnect(
                "bridge requester is not inactive".to_string(),
            ));
        }
        let mut q = lock(&self.shared);
        q.close_requested = false;
        q.link = match q.link {
            LinkState::Open => LinkState::Open,
            _ => LinkState::Connecting,
        };
        self.state = FeagiEndpointState::Pending;
        Ok(())
    }

    fn request_disconnect(&mut self) -> Result<(), FeagiNetworkError> {
        self.close();
        Ok(())
    }

    fn confirm_error_and_close(&mut self) -> Result<(), FeagiNetworkError> {
        self.close();
        Ok(())
    }

    fn get_endpoint_target(&self) -> TransportProtocolEndpoint {
        TransportProtocolEndpoint::WebSocket(self.url.clone())
    }
}

impl FeagiClientRequester for BridgeRequester {
    fn publish_request(&mut self, request: &[u8]) -> Result<(), FeagiNetworkError> {
        match self.poll() {
            FeagiEndpointState::ActiveWaiting | FeagiEndpointState::ActiveHasData => {
                lock(&self.shared).outbound.push_back(request.to_vec());
                Ok(())
            }
            other => Err(FeagiNetworkError::SendFailed(format!(
                "bridge requester is not active ({other:?})"
            ))),
        }
    }

    fn consume_retrieved_response(&mut self) -> Result<&[u8], FeagiNetworkError> {
        if !matches!(self.poll(), FeagiEndpointState::ActiveHasData) {
            return Err(FeagiNetworkError::ReceiveFailed(
                "no response data is available".to_string(),
            ));
        }
        match lock(&self.shared).inbound.pop_front() {
            Some(frame) => {
                self.current = frame;
                self.state = FeagiEndpointState::ActiveWaiting;
                Ok(&self.current)
            }
            None => Err(FeagiNetworkError::ReceiveFailed(
                "no response data is available".to_string(),
            )),
        }
    }

    fn as_boxed_requester_properties(&self) -> Box<dyn FeagiClientRequesterProperties> {
        Box::new(BridgeRequesterProperties {
            shared: Arc::clone(&self.shared),
            url: self.url.clone(),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn requester() -> (BridgeHandle, Box<dyn FeagiClientRequester>) {
        let handle = BridgeHandle::new("ws://localhost:9999").expect("url");
        let requester = handle.properties().as_boxed_client_requester();
        (handle, requester)
    }

    #[test]
    fn connect_is_pending_until_the_link_opens_and_publish_is_rejected_meanwhile() {
        let (handle, mut r) = requester();
        assert_eq!(*r.poll(), FeagiEndpointState::Inactive);
        r.request_connect().expect("connect");
        assert_eq!(*r.poll(), FeagiEndpointState::Pending);
        assert!(r.publish_request(b"x").is_err());
        handle.link_opened();
        assert_eq!(*r.poll(), FeagiEndpointState::ActiveWaiting);
        r.publish_request(b"hello").expect("publish");
        assert_eq!(handle.take_outbound(), vec![b"hello".to_vec()]);
    }

    #[test]
    fn inbound_frames_are_consumed_one_at_a_time() {
        let (handle, mut r) = requester();
        r.request_connect().expect("connect");
        handle.link_opened();
        handle.push_inbound(vec![1, 2]);
        handle.push_inbound(vec![3]);
        assert_eq!(*r.poll(), FeagiEndpointState::ActiveHasData);
        assert_eq!(r.consume_retrieved_response().expect("first"), &[1, 2]);
        assert_eq!(*r.poll(), FeagiEndpointState::ActiveHasData);
        assert_eq!(r.consume_retrieved_response().expect("second"), &[3]);
        assert_eq!(*r.poll(), FeagiEndpointState::ActiveWaiting);
    }

    #[test]
    fn failed_open_and_server_close_are_errored_and_close_is_requested_on_confirm() {
        let (handle, mut r) = requester();
        r.request_connect().expect("connect");
        handle.link_failed("refused");
        assert!(matches!(r.poll(), FeagiEndpointState::Errored(_)));
        r.confirm_error_and_close().expect("close");
        assert!(handle.take_close_request());
        assert!(
            !handle.take_close_request(),
            "close request is delivered once"
        );
        assert_eq!(*r.poll(), FeagiEndpointState::Inactive);

        let (handle, mut r) = requester();
        r.request_connect().expect("connect");
        handle.link_opened();
        assert_eq!(*r.poll(), FeagiEndpointState::ActiveWaiting);
        handle.link_closed();
        assert!(matches!(r.poll(), FeagiEndpointState::Errored(_)));
    }

    #[test]
    fn requested_disconnect_makes_the_close_confirmation_harmless() {
        let (handle, mut r) = requester();
        r.request_connect().expect("connect");
        handle.link_opened();
        r.request_disconnect().expect("disconnect");
        assert!(handle.take_close_request());
        handle.link_closed();
        assert_eq!(*r.poll(), FeagiEndpointState::Inactive);
    }

    #[test]
    fn new_requester_starts_inactive_and_drops_stale_frames() {
        let (handle, mut r) = requester();
        r.request_connect().expect("connect");
        handle.link_opened();
        handle.push_inbound(vec![9]);
        let props = r.as_boxed_requester_properties();
        let mut fresh = props.as_boxed_client_requester();
        assert_eq!(*fresh.poll(), FeagiEndpointState::Inactive);
        fresh.request_connect().expect("connect");
        assert_eq!(*fresh.poll(), FeagiEndpointState::ActiveWaiting);
    }
}
