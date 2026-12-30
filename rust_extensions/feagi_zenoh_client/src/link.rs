//! The Zenoh session engine of the web client: bytes in, bytes out.
//!
//! No Godot types, no sockets, no threads and no clock: the caller carries the bytes (one binary
//! WebSocket message is one Zenoh batch, as zenoh-link-ws does) and passes the time in as
//! milliseconds. It speaks the Zenoh client side of the transport with Zenoh's own message code
//! (`zenoh-protocol`, `zenoh-codec`, `zenoh-buffers`), joins the network, announces Brain
//! Visualizer with a presence token, and keeps the neuron visualization of one FEAGI brain.
//!
//! Zenoh's rules are followed where its transport applies them to received data (`rx.rs`,
//! `defragmentation.rs`, `seq_num.rs` of zenoh-transport 1.10.1): frames and fragments are checked
//! against their sequence number per reliability, a fragmented message is delivered only when whole
//! and unbroken, and a first or drop mark restarts or clears the buffer.
//!
//! Nothing in the input may panic (the crate aborts on panic): no `unwrap`, `expect`, indexing or
//! arithmetic that can fail on received data. Every table has a limit, and going over one ends the
//! session with a named [`LinkError`].

use core::fmt;
use core::str::FromStr;
use core::time::Duration;
use feagi::{feagi_basis, interop};
use feagi_basis::feagi_id::feagi_id::FeagiID;
use interop::node::feagi_node_flags::FeagiNodeFlags;
use interop::node::feagi_node_id::FeagiNodeID;
use interop::node::feagi_role::{FeagiRole, FeagiRoles};
use interop::transport::zenoh::zenoh_liveliness_path::{
    FeagiNodeLivelinessPath, FeagiNodeLivelinessPathConfigurables, FEAGI_KEY_ROOT,
};
use interop::transport::zenoh::zenoh_visualization_key::{
    neuron_visualization_key, ALL_NEURON_VISUALIZATION_WILDCARD_KEY,
};
use std::collections::{BTreeMap, BTreeSet};
use zenoh_buffers::{
    buffer::SplitBuffer,
    reader::{HasReader, Reader},
    writer::HasWriter,
    ZSlice,
};
use zenoh_codec::{RCodec, WCodec, Zenoh080, Zenoh080Reliability};
use zenoh_protocol::core::{
    Bits, Field, Priority, Reliability, Resolution, WhatAmI, WireExpr, ZenohIdProto,
};
use zenoh_protocol::network::declare::{
    self, Declare, DeclareBody, DeclareSubscriber, DeclareToken,
};
use zenoh_protocol::network::interest::{Interest, InterestMode, InterestOptions};
use zenoh_protocol::network::{self, Mapping, NetworkBody, NetworkMessage};
use zenoh_protocol::transport::{
    self, init::ext::PatchType, Close, Fragment, Frame, InitSyn, KeepAlive, OpenSyn, TransportBody,
    TransportMessage,
};
use zenoh_protocol::zenoh::PushBody;

//region Limits

/// The most bytes one fragmented message may take together. Over it, the pieces are dropped
pub const MAX_MESSAGE_BYTES: usize = 32 * 1024 * 1024;
/// The most key expressions the server may have declared to us at once
pub const MAX_KEYS: usize = 256;
/// The most presence tokens of other nodes we keep at once
pub const MAX_TOKENS: usize = 256;
/// The most messages waiting to be taken out. The caller takes them every frame
pub const MAX_OUT_MESSAGES: usize = 64;
/// The longest key expression we keep. A longer one is dropped
pub const MAX_KEY_BYTES: usize = 1024;
/// How many times a node ID that another node already has is replaced before giving up
pub const MAX_NODE_ID_ATTEMPTS: usize = 8;

//endregion

//region Timing and ids

/// The lease we ask for: the server drops us after this long without any message from us
pub const OUR_LEASE_MS: u64 = 10_000;
/// KeepAlives go out when nothing was sent for this long, a quarter of our lease
pub const KEEP_ALIVE_MS: u64 = OUR_LEASE_MS / 4;
/// How long the server may take to answer our presence interest
pub const PROBE_TIMEOUT_MS: u64 = 5_000;

const PRESENCE_INTEREST_ID: u32 = 3;
const TOKEN_ID: u32 = 1;
const SUBSCRIBER_ID: u32 = 2;
const BATCH_SIZE: u16 = u16::MAX;

//endregion

//region Roles and keys

/// Brain Visualizer shows neural activity and edits genomes
pub fn brain_visualizer_flags() -> FeagiNodeFlags {
    let mut roles = FeagiRoles::new();
    roles.set_role(FeagiRole::FeagiViewerNeuronVisualizer, true);
    roles.set_role(FeagiRole::FeagiViewerEditor, true);
    let mut flags = FeagiNodeFlags::new();
    flags.set_roles(roles);
    flags
}

/// The key the node with this liveliness key streams its neuron visualization on
pub fn visualization_key_of(liveliness_key: &str) -> Option<String> {
    let (node_id, _) = FeagiNodeLivelinessPath::parse_any_key(liveliness_key)?;
    Some(neuron_visualization_key(node_id).as_str().to_string())
}

/// Whether `key` is the liveliness key (`feagi/<node id>/<flags>`) of a node with a FEAGI brain
/// role. Brain Visualizer's own token, and any other viewer or embodiment, is not
pub fn is_brain_liveliness_key(key: &str) -> bool {
    let mut segments = key.split('/');
    let (Some(root), Some(_node_id), Some(flags), None) = (
        segments.next(),
        segments.next(),
        segments.next(),
        segments.next(),
    ) else {
        return false;
    };
    if root != FEAGI_KEY_ROOT {
        return false;
    }
    FeagiNodeFlags::from_str(flags).is_ok_and(|flags| flags.get_roles().is_feagi_brain())
}

//endregion

//region Server address

/// The WebSocket URL for a server address. Accepts `host:port`, `ws/host:port`, `ws://host:port`
/// and `wss://host:port`, with an optional trailing `/`. The host may be a name, an IPv4 address
/// or an IPv6 address in brackets. Names are not resolved, the browser does that
pub fn parse_ws_url(text: &str) -> Result<String, String> {
    let text = text.trim();
    let (scheme, rest) = if let Some(rest) = text.strip_prefix("wss://") {
        ("wss", rest)
    } else if let Some(rest) = text.strip_prefix("ws://") {
        ("ws", rest)
    } else if let Some(rest) = text.strip_prefix("ws/") {
        ("ws", rest)
    } else {
        ("ws", text)
    };
    let host_port = rest.trim_end_matches('/');
    if host_port.is_empty() {
        return Err("zenoh server address is empty".to_string());
    }
    let (host, port) = if let Some(after_bracket) = host_port.strip_prefix('[') {
        let (host, tail) = after_bracket.split_once(']').ok_or_else(|| {
            format!("zenoh server address '{text}' is invalid: no closing bracket")
        })?;
        let port = tail
            .strip_prefix(':')
            .ok_or_else(|| format!("zenoh server address '{text}' has no port"))?;
        (host, port)
    } else {
        host_port
            .rsplit_once(':')
            .ok_or_else(|| format!("zenoh server address '{text}' has no port"))?
    };
    let host_ok = !host.is_empty()
        && host
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ':'));
    if !host_ok {
        return Err(format!("zenoh server address '{text}' has an invalid host"));
    }
    match port.parse::<u16>() {
        Ok(port) if port > 0 => {}
        _ => return Err(format!("zenoh server address '{text}' has an invalid port")),
    }
    Ok(if host.contains(':') {
        format!("{scheme}://[{host}]:{port}")
    } else {
        format!("{scheme}://{host}:{port}")
    })
}

//endregion

//region Errors and state

/// Why a session ended. Each is named, and its text is what Godot shows
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LinkError {
    /// The WebSocket closed or failed
    LinkClosed,
    /// The server closed the session after it was open
    ServerClosed {
        reason: u8,
    },
    /// The server refused the handshake
    HandshakeRefused {
        reason: u8,
    },
    /// The server refused the handshake, or answered, for another Zenoh protocol version
    VersionRefused {
        ours: u8,
        theirs: Option<u8>,
    },
    /// The server's answer asks for something this client does not do
    HandshakeInvalid(&'static str),
    /// A message that does not decode
    Undecodable,
    /// A sequence number outside the negotiated range
    SequenceOutOfRange,
    /// The server was silent for longer than its lease
    LeaseExpired,
    /// The server did not finish answering the presence interest in time
    ProbeTimedOut,
    /// Every node ID tried was already in use
    NodeIdTaken,
    TooManyKeys,
    TooManyTokens,
    OutQueueFull,
    /// Randomness for an ID could not be turned into one
    BadRandomness,
    /// A message could not be written
    EncodeFailed,
}

impl LinkError {
    /// A short stable name, for logs and tests
    pub fn name(&self) -> &'static str {
        match self {
            LinkError::LinkClosed => "link_closed",
            LinkError::ServerClosed { .. } => "server_closed",
            LinkError::HandshakeRefused { .. } => "handshake_refused",
            LinkError::VersionRefused { .. } => "version_refused",
            LinkError::HandshakeInvalid(_) => "handshake_invalid",
            LinkError::Undecodable => "undecodable",
            LinkError::SequenceOutOfRange => "sequence_out_of_range",
            LinkError::LeaseExpired => "lease_expired",
            LinkError::ProbeTimedOut => "probe_timed_out",
            LinkError::NodeIdTaken => "node_id_taken",
            LinkError::TooManyKeys => "too_many_keys",
            LinkError::TooManyTokens => "too_many_tokens",
            LinkError::OutQueueFull => "out_queue_full",
            LinkError::BadRandomness => "bad_randomness",
            LinkError::EncodeFailed => "encode_failed",
        }
    }
}

