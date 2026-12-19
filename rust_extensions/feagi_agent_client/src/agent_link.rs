//! Pieces shared by the native (threaded) and web (bridged) registration paths: the
//! [`SessionLink`] over the feagi-agent command/control agent and the input decoders.

use crate::heartbeat::{LinkEvent, SessionLink};
use base64::Engine;
use feagi_agent::clients::{AgentRegistrationStatus, CommandControlAgent};
use feagi_agent::command_and_control::agent_registration_message::AgentRegistrationMessage;
use feagi_agent::command_and_control::FeagiMessage;
use feagi_agent::{AgentDescriptor, AuthToken};
use feagi_io::traits_and_enums::shared::TransportProtocolEndpoint;

/// [`SessionLink`] over the feagi-agent command/control agent.
pub struct AgentLink {
    pub agent: CommandControlAgent,
}

impl SessionLink for AgentLink {
    fn poll(&mut self) -> Result<LinkEvent, String> {
        match self.agent.poll_for_messages() {
            Err(e) => Err(e.to_string()),
            Ok((_, None)) => Ok(LinkEvent::Idle),
            Ok((_, Some(FeagiMessage::HeartBeat))) => Ok(LinkEvent::HeartbeatAck),
            Ok((
                _,
                Some(FeagiMessage::AgentRegistration(
                    AgentRegistrationMessage::ServerRespondsDeregistration(_),
                )),
            )) => Ok(LinkEvent::Deregistered),
            Ok((_, Some(_))) => Ok(LinkEvent::Other),
        }
    }

    fn send_heartbeat(&mut self) -> Result<(), String> {
        self.agent.send_heartbeat().map_err(|e| e.to_string())
    }

    fn send_deregistration(&mut self) -> Result<(), String> {
        self.agent
            .request_deregistration(None)
            .map_err(|e| e.to_string())
    }

    fn is_registered(&self) -> bool {
        matches!(
            self.agent.registration_status(),
            AgentRegistrationStatus::Registered(..)
        )
    }

    fn disconnect(&mut self) {
        // Best effort: the socket may already be closed by a deregistration or an error.
        let _ = self.agent.request_disconnect();
    }
}

pub fn endpoint_to_string(endpoint: &TransportProtocolEndpoint) -> String {
    match endpoint {
        TransportProtocolEndpoint::WebSocket(url) => url.as_str().to_string(),
        // This crate enables only `websocket-transport-std` on feagi-io, so the endpoint enum has
        // no other variants here (the ZMQ variant exists only with feagi-io's `zmq-transport`).
    }
}

pub fn decode_agent_descriptor(b64: &str) -> Result<AgentDescriptor, String> {
    if b64.trim().is_empty() {
        return Err("agent_descriptor: empty value is not allowed".to_string());
    }

    let decoded = base64::engine::general_purpose::STANDARD
        .decode(b64)
        .map_err(|e| format!("agent_descriptor: invalid base64: {}", e))?;

    // Single format: instance_id(4) + manufacturer(20) + agent_name(20) + version(4) = 48 bytes
    let (manufacturer, agent_name, agent_version) = if decoded.len() == 48 {
        let manufacturer = String::from_utf8_lossy(&decoded[4..24])
            .trim_end_matches('\0')
            .to_string();
        let agent_name = String::from_utf8_lossy(&decoded[24..44])
            .trim_end_matches('\0')
            .to_string();
        let agent_version =
            u32::from_le_bytes([decoded[44], decoded[45], decoded[46], decoded[47]]);
        (manufacturer, agent_name, agent_version)
    } else {
        return Err(format!(
            "agent_descriptor: expected 48-byte AgentDescriptor, got {} bytes",
            decoded.len()
        ));
    };

    AgentDescriptor::new(&manufacturer, &agent_name, agent_version)
        .map_err(|e| format!("agent_descriptor: {}", e))
}

pub fn decode_auth_token(b64: &str) -> Result<AuthToken, String> {
    if b64.trim().is_empty() {
        return Err("auth_token: empty value is not allowed".to_string());
    }
    AuthToken::from_base64(b64).ok_or_else(|| "auth_token: must be base64 of 32 bytes".to_string())
}

