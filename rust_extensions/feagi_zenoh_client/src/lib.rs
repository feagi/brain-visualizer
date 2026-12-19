//! FEAGI Zenoh Client GDExtension
//!
//! Connects Brain Visualizer to a feagi-core server over zenoh websocket, as the fallback when
//! the legacy websocket agent can't connect.
//!
//! - Off the web, [`desktop`] uses Zenoh's full library on background threads (`FeagiZenohClient`).
//! - On the web there are no sockets and no threads. [`link`] is the session engine, bytes in and
//!   bytes out with no Godot types, and [`web_client`] is the thin Godot class around it
//!   (`FeagiZenohWebClient`). GDScript (`FEAGIZenohWebLink.gd`) owns the WebSocketPeer that carries
//!   the bytes. `link` and `web_client` compile on every target, so the engine is tested natively.

use godot::prelude::*;

#[cfg(not(target_os = "emscripten"))]
mod desktop;
pub mod link;
pub mod web_client;

#[cfg(all(test, not(target_os = "emscripten")))]
mod conformance_tests;

struct FeagiZenohClientLib;

#[gdextension]
unsafe impl ExtensionLibrary for FeagiZenohClientLib {}