impl fmt::Display for LinkError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            LinkError::LinkClosed => write!(f, "connection to the zenoh server closed"),
            LinkError::ServerClosed { reason } => {
                write!(f, "server closed the zenoh session, reason {}", transport::close::reason_to_str(*reason))
            }
            LinkError::HandshakeRefused { reason } => {
                write!(f, "server refused the zenoh handshake, reason {}", transport::close::reason_to_str(*reason))
            }
            LinkError::VersionRefused { ours, theirs: Some(theirs) } => {
                write!(f, "zenoh protocol version refused: this client speaks version {ours}, the server version {theirs}")
            }
            LinkError::VersionRefused { ours, theirs: None } => write!(
                f,
                "zenoh protocol version refused: the server refused the handshake, most likely because it does not speak version {ours}"
            ),
            LinkError::HandshakeInvalid(what) => write!(f, "zenoh handshake invalid: {what}"),
            LinkError::Undecodable => write!(f, "undecodable zenoh message"),
            LinkError::SequenceOutOfRange => write!(f, "zenoh sequence number out of range"),
            LinkError::LeaseExpired => write!(f, "zenoh server silent longer than its lease"),
            LinkError::ProbeTimedOut => write!(f, "zenoh server did not answer the presence interest in time"),
            LinkError::NodeIdTaken => write!(f, "no free FEAGI node ID found"),
            LinkError::TooManyKeys => write!(f, "zenoh server declared more than {MAX_KEYS} key expressions"),
            LinkError::TooManyTokens => write!(f, "more than {MAX_TOKENS} nodes on the zenoh network"),
            LinkError::OutQueueFull => write!(f, "zenoh output queue over {MAX_OUT_MESSAGES} messages"),
            LinkError::BadRandomness => write!(f, "could not make a zenoh or node ID"),
            LinkError::EncodeFailed => write!(f, "could not write a zenoh message"),
        }
    }
}

/// Where the session is, as Godot reads it in `poll_state()["state"]`
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LinkState {
    /// Not started, or closed on request
    Idle,
    /// The WebSocket is not open yet, or the handshake and presence check are running
    Connecting,
    /// On the network, and no FEAGI brain's token is seen
    WaitingForServer,
    /// On the network, and a FEAGI brain's token is seen
    Connected,
    /// The session ended with an error
    Failed(LinkError),
}

impl LinkState {
    pub fn as_str(&self) -> &'static str {
        match self {
            LinkState::Idle => "idle",
            LinkState::Connecting => "connecting",
            LinkState::WaitingForServer => "waiting_for_server",
            LinkState::Connected => "connected",
            LinkState::Failed(_) => "failed",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
enum Phase {
    /// Nothing started
    Idle,
    /// Waiting for the WebSocket to open
    WaitingForLink,
    /// InitSyn sent
    InitSent,
    /// OpenSyn sent
    OpenSent,
    /// Open, the presence interest is out and its answer is awaited
    Probing {
        since_ms: u64,
    },
    /// Our token and subscription are declared
    Running,
    /// Closed on request
    Closed,
    Failed(LinkError),
}

//endregion

//region Brain choice

/// Which FEAGI brain is shown, and its newest packet. Stays with one brain for as long as it is on
/// the network, keeps only its newest packet, and gives it out once. The same rules as the desktop
/// client's shared state
#[derive(Default)]
pub struct BrainChoice {
    /// Liveliness keys of the FEAGI brains currently on the network
    brain_keys: BTreeSet<String>,
    /// The key the brain whose activity is shown streams its neuron visualization on
    visualization_key: Option<String>,
    newest_visualization_packet: Option<Vec<u8>>,
    received_packet_count: u64,
}

impl BrainChoice {
    pub fn add_brain(&mut self, liveliness_key: &str) {
        self.brain_keys.insert(liveliness_key.to_string());
        if self.visualization_key.is_none() {
            self.visualization_key = visualization_key_of(liveliness_key);
        }
    }

    pub fn remove_brain(&mut self, liveliness_key: &str) {
        self.brain_keys.remove(liveliness_key);
        if self.visualization_key == visualization_key_of(liveliness_key) {
            self.visualization_key = self
                .brain_keys
                .iter()
                .find_map(|key| visualization_key_of(key));
            self.newest_visualization_packet = None;
        }
    }

    pub fn clear(&mut self) {
        self.brain_keys.clear();
        self.visualization_key = None;
        self.newest_visualization_packet = None;
    }

    pub fn brain_count(&self) -> usize {
        self.brain_keys.len()
    }

    pub fn received_packet_count(&self) -> u64 {
        self.received_packet_count
    }

    pub fn visualization_key(&self) -> Option<&str> {
        self.visualization_key.as_deref()
    }

    fn wants(&self, key: &str) -> bool {
        self.visualization_key.as_deref() == Some(key)
    }

    fn keep_packet(&mut self, bytes: Vec<u8>) {
        self.newest_visualization_packet = Some(bytes);
        self.received_packet_count = self.received_packet_count.saturating_add(1);
    }

    /// The newest packet since the last call
    pub fn take_packet(&mut self) -> Option<Vec<u8>> {
        self.newest_visualization_packet.take()
    }
}

//endregion

//region Link

/// Receiving side of one reliability: the last sequence number, and the fragments being joined
#[derive(Default)]
struct RxChannel {
    sn: u32,
    /// The sequence number the next fragment of the message being joined must have
    defrag_sn: u32,
    defrag: Vec<u8>,
}

/// Fills the buffer with random bytes
pub type Entropy = Box<dyn FnMut(&mut [u8])>;

/// One Zenoh client session. [`Link::link_opened`] starts it on an open WebSocket
pub struct Link {
    entropy: Entropy,
    phase: Phase,
    now_ms: u64,
    last_heard_ms: u64,
    last_sent_ms: u64,
    zid: Option<ZenohIdProto>,
    node_id: Option<FeagiNodeID>,
    out: Vec<Vec<u8>>,
    /// Sequence numbers negotiated in the handshake
    mask: u32,
    fragmentation_markers: bool,
    tx_sn: u32,
    rx_reliable: RxChannel,
    rx_best_effort: RxChannel,
    /// The server's lease, from its OpenAck
    server_lease_ms: u64,
    /// Key expressions the server declared, by its ID. We declare none, so a receiver-mapped scope
    /// other than 0 is always unknown
    keys: BTreeMap<u16, String>,
    /// Presence tokens of the other nodes, by the server's declaration ID
    tokens: BTreeMap<u32, String>,
    brains: BrainChoice,
}

impl Link {
    /// `entropy` fills a buffer with random bytes, for the Zenoh ID and node ID of every attempt
    pub fn new(entropy: Entropy) -> Self {
        Self {
            entropy,
            phase: Phase::Idle,
            now_ms: 0,
            last_heard_ms: 0,
            last_sent_ms: 0,
            zid: None,
            node_id: None,
            out: Vec::new(),
            mask: 0,
            fragmentation_markers: false,
            tx_sn: 0,
            rx_reliable: RxChannel::default(),
            rx_best_effort: RxChannel::default(),
            server_lease_ms: OUR_LEASE_MS,
            keys: BTreeMap::new(),
            tokens: BTreeMap::new(),
            brains: BrainChoice::default(),
        }
    }

    /// Waits for the WebSocket to open: the state reads `connecting` from here
    pub fn prepare(&mut self) {
        self.reset();
        self.phase = Phase::WaitingForLink;
    }

    /// The WebSocket is open: a new attempt with a new Zenoh ID and node ID. Everything of an earlier
    /// attempt is forgotten
    pub fn link_opened(&mut self, now_ms: u64) {
        self.reset();
        self.now_ms = now_ms;
        self.last_heard_ms = now_ms;
        self.last_sent_ms = now_ms;

        let mut zid_bytes = [0u8; 16];
        (self.entropy)(&mut zid_bytes);
        if zid_bytes.iter().all(|byte| *byte == 0) {
            zid_bytes[0] = 1;
        }
        let Ok(zid) = ZenohIdProto::try_from(&zid_bytes[..]) else {
            return self.fail(LinkError::BadRandomness);
        };
        self.zid = Some(zid);
        if self.new_node_id().is_err() {
            return self.fail(LinkError::BadRandomness);
        }
        let mut sn_bytes = [0u8; 4];
        (self.entropy)(&mut sn_bytes);
        // The resolution is not known yet, the first number is masked when the handshake finishes
        self.tx_sn = u32::from_le_bytes(sn_bytes);

        self.phase = Phase::InitSent;
        self.send(
            InitSyn {
                version: zenoh_protocol::VERSION,
                whatami: WhatAmI::Client,
                zid,
                resolution: Resolution::default(),
                batch_size: BATCH_SIZE,
                ext_qos: None,
                ext_qos_link: None,
                // Off the web, Zenoh is built with shared memory and its messages have this field. This link never offers it
                #[cfg(not(target_os = "emscripten"))]
                ext_shm: None,
                ext_auth: None,
                ext_mlink: None,
                ext_lowlatency: None,
                ext_compression: None,
                ext_patch: PatchType::CURRENT,
                ext_region_name: None,
            }
            .into(),
        );
    }

    /// The WebSocket closed or failed
    pub fn link_closed(&mut self) {
        match self.phase {
            Phase::Failed(_) | Phase::Closed | Phase::Idle => {}
            _ => self.fail(LinkError::LinkClosed),
        }
    }

    /// Leave the network: a Close message is queued, and the state reads `idle`
    pub fn request_close(&mut self) {
        if matches!(self.phase, Phase::Failed(_) | Phase::Closed | Phase::Idle) {
            return;
        }
        if !matches!(self.phase, Phase::WaitingForLink) {
            self.send(
                Close {
                    reason: transport::close::reason::GENERIC,
                    session: true,
                }
                .into(),
            );
        }
        self.phase = Phase::Closed;
        self.brains.clear();
    }

    /// The messages to write to the WebSocket, one binary message each, oldest first
    pub fn take_outbound(&mut self) -> Vec<Vec<u8>> {
        std::mem::take(&mut self.out)
    }

    pub fn state(&self) -> LinkState {
        match &self.phase {
            Phase::Idle | Phase::Closed => LinkState::Idle,
            Phase::WaitingForLink | Phase::InitSent | Phase::OpenSent | Phase::Probing { .. } => {
                LinkState::Connecting
            }
            Phase::Running if self.brains.brain_count() == 0 => LinkState::WaitingForServer,
            Phase::Running => LinkState::Connected,
            Phase::Failed(error) => LinkState::Failed(error.clone()),
        }
    }

    pub fn brain_count(&self) -> usize {
        self.brains.brain_count()
    }

    pub fn received_packet_count(&self) -> u64 {
        self.brains.received_packet_count()
    }

    pub fn take_visualization_packet(&mut self) -> Option<Vec<u8>> {
        self.brains.take_packet()
    }

    pub fn node_id(&self) -> Option<FeagiNodeID> {
        self.node_id
    }

    /// Checks the lease and the presence answer, and sends a KeepAlive when it is time
    pub fn tick(&mut self, now_ms: u64) {
        self.now_ms = now_ms;
        if !self.is_open_phase() && !matches!(self.phase, Phase::InitSent) {
            return;
        }
        if self.lease_expired() {
            return self.fail(LinkError::LeaseExpired);
        }
        if let Phase::Probing { since_ms } = self.phase {
            if now_ms.saturating_sub(since_ms) > PROBE_TIMEOUT_MS {
                return self.fail(LinkError::ProbeTimedOut);
            }
        }
        if self.is_open_phase() && now_ms.saturating_sub(self.last_sent_ms) > KEEP_ALIVE_MS {
            self.send(KeepAlive.into());
        }
    }

    /// One binary WebSocket message, one Zenoh batch, received at `now_ms`
    pub fn push_inbound(&mut self, bytes: &[u8], now_ms: u64) {
        self.now_ms = now_ms;
        if matches!(
            self.phase,
            Phase::Idle | Phase::WaitingForLink | Phase::Closed | Phase::Failed(_)
        ) {
            return;
        }
        // After a long pause (a hidden page draws nothing) the server has given up on us already
        if self.lease_expired() {
            return self.fail(LinkError::LeaseExpired);
        }
        self.last_heard_ms = now_ms;

        let mut slice = ZSlice::from(bytes.to_vec());
        let mut reader = slice.reader();
        while reader.can_read() {
            if matches!(self.phase, Phase::Failed(_) | Phase::Closed) {
                return;
            }
            let message: TransportMessage = match Zenoh080::new().read(&mut reader) {
                Ok(message) => message,
                Err(_) => return self.fail(LinkError::Undecodable),
            };
            self.on_transport(message);
        }
    }

    fn reset(&mut self) {
        self.phase = Phase::Idle;
        self.zid = None;
        self.node_id = None;
        self.out.clear();
        self.mask = 0;
        self.fragmentation_markers = false;
        self.tx_sn = 0;
        self.rx_reliable = RxChannel::default();
        self.rx_best_effort = RxChannel::default();
        self.server_lease_ms = OUR_LEASE_MS;
        self.keys.clear();
        self.tokens.clear();
        self.brains.clear();
        self.brains.received_packet_count = 0;
    }

    fn is_open_phase(&self) -> bool {
        matches!(
            self.phase,
            Phase::OpenSent | Phase::Probing { .. } | Phase::Running
        )
    }

    fn lease_expired(&self) -> bool {
        let lease = if matches!(self.phase, Phase::Probing { .. } | Phase::Running) {
            self.server_lease_ms
        } else {
            OUR_LEASE_MS
        };
        self.now_ms.saturating_sub(self.last_heard_ms) > lease
    }

    fn fail(&mut self, error: LinkError) {
        if !matches!(self.phase, Phase::Failed(_) | Phase::Closed) {
            self.phase = Phase::Failed(error);
        }
    }

    fn new_node_id(&mut self) -> Result<(), ()> {
        let mut bytes = [0u8; 8];
        (self.entropy)(&mut bytes);
        let node_id = FeagiNodeID::try_from_id_bytes(bytes).map_err(|_| ())?;
        self.node_id = Some(node_id);
        Ok(())
    }

    //region Transport

    fn on_transport(&mut self, message: TransportMessage) {
        match message.body {
            TransportBody::InitAck(ack) => self.on_init_ack(ack),
            TransportBody::OpenAck(ack) => self.on_open_ack(ack),
            TransportBody::Frame(frame) => self.on_frame(frame),
            TransportBody::Fragment(fragment) => self.on_fragment(fragment),
            TransportBody::Close(close) => self.on_close(close),
            _ => {}
        }
    }

    fn on_close(&mut self, close: Close) {
        let reason = close.reason;
        let error = match self.phase {
            Phase::InitSent
                if matches!(
                    reason,
                    transport::close::reason::INVALID | transport::close::reason::UNSUPPORTED
                ) =>
            {
                LinkError::VersionRefused {
                    ours: zenoh_protocol::VERSION,
                    theirs: None,
                }
            }
            Phase::InitSent | Phase::OpenSent => LinkError::HandshakeRefused { reason },
            _ => LinkError::ServerClosed { reason },
        };
        self.fail(error);
    }

    fn on_init_ack(&mut self, ack: transport::InitAck) {
        if !matches!(self.phase, Phase::InitSent) {
            return;
        }
        if ack.version != zenoh_protocol::VERSION {
            return self.fail(LinkError::VersionRefused {
                ours: zenoh_protocol::VERSION,
                theirs: Some(ack.version),
            });
        }
        // The server may only lower what we offered
        let offered = Resolution::default().get(Field::FrameSN);
        let answered = ack.resolution.get(Field::FrameSN);
        if (answered as u8) > (offered as u8) {
            return self.fail(LinkError::HandshakeInvalid(
                "frame sequence number resolution above the offer",
            ));
        }
        if ack.ext_patch > PatchType::CURRENT {
            return self.fail(LinkError::HandshakeInvalid("patch above the offer"));
        }
        self.mask = sn_mask(answered);
        self.fragmentation_markers = ack.ext_patch.has_fragmentation_markers();
        self.tx_sn &= self.mask;
        self.phase = Phase::OpenSent;
        self.send(
            OpenSyn {
                lease: Duration::from_millis(OUR_LEASE_MS),
                initial_sn: self.tx_sn,
                cookie: ack.cookie,
                ext_qos: None,
                // Off the web, Zenoh is built with shared memory and its messages have this field. This link never offers it
                #[cfg(not(target_os = "emscripten"))]
                ext_shm: None,
                ext_auth: None,
                ext_mlink: None,
                ext_lowlatency: None,
                ext_compression: None,
                ext_remote_bound: None,
            }
            .into(),
        );
    }

    fn on_open_ack(&mut self, ack: transport::OpenAck) {
        if !matches!(self.phase, Phase::OpenSent) {
            return;
        }
        if ack.initial_sn & !self.mask != 0 {
            return self.fail(LinkError::SequenceOutOfRange);
        }
        // As Zenoh syncs the receiving side: as if a message with the number before it was received
        let start = if ack.initial_sn == 0 {
            self.mask.saturating_sub(1)
        } else {
            ack.initial_sn.saturating_sub(1)
        };
        self.rx_reliable.sn = start;
        self.rx_best_effort.sn = start;
        self.server_lease_ms = u64::try_from(ack.lease.as_millis()).unwrap_or(u64::MAX);
        self.phase = Phase::Probing {
            since_ms: self.now_ms,
        };
        // Who is on the network, now and from now on, before we announce ourselves
        self.network(NetworkBody::Interest(Interest {
            id: PRESENCE_INTEREST_ID,
            mode: InterestMode::CurrentFuture,
            options: InterestOptions::TOKENS + InterestOptions::KEYEXPRS,
            wire_expr: Some(wire_key(&format!("{FEAGI_KEY_ROOT}/**"))),
            ext_qos: network::interest::ext::QoSType::DEFAULT,
            ext_tstamp: None,
            ext_nodeid: network::interest::ext::NodeIdType::DEFAULT,
        }));
    }

    /// The presence answer is complete: pick a node ID no other node has, then announce
    fn finish_probe(&mut self) {
        let mut attempts = 0;
        while self.node_id_taken() {
            attempts += 1;
            if attempts >= MAX_NODE_ID_ATTEMPTS || self.new_node_id().is_err() {
                return self.fail(LinkError::NodeIdTaken);
            }
        }
        let Some(node_id) = self.node_id else {
            return self.fail(LinkError::BadRandomness);
        };
        let token_key = FeagiNodeLivelinessPath::key(
            &FeagiNodeLivelinessPathConfigurables::new(node_id),
            brain_visualizer_flags(),
        );
        self.phase = Phase::Running;
        self.declare(DeclareBody::DeclareToken(DeclareToken {
            id: TOKEN_ID,
            wire_expr: wire_key(token_key.as_str()),
        }));
        self.declare(DeclareBody::DeclareSubscriber(DeclareSubscriber {
            id: SUBSCRIBER_ID,
            wire_expr: wire_key(ALL_NEURON_VISUALIZATION_WILDCARD_KEY),
        }));
    }

    fn node_id_taken(&self) -> bool {
        let Some(ours) = self.node_id else {
            return false;
        };
        self.tokens.values().any(|key| {
            FeagiNodeLivelinessPath::parse_any_key(key).is_some_and(|(node_id, _)| node_id == ours)
        })
    }

    fn on_frame(&mut self, frame: Frame) {
        if !matches!(self.phase, Phase::Probing { .. } | Phase::Running)
            || frame.ext_qos.priority() != Priority::DEFAULT
        {
            return;
        }
        match self.verify_sn(frame.reliability, frame.sn) {
            Ok(true) => {}
            Ok(false) => return,
            Err(error) => return self.fail(error),
        }
        for message in frame.payload {
            self.on_network(message);
        }
    }

    fn on_fragment(&mut self, fragment: Fragment) {
        if !matches!(self.phase, Phase::Probing { .. } | Phase::Running)
            || fragment.ext_qos.priority() != Priority::DEFAULT
        {
            return;
        }
        let Fragment {
            reliability,
            more,
            sn,
            payload,
            ext_first,
            ext_drop,
            ..
        } = fragment;
        match self.verify_sn(reliability, sn) {
            Ok(true) => {}
            Ok(false) => return,
            Err(error) => return self.fail(error),
        }
        let markers = self.fragmentation_markers;
        let mask = self.mask;
        let channel = self.channel(reliability);
        if markers {
            if ext_first.is_some() {
                channel.defrag.clear();
            } else if channel.defrag.is_empty() {
                // The start was dropped
                return;
            }
            if ext_drop.is_some() {
                channel.defrag.clear();
                return;
            }
        }
        if channel.defrag.is_empty() {
            channel.defrag_sn = sn;
        }
        if sn != channel.defrag_sn
            || channel.defrag.len().saturating_add(payload.len()) > MAX_MESSAGE_BYTES
        {
            // A gap, or too big: the pieces so far can never be whole
            channel.defrag.clear();
            return;
        }
        channel.defrag_sn = channel.defrag_sn.wrapping_add(1) & mask;
        channel.defrag.extend_from_slice(payload.as_slice());
        if more {
            return;
        }
        let whole = std::mem::take(&mut channel.defrag);
        let mut slice = ZSlice::from(whole);
        let mut reader = slice.reader();
        let message: Result<NetworkMessage, _> =
            Zenoh080Reliability::new(reliability).read(&mut reader);
        if let Ok(message) = message {
            self.on_network(message);
        }
    }

    fn channel(&mut self, reliability: Reliability) -> &mut RxChannel {
        match reliability {
            Reliability::Reliable => &mut self.rx_reliable,
            Reliability::BestEffort => &mut self.rx_best_effort,
        }
    }

    /// Whether `sn` comes after the last number of this reliability, within half the range, as Zenoh
    /// checks. A number outside the range is an error
    fn verify_sn(&mut self, reliability: Reliability, sn: u32) -> Result<bool, LinkError> {
        let mask = self.mask;
        if sn & !mask != 0 {
            return Err(LinkError::SequenceOutOfRange);
        }
        let channel = self.channel(reliability);
        let gap = sn.wrapping_sub(channel.sn) & mask;
        if gap != 0 && gap & !(mask >> 1) == 0 {
            channel.sn = sn;
            return Ok(true);
        }
        Ok(false)
    }

    //endregion

    //region Network

    fn on_network(&mut self, message: NetworkMessage) {
        match message.body {
            NetworkBody::Declare(declare) => self.on_declare(declare),
            NetworkBody::Push(push) => {
                let PushBody::Put(put) = push.payload else {
                    return;
                };
                let Some(key) = self.resolve(&push.wire_expr) else {
                    return;
                };
                if self.brains.wants(&key) {
                    self.brains
                        .keep_packet(put.payload.contiguous().into_owned());
                }
            }
            _ => {}
        }
    }

    fn on_declare(&mut self, declare: Declare) {
        match declare.body {
            DeclareBody::DeclareFinal(_) => {
                if declare.interest_id == Some(PRESENCE_INTEREST_ID)
                    && matches!(self.phase, Phase::Probing { .. })
                {
                    self.finish_probe();
                }
            }
            DeclareBody::DeclareKeyExpr(d) => {
                let Some(key) = self.resolve(&d.wire_expr) else {
                    return;
                };
                if !self.keys.contains_key(&d.id) && self.keys.len() >= MAX_KEYS {
                    return self.fail(LinkError::TooManyKeys);
                }
                self.keys.insert(d.id, key);
            }
            DeclareBody::UndeclareKeyExpr(d) => {
                self.keys.remove(&d.id);
            }
            DeclareBody::DeclareToken(d) => {
                let Some(key) = self.resolve(&d.wire_expr) else {
                    return;
                };
                if !self.tokens.contains_key(&d.id) && self.tokens.len() >= MAX_TOKENS {
                    return self.fail(LinkError::TooManyTokens);
                }
                if let Some(old) = self.tokens.insert(d.id, key.clone()) {
                    if old != key {
                        self.brains.remove_brain(&old);
                    }
                }
                if is_brain_liveliness_key(&key) {
                    self.brains.add_brain(&key);
                }
            }
            DeclareBody::UndeclareToken(d) => {
                if let Some(key) = self.tokens.remove(&d.id) {
                    self.brains.remove_brain(&key);
                }
            }
            _ => {}
        }
    }

    /// The whole key of a wire expression. A scope the server did not declare gives `None`
    fn resolve(&self, expr: &WireExpr) -> Option<String> {
        let prefix: &str = if expr.scope == 0 {
            ""
        } else {
            match expr.mapping {
                Mapping::Sender => self.keys.get(&expr.scope)?.as_str(),
                // Our own declarations: we declare no key expressions
                Mapping::Receiver => return None,
            }
        };
        if prefix.len().saturating_add(expr.suffix.len()) > MAX_KEY_BYTES {
            return None;
        }
        Some(format!("{prefix}{}", expr.suffix))
    }

    fn declare(&mut self, body: DeclareBody) {
        self.network(NetworkBody::Declare(Declare {
            interest_id: None,
            ext_qos: declare::ext::QoSType::DECLARE,
            ext_tstamp: None,
            ext_nodeid: declare::ext::NodeIdType::DEFAULT,
            body,
        }));
    }

    fn network(&mut self, body: NetworkBody) {
        let sn = self.tx_sn;
        self.tx_sn = sn.wrapping_add(1) & self.mask;
        self.send(
            Frame {
                reliability: Reliability::Reliable,
                sn,
                ext_qos: transport::frame::ext::QoSType::DEFAULT,
                payload: vec![body.into()],
            }
            .into(),
        );
    }

    fn send(&mut self, message: TransportMessage) {
        if self.out.len() >= MAX_OUT_MESSAGES {
            return self.fail(LinkError::OutQueueFull);
        }
        let mut bytes = Vec::new();
        if Zenoh080::new()
            .write(&mut bytes.writer(), &message)
            .is_err()
        {
            return self.fail(LinkError::EncodeFailed);
        }
        self.out.push(bytes);
        self.last_sent_ms = self.now_ms;
    }

    //endregion

    #[cfg(test)]
    fn invariants_hold(&self) -> bool {
        self.rx_reliable.defrag.len() <= MAX_MESSAGE_BYTES
            && self.rx_best_effort.defrag.len() <= MAX_MESSAGE_BYTES
            && self.keys.len() <= MAX_KEYS
            && self.tokens.len() <= MAX_TOKENS
            && self.out.len() <= MAX_OUT_MESSAGES
            && self.keys.values().all(|key| key.len() <= MAX_KEY_BYTES)
    }
}

/// The largest sequence number of a resolution, as Zenoh's seq_num.rs
fn sn_mask(resolution: Bits) -> u32 {
    match resolution {
        Bits::U8 => u32::from(u8::MAX >> 1),
        Bits::U16 => u32::from(u16::MAX >> 2),
        Bits::U32 => u32::MAX >> 4,
        Bits::U64 => u32::MAX,
    }
}

fn wire_key(text: &str) -> WireExpr<'static> {
    WireExpr {
        scope: 0,
        suffix: text.to_string().into(),
        mapping: Mapping::Sender,
    }
}

//endregion

#[cfg(test)]
mod tests {
    use super::*;
    use zenoh_buffers::ZBuf;
    use zenoh_protocol::core::Encoding;
    use zenoh_protocol::network::declare::{
        common, DeclareFinal, DeclareKeyExpr, UndeclareKeyExpr, UndeclareToken,
    };
    use zenoh_protocol::network::{push, Push};
    use zenoh_protocol::transport::{fragment, InitAck, OpenAck};
    use zenoh_protocol::zenoh::Put;

    /// The largest number of the negotiated resolution (32 bits less the 4 Zenoh keeps)
    const MASK: u32 = u32::MAX >> 4;

    //region Helpers

    /// A small deterministic generator (xorshift64*) for the tests and the fuzzing
    struct Rng(u64);

    impl Rng {
        fn next(&mut self) -> u64 {
            self.0 ^= self.0 >> 12;
            self.0 ^= self.0 << 25;
            self.0 ^= self.0 >> 27;
            self.0.wrapping_mul(0x2545_F491_4F6C_DD1D)
        }
        fn below(&mut self, limit: usize) -> usize {
            (self.next() % limit.max(1) as u64) as usize
        }
        fn fill(&mut self, buffer: &mut [u8]) {
            for byte in buffer {
                *byte = self.next().to_le_bytes()[3];
            }
        }
    }

    fn new_link(seed: u64) -> Link {
        let mut rng = Rng(seed);
        Link::new(Box::new(move |buffer: &mut [u8]| rng.fill(buffer)))
    }

    fn encode(message: impl Into<TransportMessage>) -> Vec<u8> {
        let mut bytes = Vec::new();
        Zenoh080::new()
            .write(&mut bytes.writer(), &message.into())
            .expect("encodes");
        bytes
    }

    fn decode(bytes: &[u8]) -> TransportMessage {
        let mut slice = ZSlice::from(bytes.to_vec());
        let mut reader = slice.reader();
        Zenoh080::new().read(&mut reader).expect("decodes")
    }

    fn brain_flags() -> FeagiNodeFlags {
        let mut roles = FeagiRoles::new();
        roles.set_role(FeagiRole::FeagiBrainDesignerMode, true);
        let mut flags = FeagiNodeFlags::new();
        flags.set_roles(roles);
        flags
    }

    fn node(n: u8) -> FeagiNodeID {
        FeagiNodeID::try_from_id_bytes([n; 8]).expect("an id")
    }

    fn brain_key(n: u8) -> String {
        FeagiNodeLivelinessPath::key(
            &FeagiNodeLivelinessPathConfigurables::new(node(n)),
            brain_flags(),
        )
        .as_str()
        .to_string()
    }

    fn viz_key(n: u8) -> String {
        neuron_visualization_key(node(n)).as_str().to_string()
    }

    fn wire(scope: u16, suffix: &str, mapping: Mapping) -> WireExpr<'static> {
        WireExpr {
            scope,
            suffix: suffix.to_string().into(),
            mapping,
        }
    }

    fn declare_body(body: DeclareBody, interest_id: Option<u32>) -> NetworkBody {
        NetworkBody::Declare(Declare {
            interest_id,
            ext_qos: declare::ext::QoSType::DECLARE,
            ext_tstamp: None,
            ext_nodeid: declare::ext::NodeIdType::DEFAULT,
            body,
        })
    }

    fn token(id: u32, key: &str) -> NetworkBody {
        declare_body(
            DeclareBody::DeclareToken(DeclareToken {
                id,
                wire_expr: wire(0, key, Mapping::Sender),
            }),
            None,
        )
    }

    fn untoken(id: u32) -> NetworkBody {
        declare_body(
            DeclareBody::UndeclareToken(UndeclareToken {
                id,
                ext_wire_expr: common::ext::WireExprType::null(),
            }),
            None,
        )
    }

    fn final_of(interest: u32) -> NetworkBody {
        declare_body(DeclareBody::DeclareFinal(DeclareFinal), Some(interest))
    }

    fn put(expr: WireExpr<'static>, payload: &[u8]) -> NetworkBody {
        NetworkBody::Push(Push {
            wire_expr: expr,
            ext_qos: push::ext::QoSType::DEFAULT,
            ext_tstamp: None,
            ext_nodeid: push::ext::NodeIdType::DEFAULT,
            ext_ts_stack: None,
            payload: PushBody::Put(Put {
                timestamp: None,
                encoding: Encoding::empty(),
                ext_sinfo: None,
                #[cfg(not(target_os = "emscripten"))]
                ext_shm: None,
                ext_attachment: None,
                ext_unknown: Vec::new(),
                payload: ZBuf::from(ZSlice::from(payload.to_vec())),
            }),
        })
    }

    fn put_on(key: &str, payload: &[u8]) -> NetworkBody {
        put(wire(0, key, Mapping::Sender), payload)
    }

    fn init_ack(version: u8, patch: PatchType) -> Vec<u8> {
        encode(InitAck {
            version,
            whatami: WhatAmI::Router,
            zid: ZenohIdProto::try_from(&[9u8; 16][..]).expect("zid"),
            resolution: Resolution::default(),
            batch_size: BATCH_SIZE,
            cookie: ZSlice::from(vec![1, 2, 3]),
            ext_qos: None,
            ext_qos_link: None,
            // Off the web, Zenoh is built with shared memory and its messages have this field. This link never offers it
            #[cfg(not(target_os = "emscripten"))]
            ext_shm: None,
            ext_auth: None,
            ext_mlink: None,
            ext_lowlatency: None,
            ext_compression: None,
            ext_patch: patch,
            ext_region_name: None,
        })
    }

    fn open_ack(initial_sn: u32, lease_ms: u64) -> Vec<u8> {
        encode(OpenAck {
            lease: Duration::from_millis(lease_ms),
            initial_sn,
            ext_qos: None,
            // Off the web, Zenoh is built with shared memory and its messages have this field. This link never offers it
            #[cfg(not(target_os = "emscripten"))]
            ext_shm: None,
            ext_auth: None,
            ext_mlink: None,
            ext_lowlatency: None,
            ext_compression: None,
            ext_remote_bound: None,
        })
    }

    /// A link at the server's side of the conversation: it keeps the server's sequence numbers
    struct Rig {
        link: Link,
        now: u64,
        sn_reliable: u32,
        sn_best_effort: u32,
    }

    impl Rig {
        /// Opens up to, but not including, the presence answer
        fn probing(initial_sn: u32, seed: u64) -> Rig {
            let mut rig = Rig {
                link: new_link(seed),
                now: 1_000,
                sn_reliable: initial_sn,
                sn_best_effort: initial_sn,
            };
            rig.link.prepare();
            rig.link.link_opened(rig.now);
            let out = rig.link.take_outbound();
            assert_eq!(out.len(), 1, "InitSyn");
            rig.push(&init_ack(zenoh_protocol::VERSION, PatchType::CURRENT));
            let out = rig.link.take_outbound();
            assert_eq!(out.len(), 1, "OpenSyn");
            rig.push(&open_ack(initial_sn, OUR_LEASE_MS));
            let out = rig.link.take_outbound();
            assert_eq!(out.len(), 1, "presence interest");
            rig
        }

        /// Open and running, with no brain on the network
        fn running(initial_sn: u32, seed: u64) -> Rig {
            let mut rig = Rig::probing(initial_sn, seed);
            let answer = rig.frame(Reliability::Reliable, vec![final_of(PRESENCE_INTEREST_ID)]);
            rig.push(&answer);
            assert_eq!(rig.link.take_outbound().len(), 2, "token and subscription");
            assert_eq!(rig.link.state(), LinkState::WaitingForServer);
            rig
        }

        fn with_brain(initial_sn: u32, brain: u8) -> Rig {
            let mut rig = Rig::running(initial_sn, 5);
            rig.token(1, &brain_key(brain));
            assert_eq!(rig.link.state(), LinkState::Connected);
            rig
        }

        fn push(&mut self, bytes: &[u8]) {
            self.link.push_inbound(bytes, self.now);
        }

        fn frame(&mut self, reliability: Reliability, bodies: Vec<NetworkBody>) -> Vec<u8> {
            let sn = self.next_sn(reliability);
            encode(Frame {
                reliability,
                sn,
                ext_qos: transport::frame::ext::QoSType::DEFAULT,
                payload: bodies.into_iter().map(Into::into).collect(),
            })
        }

        fn next_sn(&mut self, reliability: Reliability) -> u32 {
            let counter = match reliability {
                Reliability::Reliable => &mut self.sn_reliable,
                Reliability::BestEffort => &mut self.sn_best_effort,
            };
            let sn = *counter;
            *counter = sn.wrapping_add(1) & MASK;
            sn
        }

        fn send(&mut self, bodies: Vec<NetworkBody>) {
            let bytes = self.frame(Reliability::Reliable, bodies);
            self.push(&bytes);
        }

        fn token(&mut self, id: u32, key: &str) {
            self.send(vec![token(id, key)]);
        }

        fn put(&mut self, key: &str, payload: &[u8]) {
            self.send(vec![put_on(key, payload)]);
        }

        /// A network message cut into pieces, as the server's batches carry them
        fn fragments(
            &mut self,
            reliability: Reliability,
            body: NetworkBody,
            pieces: usize,
        ) -> Vec<Vec<u8>> {
            let message: NetworkMessage = body.into();
            let mut whole = Vec::new();
            Zenoh080::new()
                .write(&mut whole.writer(), &message)
                .expect("encodes");
            let size = whole.len().div_ceil(pieces);
            let chunks: Vec<&[u8]> = whole.chunks(size).collect();
            let last = chunks.len() - 1;
            chunks
                .iter()
                .enumerate()
                .map(|(index, chunk)| {
                    let sn = self.next_sn(reliability);
                    self.piece(reliability, sn, index != last, index == 0, false, chunk)
                })
                .collect()
        }

        fn piece(
            &self,
            reliability: Reliability,
            sn: u32,
            more: bool,
            first: bool,
            dropped: bool,
            chunk: &[u8],
        ) -> Vec<u8> {
            encode(Fragment {
                reliability,
                more,
                sn,
                payload: ZSlice::from(chunk.to_vec()),
                ext_qos: fragment::ext::QoSType::DEFAULT,
                ext_first: first.then(fragment::ext::First::new),
                ext_drop: dropped.then(fragment::ext::Drop::new),
            })
        }

        fn taken(&mut self) -> Option<Vec<u8>> {
            self.link.take_visualization_packet()
        }
    }

    //endregion

    #[test]
    fn handshake_announces_the_viewer_roles_with_fresh_ids() {
        let mut first = Rig::probing(7, 1);
        let mut second = Rig::probing(7, 2);
        let mut link = new_link(3);
        link.link_opened(0);
        let TransportBody::InitSyn(syn) = decode(&link.take_outbound()[0]).body else {
            panic!("InitSyn")
        };
        assert_eq!(syn.version, zenoh_protocol::VERSION);
        assert_eq!(syn.whatami, WhatAmI::Client);
        assert_eq!(syn.ext_patch, PatchType::CURRENT);
        // New IDs for every attempt
        let first_id = first.link.node_id();
        first.link.link_opened(2_000);
        assert_ne!(first.link.node_id(), first_id);
        assert_ne!(first.link.node_id(), second.link.node_id());
        // The token carries the same roles as the desktop client
        let mut running = Rig::running(7, 4);
        running.link.link_closed();
        assert_eq!(running.link.state().as_str(), "failed");
        let answer = second.frame(Reliability::Reliable, vec![final_of(PRESENCE_INTEREST_ID)]);
        second.push(&answer);
        let out = second.link.take_outbound();
        let TransportBody::Frame(frame) = decode(&out[0]).body else {
            panic!("frame")
        };
        let NetworkBody::Declare(declare) = &frame.payload[0].body else {
            panic!("declare")
        };
        let DeclareBody::DeclareToken(token) = &declare.body else {
            panic!("token")
        };
        let (id, flags) = FeagiNodeLivelinessPath::parse_any_key(&token.wire_expr.suffix)
            .expect("a liveliness key");
        assert_eq!(Some(id), second.link.node_id());
        assert_eq!(flags, brain_visualizer_flags());
        let TransportBody::Frame(frame) = decode(&out[1]).body else {
            panic!("frame")
        };
        let NetworkBody::Declare(declare) = &frame.payload[0].body else {
            panic!("declare")
        };
        let DeclareBody::DeclareSubscriber(subscriber) = &declare.body else {
            panic!("subscriber")
        };
        assert_eq!(
            subscriber.wire_expr.suffix,
            ALL_NEURON_VISUALIZATION_WILDCARD_KEY
        );
    }

    #[test]
    fn numbers_wrap_around() {
        for initial in [0, 1, MASK - 1, MASK] {
            let mut rig = Rig::with_brain(initial, 1);
            let before = rig.link.received_packet_count();
            // Across the wrap, every number is accepted once
            for index in 0..6u8 {
                rig.put(&viz_key(1), &[index]);
                assert_eq!(
                    rig.taken(),
                    Some(vec![index]),
                    "initial {initial}, packet {index}"
                );
            }
            // The last number again, then the one before the first of these: both dropped
            let last = rig.sn_reliable.wrapping_sub(1) & MASK;
            let replay = encode(Frame {
                reliability: Reliability::Reliable,
                sn: last,
                ext_qos: transport::frame::ext::QoSType::DEFAULT,
                payload: vec![put_on(&viz_key(1), &[99]).into()],
            });
            rig.push(&replay);
            assert_eq!(rig.taken(), None, "replay at initial {initial}");
            assert_eq!(rig.link.received_packet_count(), before + 6);
            // A number half the range ahead is not after the last one
            let far = encode(Frame {
                reliability: Reliability::Reliable,
                sn: last.wrapping_add(MASK / 2 + 2) & MASK,
                ext_qos: transport::frame::ext::QoSType::DEFAULT,
                payload: vec![put_on(&viz_key(1), &[98]).into()],
            });
            rig.push(&far);
            assert_eq!(rig.taken(), None);
            // And a number outside the resolution ends the session
            let out_of_range = encode(Frame {
                reliability: Reliability::Reliable,
                sn: MASK + 1,
                ext_qos: transport::frame::ext::QoSType::DEFAULT,
                payload: vec![],
            });
            rig.push(&out_of_range);
            assert_eq!(
                rig.link.state(),
                LinkState::Failed(LinkError::SequenceOutOfRange)
            );
        }
    }

    #[test]
    fn a_message_cut_by_a_gap_is_dropped_and_the_next_one_arrives_whole() {
        let mut rig = Rig::with_brain(0, 1);
        let big: Vec<u8> = (0..3000u32).map(|n| n as u8).collect();
        let mut pieces = rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &big), 4);
        assert_eq!(pieces.len(), 4);
        pieces.remove(2); // lost in transit
        for piece in &pieces {
            rig.push(piece);
        }
        assert_eq!(rig.taken(), None);
        let whole = rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &big), 4);
        for piece in &whole {
            rig.push(piece);
        }
        assert_eq!(rig.taken(), Some(big));
        assert!(rig.link.invariants_hold());
    }

    #[test]
    fn a_message_cut_by_a_drop_mark_is_dropped_and_the_next_one_arrives_whole() {
        let mut rig = Rig::with_brain(0, 1);
        let big: Vec<u8> = (0..3000u32).map(|n| (n * 7) as u8).collect();
        let pieces = rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &big), 4);
        rig.push(&pieces[0]);
        rig.push(&pieces[1]);
        // The server dropped the rest and says so
        let sn = rig.next_sn(Reliability::Reliable);
        let mark = rig.piece(Reliability::Reliable, sn, false, false, true, &[]);
        rig.push(&mark);
        assert_eq!(rig.taken(), None);
        // A late piece with no start is dropped too
        let sn = rig.next_sn(Reliability::Reliable);
        let late = rig.piece(Reliability::Reliable, sn, false, false, false, &[1, 2, 3]);
        rig.push(&late);
        assert_eq!(rig.taken(), None);
        for piece in rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &big), 3) {
            rig.push(&piece);
        }
        assert_eq!(rig.taken(), Some(big));
        // A start mark restarts a message that was never finished
        let first = rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &[1; 900]), 3);
        rig.push(&first[0]);
        for piece in rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &[2; 900]), 3) {
            rig.push(&piece);
        }
        assert_eq!(rig.taken(), Some(vec![2; 900]));
    }

    #[test]
    fn reliable_and_best_effort_fragments_are_joined_apart() {
        let mut rig = Rig::with_brain(0, 1);
        let a: Vec<u8> = vec![0xAA; 2500];
        let b: Vec<u8> = vec![0xBB; 2500];
        let reliable = rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &a), 3);
        let best_effort = rig.fragments(Reliability::BestEffort, put_on(&viz_key(1), &b), 3);
        let mut seen = Vec::new();
        for (x, y) in reliable.iter().zip(&best_effort) {
            for piece in [x, y] {
                rig.push(piece);
                if let Some(packet) = rig.taken() {
                    seen.push(packet);
                }
            }
        }
        assert_eq!(seen, vec![a, b]);
    }

    #[test]
    fn a_message_over_the_size_limit_is_dropped() {
        let mut rig = Rig::with_brain(0, 1);
        let chunk = vec![0u8; 1024 * 1024];
        let sn = rig.next_sn(Reliability::Reliable);
        let first = rig.piece(Reliability::Reliable, sn, true, true, false, &chunk);
        rig.push(&first);
        let mut size = chunk.len();
        let mut pieces = 1;
        while size <= MAX_MESSAGE_BYTES + 2 * chunk.len() {
            let sn = rig.next_sn(Reliability::Reliable);
            let piece = rig.piece(Reliability::Reliable, sn, true, false, false, &chunk);
            rig.push(&piece);
            assert!(rig.link.invariants_hold(), "after {pieces} pieces");
            size += chunk.len();
            pieces += 1;
        }
        // The end of it is not a message either
        let sn = rig.next_sn(Reliability::Reliable);
        let last = rig.piece(Reliability::Reliable, sn, false, false, false, &[1, 2, 3]);
        rig.push(&last);
        assert_eq!(rig.taken(), None);
        assert_eq!(rig.link.state(), LinkState::Connected);
        for piece in rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &[5; 2000]), 2) {
            rig.push(&piece);
        }
        assert_eq!(rig.taken(), Some(vec![5; 2000]));
    }

    #[test]
    fn unknown_scopes_and_undeclared_keys_are_dropped() {
        let mut rig = Rig::with_brain(0, 1);
        // A scope never declared
        rig.send(vec![put(
            wire(99, "visualization/neurons", Mapping::Sender),
            &[1],
        )]);
        assert_eq!(rig.taken(), None);
        // A scope the server declares, then withdraws
        let prefix = format!(
            "feagi/{}/",
            viz_key(1)["feagi/".len()..]
                .split('/')
                .next()
                .expect("node")
        );
        rig.send(vec![declare_body(
            DeclareBody::DeclareKeyExpr(DeclareKeyExpr {
                id: 7,
                wire_expr: wire(0, &prefix, Mapping::Sender),
            }),
            None,
        )]);
        rig.send(vec![put(
            wire(7, "visualization/neurons", Mapping::Sender),
            &[2],
        )]);
        assert_eq!(rig.taken(), Some(vec![2]));
        rig.send(vec![declare_body(
            DeclareBody::UndeclareKeyExpr(UndeclareKeyExpr { id: 7 }),
            None,
        )]);
        rig.send(vec![put(
            wire(7, "visualization/neurons", Mapping::Sender),
            &[3],
        )]);
        assert_eq!(rig.taken(), None);
        // Receiver mapping: scope 0 is a whole key, any other scope would be one we declared
        rig.send(vec![put(wire(0, &viz_key(1), Mapping::Receiver), &[4])]);
        assert_eq!(rig.taken(), Some(vec![4]));
        rig.send(vec![put(
            wire(7, "visualization/neurons", Mapping::Receiver),
            &[5],
        )]);
        assert_eq!(rig.taken(), None);
        assert_eq!(rig.link.state(), LinkState::Connected);
    }

    #[test]
    fn only_the_chosen_brain_is_kept_and_another_takes_over_when_it_leaves() {
        let mut rig = Rig::running(0, 1);
        rig.token(10, &brain_key(1));
        rig.token(11, &brain_key(2));
        // A viewer on the network is not a brain
        let viewer = FeagiNodeLivelinessPath::key(
            &FeagiNodeLivelinessPathConfigurables::new(node(3)),
            brain_visualizer_flags(),
        );
        rig.token(12, viewer.as_str());
        assert_eq!(rig.link.brain_count(), 2);
        assert_eq!(
            rig.link.brains.visualization_key(),
            Some(viz_key(1).as_str())
        );
        rig.put(&viz_key(2), &[2]);
        assert_eq!(rig.taken(), None, "the other brain");
        rig.put(&viz_key(1), &[1]);
        rig.put(&viz_key(1), &[11]);
        assert_eq!(rig.taken(), Some(vec![11]), "only the newest");
        assert_eq!(rig.taken(), None, "taken once");
        rig.put(&viz_key(1), &[12]);
        // The chosen brain leaves: its pending packet goes, the other takes over
        rig.send(vec![untoken(10)]);
        assert_eq!(rig.taken(), None);
        assert_eq!(
            rig.link.brains.visualization_key(),
            Some(viz_key(2).as_str())
        );
        rig.put(&viz_key(2), &[22]);
        assert_eq!(rig.taken(), Some(vec![22]));
        // A third joining does not take it over
        rig.token(13, &brain_key(4));
        assert_eq!(
            rig.link.brains.visualization_key(),
            Some(viz_key(2).as_str())
        );
        rig.send(vec![untoken(11), untoken(13)]);
        assert_eq!(rig.link.state(), LinkState::WaitingForServer);
    }

    #[test]
    fn a_taken_node_id_is_replaced_before_announcing() {
        let mut rig = Rig::probing(0, 1);
        let ours = rig.link.node_id().expect("an id");
        let taken = FeagiNodeLivelinessPath::key(
            &FeagiNodeLivelinessPathConfigurables::new(ours),
            brain_flags(),
        );
        let answer = rig.frame(
            Reliability::Reliable,
            vec![
                declare_body(
                    DeclareBody::DeclareToken(DeclareToken {
                        id: 5,
                        wire_expr: wire(0, taken.as_str(), Mapping::Sender),
                    }),
                    Some(PRESENCE_INTEREST_ID),
                ),
                final_of(PRESENCE_INTEREST_ID),
            ],
        );
        rig.push(&answer);
        assert_ne!(rig.link.node_id(), Some(ours));
        let out = rig.link.take_outbound();
        let TransportBody::Frame(frame) = decode(&out[0]).body else {
            panic!("frame")
        };
        let NetworkBody::Declare(declare) = &frame.payload[0].body else {
            panic!("declare")
        };
        let DeclareBody::DeclareToken(token) = &declare.body else {
            panic!("token")
        };
        let (id, _) =
            FeagiNodeLivelinessPath::parse_any_key(&token.wire_expr.suffix).expect("a key");
        assert_eq!(Some(id), rig.link.node_id());
        assert_ne!(id, ours);
    }

    #[test]
    fn the_session_ends_when_the_server_is_silent_for_its_lease() {
        let mut rig = Rig::with_brain(0, 1);
        let start = rig.now;
        rig.link.tick(start + OUR_LEASE_MS);
        assert_eq!(rig.link.state(), LinkState::Connected);
        rig.link.tick(start + OUR_LEASE_MS + 1);
        assert_eq!(rig.link.state(), LinkState::Failed(LinkError::LeaseExpired));

        // Right after a long pause without frames, before the data is looked at
        let mut rig = Rig::with_brain(0, 1);
        let bytes = rig.frame(Reliability::Reliable, vec![put_on(&viz_key(1), &[1])]);
        rig.now += 60_000;
        rig.push(&bytes);
        assert_eq!(rig.link.state(), LinkState::Failed(LinkError::LeaseExpired));
        assert_eq!(rig.taken(), None);
    }

    #[test]
    fn keep_alives_go_out_at_a_quarter_of_our_lease() {
        let mut rig = Rig::with_brain(0, 1);
        let start = rig.now;
        let keep_alives = |rig: &mut Rig, at: u64| {
            // The server is heard from, so its lease does not end
            let heard = rig.frame(Reliability::Reliable, vec![]);
            rig.link.push_inbound(&heard, at);
            rig.link.tick(at);
            rig.link
                .take_outbound()
                .iter()
                .filter(|bytes| matches!(decode(bytes).body, TransportBody::KeepAlive(_)))
                .count()
        };
        assert_eq!(keep_alives(&mut rig, start + KEEP_ALIVE_MS), 0);
        assert_eq!(keep_alives(&mut rig, start + KEEP_ALIVE_MS + 1), 1);
        assert_eq!(keep_alives(&mut rig, start + KEEP_ALIVE_MS + 100), 0);
        assert_eq!(keep_alives(&mut rig, start + 2 * KEEP_ALIVE_MS + 1), 0);
        assert_eq!(keep_alives(&mut rig, start + 2 * KEEP_ALIVE_MS + 2), 1);
        assert_eq!(KEEP_ALIVE_MS * 4, OUR_LEASE_MS);
    }

    #[test]
    fn a_refused_handshake_has_a_named_error() {
        // The server refuses the version: Zenoh answers an InitSyn it can't accept with a Close
        let mut link = new_link(1);
        link.link_opened(0);
        link.push_inbound(
            &encode(Close {
                reason: transport::close::reason::INVALID,
                session: true,
            }),
            1,
        );
        let LinkState::Failed(error) = link.state() else {
            panic!("failed")
        };
        assert_eq!(error.name(), "version_refused");
        assert!(error.to_string().contains("version"), "{error}");

        let mut link = new_link(1);
        link.link_opened(0);
        link.push_inbound(
            &init_ack(zenoh_protocol::VERSION + 1, PatchType::CURRENT),
            1,
        );
        let LinkState::Failed(error) = link.state() else {
            panic!("failed")
        };
        assert_eq!(
            error,
            LinkError::VersionRefused {
                ours: zenoh_protocol::VERSION,
                theirs: Some(zenoh_protocol::VERSION + 1)
            }
        );

        // Refused later in the handshake, and closed after opening
        let mut link = new_link(1);
        link.link_opened(0);
        link.push_inbound(&init_ack(zenoh_protocol::VERSION, PatchType::CURRENT), 1);
        link.push_inbound(
            &encode(Close {
                reason: transport::close::reason::MAX_SESSIONS,
                session: true,
            }),
            2,
        );
        let LinkState::Failed(error) = link.state() else {
            panic!("failed")
        };
        assert_eq!(error.name(), "handshake_refused");
        assert!(error.to_string().contains("MAX_SESSIONS"));

        let mut rig = Rig::with_brain(0, 1);
        rig.push(&encode(Close {
            reason: transport::close::reason::EXPIRED,
            session: true,
        }));
        assert_eq!(
            rig.link.state(),
            LinkState::Failed(LinkError::ServerClosed {
                reason: transport::close::reason::EXPIRED
            })
        );
    }

    #[test]
    fn tables_and_the_queue_have_limits() {
        let mut rig = Rig::running(0, 1);
        for id in 0..=MAX_KEYS as u16 {
            rig.send(vec![declare_body(
                DeclareBody::DeclareKeyExpr(DeclareKeyExpr {
                    id: id + 1,
                    wire_expr: wire(0, "feagi/x", Mapping::Sender),
                }),
                None,
            )]);
        }
        assert_eq!(rig.link.state(), LinkState::Failed(LinkError::TooManyKeys));
        assert!(rig.link.invariants_hold());

        let mut rig = Rig::running(0, 1);
        for id in 0..=MAX_TOKENS as u32 {
            rig.token(id, &format!("feagi/other/{id}"));
        }
        assert_eq!(
            rig.link.state(),
            LinkState::Failed(LinkError::TooManyTokens)
        );

        let mut rig = Rig::with_brain(0, 1);
        for _ in 0..(MAX_OUT_MESSAGES + 4) {
            rig.now += KEEP_ALIVE_MS + 1;
            let heard = rig.frame(Reliability::Reliable, vec![]);
            rig.push(&heard);
            rig.link.tick(rig.now);
        }
        assert_eq!(rig.link.state(), LinkState::Failed(LinkError::OutQueueFull));
        assert!(rig.link.invariants_hold());
    }

    #[test]
    fn leaving_queues_a_close_and_reads_idle() {
        let mut rig = Rig::with_brain(0, 1);
        rig.link.request_close();
        assert_eq!(rig.link.state(), LinkState::Idle);
        let out = rig.link.take_outbound();
        assert!(matches!(
            decode(out.last().expect("a close")).body,
            TransportBody::Close(_)
        ));
        rig.link.link_closed();
        assert_eq!(rig.link.state(), LinkState::Idle);
    }

    #[test]
    fn server_addresses_become_urls() {
        for (text, url) in [
            ("127.0.0.1:7446", "ws://127.0.0.1:7446"),
            ("ws/127.0.0.1:7446", "ws://127.0.0.1:7446"),
            ("ws://127.0.0.1:7446/", "ws://127.0.0.1:7446"),
            (" feagi.example.org:7446 ", "ws://feagi.example.org:7446"),
            ("wss://feagi.example.org:443", "wss://feagi.example.org:443"),
            ("[::1]:7446", "ws://[::1]:7446"),
        ] {
            assert_eq!(parse_ws_url(text).as_deref(), Ok(url), "{text}");
        }
        for text in [
            "",
            "ws://",
            "host",
            "host:0",
            "host:99999",
            "[::1",
            "ho st:1",
            ":7446",
        ] {
            assert!(parse_ws_url(text).is_err(), "{text}");
        }
    }

    /// A million random and mutated inputs: no panic, no table or buffer over its limit
    #[test]
    fn a_million_random_and_mutated_inputs_do_no_harm() {
        let mut rng = Rng(0x00C0_FFEE);
        // A conversation to mutate: the handshake, then declarations, pushes and fragments
        let mut rig = Rig {
            link: new_link(1),
            now: 0,
            sn_reliable: 0,
            sn_best_effort: 0,
        };
        let handshake = vec![
            init_ack(zenoh_protocol::VERSION, PatchType::CURRENT),
            open_ack(0, OUR_LEASE_MS),
            rig.frame(Reliability::Reliable, vec![final_of(PRESENCE_INTEREST_ID)]),
        ];
        let mut corpus: Vec<Vec<u8>> = Vec::new();
        corpus.push(rig.frame(
            Reliability::Reliable,
            vec![token(1, &brain_key(1)), token(2, &brain_key(2))],
        ));
        corpus.push(rig.frame(
            Reliability::Reliable,
            vec![declare_body(
                DeclareBody::DeclareKeyExpr(DeclareKeyExpr {
                    id: 3,
                    wire_expr: wire(0, "feagi/abc/", Mapping::Sender),
                }),
                None,
            )],
        ));
        corpus.push(rig.frame(
            Reliability::Reliable,
            vec![
                put_on(&viz_key(1), &[1, 2, 3]),
                put(wire(3, "x", Mapping::Sender), &[4]),
            ],
        ));
        corpus.extend(rig.fragments(Reliability::Reliable, put_on(&viz_key(1), &[7; 3000]), 4));
        corpus.extend(rig.fragments(Reliability::BestEffort, put_on(&viz_key(1), &[8; 3000]), 3));
        corpus.push(rig.frame(
            Reliability::Reliable,
            vec![untoken(1), put_on(&viz_key(2), &[9])],
        ));
        corpus.push(encode(KeepAlive));
        corpus.push(encode(Close {
            reason: 1,
            session: false,
        }));
        corpus.push(handshake[0].clone());
        corpus.push(handshake[1].clone());

        let mut link = new_link(2);
        let mut sequence;
        let mut count = 0u32;
        let total = 1_000_000u32;
        let mut now = 0u64;
        let (mut sessions_running, mut delivered) = (0u32, 0u64);
        while count < total {
            delivered += link.received_packet_count();
            // A fresh session, brought up properly, for a run of inputs
            link.link_opened(now);
            let _ = link.take_outbound();
            if rng.below(4) != 0 {
                for bytes in &handshake {
                    link.push_inbound(bytes, now);
                }
            }
            sequence = 0;
            sessions_running += u32::from(link.state() == LinkState::WaitingForServer);
            for _ in 0..(20 + rng.below(60)) {
                count += 1;
                now = now.saturating_add(rng.below(3_000) as u64);
                let mut input: Vec<u8> = match rng.below(4) {
                    0 => {
                        let mut random = vec![0u8; rng.below(300)];
                        rng.fill(&mut random);
                        random
                    }
                    1 => corpus[rng.below(corpus.len())].clone(),
                    _ => {
                        sequence = (sequence + 1) % corpus.len();
                        corpus[sequence].clone()
                    }
                };
                for _ in 0..rng.below(4) {
                    if input.is_empty() {
                        break;
                    }
                    let at = rng.below(input.len());
                    match rng.below(5) {
                        0 => input[at] ^= 1 << rng.below(8),
                        1 => input[at] = rng.next().to_le_bytes()[2],
                        2 => input.truncate(at),
                        3 => input.insert(at, rng.next().to_le_bytes()[1]),
                        _ => {
                            let copy = input.clone();
                            input.extend_from_slice(&copy);
                        }
                    }
                }
                match rng.below(8) {
                    0 => link.tick(now),
                    1 => drop(link.take_outbound()),
                    _ => link.push_inbound(&input, now),
                }
                let _ = link.take_visualization_packet();
                assert!(link.invariants_hold(), "limits after input {count}");
                if matches!(link.state(), LinkState::Failed(_)) {
                    break;
                }
            }
        }
        // The inputs did reach the deep states, not only the first refusal
        assert!(
            sessions_running > 1_000,
            "sessions running: {sessions_running}"
        );
        assert!(delivered > 100, "packets delivered: {delivered}");
    }
}
