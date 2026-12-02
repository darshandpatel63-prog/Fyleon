// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The worker of the app (docs/v3/35): everything that needs the network or a wait runs on ONE
//! thread, so a slow or silent peer can never freeze the screen. The screen talks to it with text:
//!
//! * Commands in (`Handle::send`): `host_start`, `join|<invite text>`, `confirm|1` or `confirm|0`,
//!   `cancel`, `list`, `connect|<device id>`, `ping`, `disconnect`, `forget|<device id>`, `stop`.
//! * Events out (`Handle::poll`): one line each, `name|key=value|key=value`, where `%`, `|` and line
//!   breaks inside a value are written `%25`, `%7C`, `%0A`, `%0D`. Names: `ready`, `invite`,
//!   `joining`, `sas`, `paired`, `pair_failed`, `peer`, `peers_end`, `link_up`, `link_down`,
//!   `link_failed`, `link_refused`, `connect_failed`, `pong`, `error`.
//!
//! What the screen never sees: identity seed, pair secrets, channel keys. It sees the invite text
//! (shown on purpose to the other device), six-digit codes, safety numbers, names and states.
//!
//! Pairing is the tested QR ceremony of `rld_app_core::ceremony`, with the invite as text instead of
//! a picture (QR picture and camera are a later step). The live link after pairing uses the tested
//! `begin_connect` / `begin_accept` / `authorize_remote`; only paired devices are let in (G2), and
//! no prompt is needed (G1). Known limits are in docs/v3/35 (one live link at a time, port 47600,
//! addresses are remembered from pairing, IPv4 only).

use crate::platform::FilePlatform;
use rld_app_core::ceremony::{Device, HostPairing, PairRecord, ScannerPairing};
use rld_app_core::invite_view::{parse_invite_text, safety_number};
use rld_app_core::platform::Platform;
use rld_app_core::Event;
use rld_networking::connect::{Connector, Established};
use rld_networking::session::Session;
use rld_networking::tcp::{recv_messages, send_message, NetError, TcpLink};
use rld_protocol::{Envelope, Message, PROTOCOL_VERSION};
use std::collections::VecDeque;
use std::net::{IpAddr, SocketAddr, TcpListener, UdpSocket};
use std::path::PathBuf;
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

pub const DEFAULT_PORT: u16 = 47600;
pub const CORE_VERSION: u32 = 1;
const SHORT: Duration = Duration::from_millis(5);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(3);
const HANDSHAKE_LIMIT: Duration = Duration::from_secs(10);
const JOIN_LIMIT: Duration = Duration::from_secs(90);
const MAX_EVENTS: usize = 500;

pub struct Config {
    pub data_dir: PathBuf,
    /// 0 asks for any free port (tests). The app uses `DEFAULT_PORT`.
    pub port: u16,
    /// Tests give 127.0.0.1; the app leaves it empty and the address is found from the network.
    pub hint_ip: Option<String>,
}

// ------------------------------------------------------------------ text helpers

pub fn esc(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '%' => out.push_str("%25"),
            '|' => out.push_str("%7C"),
            '\n' => out.push_str("%0A"),
            '\r' => out.push_str("%0D"),
            _ => out.push(c),
        }
    }
    out
}

pub fn unesc(text: &str) -> String {
    text.replace("%7C", "|").replace("%0A", "\n").replace("%0D", "\r").replace("%25", "%")
}

fn ev(name: &str, pairs: &[(&str, String)]) -> String {
    let mut out = String::from(name);
    for (k, v) in pairs {
        out.push('|');
        out.push_str(k);
        out.push('=');
        out.push_str(&esc(v));
    }
    out
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{:02x}", b)).collect()
}

pub fn parse_hex_id(text: &str) -> Option<[u8; 16]> {
    if text.len() != 32 || !text.is_ascii() {
        return None;
    }
    let mut out = [0u8; 16];
    for i in 0..16 {
        out[i] = u8::from_str_radix(&text[2 * i..2 * i + 2], 16).ok()?;
    }
    Some(out)
}

fn addr_key(peer: &[u8; 16]) -> String {
    format!("addr:{}", hex(peer))
}

// ------------------------------------------------------------------ commands

#[derive(Debug, PartialEq)]
pub enum Cmd {
    HostStart,
    Join(String),
    Confirm(bool),
    Cancel,
    List,
    Connect(String),
    Ping,
    Disconnect,
    Forget(String),
    Stop,
}

pub fn parse_cmd(text: &str) -> Result<Cmd, String> {
    let text = text.trim_end_matches(|c: char| c == '\r' || c == '\n');
    let (name, rest) = match text.find('|') {
        Some(i) => (&text[..i], &text[i + 1..]),
        None => (text, ""),
    };
    match name {
        "host_start" => Ok(Cmd::HostStart),
        "join" => {
            if rest.trim().is_empty() {
                Err("join needs the invite text".to_string())
            } else {
                Ok(Cmd::Join(rest.to_string()))
            }
        }
        "confirm" => match rest {
            "1" => Ok(Cmd::Confirm(true)),
            "0" => Ok(Cmd::Confirm(false)),
            _ => Err("confirm needs 1 or 0".to_string()),
        },
        "cancel" => Ok(Cmd::Cancel),
        "list" => Ok(Cmd::List),
        "connect" => match parse_hex_id(rest) {
            Some(_) => Ok(Cmd::Connect(rest.to_string())),
            None => Err("connect needs a device id of 32 hex digits".to_string()),
        },
        "ping" => Ok(Cmd::Ping),
        "disconnect" => Ok(Cmd::Disconnect),
        "forget" => match parse_hex_id(rest) {
            Some(_) => Ok(Cmd::Forget(rest.to_string())),
            None => Err("forget needs a device id of 32 hex digits".to_string()),
        },
        "stop" => Ok(Cmd::Stop),
        _ => Err(format!("unknown command: {}", name)),
    }
}

// ------------------------------------------------------------------ the handle (what the C functions use)

pub struct Handle {
    tx: Sender<Cmd>,
    events: Arc<Mutex<VecDeque<String>>>,
    worker: Option<JoinHandle<()>>,
}

impl Handle {
    /// Starts the worker. Everything that can fail (storage, identity, the port) is checked
    /// before this returns, and the reason comes back as text.
    pub fn start(config: Config) -> Result<Handle, String> {
        let events: Arc<Mutex<VecDeque<String>>> = Arc::new(Mutex::new(VecDeque::new()));
        let (tx, rx) = channel::<Cmd>();
        let (ready_tx, ready_rx) = channel::<Result<(), String>>();
        let worker_events = Arc::clone(&events);
        let worker = thread::spawn(move || match Core::new(config, worker_events) {
            Ok(mut core) => {
                let _ = ready_tx.send(Ok(()));
                core.run(rx);
            }
            Err(e) => {
                let _ = ready_tx.send(Err(e));
            }
        });
        match ready_rx.recv_timeout(Duration::from_secs(10)) {
            Ok(Ok(())) => Ok(Handle { tx, events, worker: Some(worker) }),
            Ok(Err(e)) => {
                let _ = worker.join();
                Err(e)
            }
            Err(_) => Err("the core did not start in time".to_string()),
        }
    }

    /// Checks the command and queues it. Returns at once; the answer comes as events.
    pub fn send(&self, text: &str) -> Result<(), String> {
        let cmd = parse_cmd(text)?;
        self.tx.send(cmd).map_err(|_| "the core has stopped".to_string())
    }

    /// Takes the waiting events (whole lines, joined by a line break) up to `cap` bytes. A single
    /// event that could never fit is dropped.
    pub fn poll(&self, cap: usize) -> String {
        let mut out = String::new();
        let mut queue = match self.events.lock() {
            Ok(q) => q,
            Err(_) => return out,
        };
        while let Some(front) = queue.front() {
            let extra = if out.is_empty() { 0 } else { 1 };
            if out.len() + extra + front.len() > cap {
                if out.is_empty() {
                    queue.pop_front();
                    continue;
                }
                break;
            }
            if !out.is_empty() {
                out.push('\n');
            }
            out.push_str(front);
            queue.pop_front();
        }
        out
    }

    pub fn stop(mut self) {
        self.shutdown();
    }

    fn shutdown(&mut self) {
        let _ = self.tx.send(Cmd::Stop);
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

impl Drop for Handle {
    fn drop(&mut self) {
        self.shutdown();
    }
}

// ------------------------------------------------------------------ the core

struct Hosting {
    host: HostPairing,
    link: Option<TcpLink>,
    /// The other device connected and then closed the connection. Still waiting for our user.
    link_closed: bool,
    peer_ip: Option<IpAddr>,
    sas_shown: bool,
    confirmed: bool,
    expires_at: u64,
}

struct Joining {
    scanner: ScannerPairing,
    link: TcpLink,
    sas_shown: bool,
    started: Instant,
    addr: SocketAddr,
}

/// A connection that is doing the handshake of a normal (paired) connect.
struct Handshaking {
    connector: Connector,
    link: TcpLink,
    started: Instant,
}

struct Live {
    peer: [u8; 16],
    link: TcpLink,
    session: Session,
    ping: Option<(u64, Instant)>,
}

struct Core {
    device: Device<FilePlatform>,
    events: Arc<Mutex<VecDeque<String>>>,
    listener: TcpListener,
    port: u16,
    hint_ip: Option<String>,
    hosting: Option<Hosting>,
    joining: Option<Joining>,
    incoming: Option<Handshaking>,
    outgoing: Option<Handshaking>,
    live: Option<Live>,
    next_message_id: u64,
    next_nonce: u64,
}

impl Core {
    fn new(config: Config, events: Arc<Mutex<VecDeque<String>>>) -> Result<Core, String> {
        let mut platform = FilePlatform::new(&config.data_dir)?;
        // A secret that cannot be saved must stop the start, not be lost silently.
        platform.store_put("probe", b"1");
        if platform.store_get("probe").is_none() {
            return Err("the storage folder is not writable".to_string());
        }
        platform.store_delete("probe");
        let device = Device::new(platform).map_err(|e| format!("identity could not be made: {:?}", e))?;
        let listener = match TcpListener::bind(("0.0.0.0", config.port)) {
            Ok(l) => l,
            Err(_) => TcpListener::bind(("0.0.0.0", 0)).map_err(|e| format!("cannot listen: {}", e))?,
        };
        listener.set_nonblocking(true).map_err(|e| format!("cannot listen: {}", e))?;
        let port = listener.local_addr().map_err(|e| format!("cannot listen: {}", e))?.port();
        let core = Core {
            device,
            events,
            listener,
            port,
            hint_ip: config.hint_ip,
            hosting: None,
            joining: None,
            incoming: None,
            outgoing: None,
            live: None,
            next_message_id: 0,
            next_nonce: 0,
        };
        core.emit(ev(
            "ready",
            &[
                ("device", hex(&core.device.device_id())),
                ("port", port.to_string()),
                ("version", CORE_VERSION.to_string()),
                ("ip", core.lan_ip().unwrap_or_default()),
            ],
        ));
        Ok(core)
    }

    fn emit(&self, line: String) {
        if let Ok(mut queue) = self.events.lock() {
            if queue.len() >= MAX_EVENTS {
                queue.pop_front();
            }
            queue.push_back(line);
        }
    }

    fn error(&self, text: &str) {
        self.emit(ev("error", &[("text", text.to_string())]));
    }

    fn lan_ip(&self) -> Option<String> {
        if let Some(ip) = &self.hint_ip {
            return Some(ip.clone());
        }
        // No packet is sent: "connecting" a UDP socket only makes the system pick the address
        // that it would use to reach the network.
        let socket = UdpSocket::bind("0.0.0.0:0").ok()?;
        socket.connect("192.0.2.1:9").ok()?;
        let ip = socket.local_addr().ok()?.ip();
        if ip.is_unspecified() || ip.is_loopback() {
            return None;
        }
        Some(ip.to_string())
    }

    fn run(&mut self, rx: Receiver<Cmd>) {
        loop {
            match rx.recv_timeout(Duration::from_millis(10)) {
                Ok(Cmd::Stop) => break,
                Ok(cmd) => self.handle(cmd),
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => break,
            }
            self.tick();
        }
    }

    fn handle(&mut self, cmd: Cmd) {
        match cmd {
            Cmd::HostStart => self.host_start(),
            Cmd::Join(text) => self.join(&text),
            Cmd::Confirm(same) => self.confirm(same),
            Cmd::Cancel => self.cancel(),
            Cmd::List => self.send_list(),
            Cmd::Connect(peer) => self.connect(&peer),
            Cmd::Ping => self.ping(),
            Cmd::Disconnect => self.disconnect(),
            Cmd::Forget(peer) => self.forget(&peer),
            Cmd::Stop => {}
        }
    }

    fn tick(&mut self) {
        self.tick_accept();
        self.tick_hosting();
        self.tick_joining();
        self.tick_handshakes();
        self.tick_live();
    }

    // -------------------------------------------------------------- pairing: host

    fn host_start(&mut self) {
        if self.hosting.is_some() || self.joining.is_some() {
            self.error("a pairing is already running");
            return;
        }
        let ip = match self.lan_ip() {
            Some(ip) => ip,
            None => {
                self.emit(ev("pair_failed", &[("reason", "no Wi-Fi address found; connect this device to Wi-Fi".to_string())]));
                return;
            }
        };
        let hint = format!("{}:{}", ip, self.port);
        let offer = match self.device.create_invite(vec![hint.clone()]) {
            Ok(o) => o,
            Err(e) => {
                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                return;
            }
        };
        let host = match self.device.begin_host_pairing() {
            Ok(h) => h,
            Err(e) => {
                self.device.cancel_invite();
                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                return;
            }
        };
        self.hosting = Some(Hosting {
            host,
            link: None,
            link_closed: false,
            peer_ip: None,
            sas_shown: false,
            confirmed: false,
            expires_at: offer.expires_at,
        });
        self.emit(ev(
            "invite",
            &[("text", offer.text), ("expires", offer.expires_at.to_string()), ("addr", hint)],
        ));
    }

    fn tick_hosting(&mut self) {
        let mut h = match self.hosting.take() {
            Some(h) => h,
            None => return,
        };
        if self.device.platform().now() > h.expires_at {
            self.device.cancel_invite();
            self.emit(ev("pair_failed", &[("reason", "the invite expired".to_string())]));
            return;
        }
        let mut link = match h.link.take() {
            Some(l) => l,
            None => {
                self.hosting = Some(h);
                return;
            }
        };
        match link.recv(SHORT) {
            Ok(None) => {
                h.link = Some(link);
                self.hosting = Some(h);
            }
            Ok(Some(bytes)) => match h.host.on_bytes(&mut self.device, &bytes) {
                Ok(step) => {
                    if link.send_all(&step.send).is_err() {
                        self.device.cancel_invite();
                        self.emit(ev("pair_failed", &[("reason", "the connection broke".to_string())]));
                        return;
                    }
                    if !h.sas_shown {
                        let shown = h.host.sas().map(|s| s.to_string());
                        if let Some(sas) = shown {
                            h.sas_shown = true;
                            self.emit(ev("sas", &[("code", sas), ("role", "host".to_string())]));
                        }
                    } else if h.confirmed {
                        match h.host.finish_if_ready(&mut self.device) {
                            Ok(Some(record)) => {
                                let addr_text = h.peer_ip.map(|ip| format!("{}:{}", ip, DEFAULT_PORT));
                                self.pair_done(record, addr_text, true);
                                return;
                            }
                            Ok(None) => {}
                            Err(e) => {
                                self.device.cancel_invite();
                                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                                return;
                            }
                        }
                    }
                    h.link = Some(link);
                    self.hosting = Some(h);
                }
                Err(e) => {
                    self.device.cancel_invite();
                    self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                }
            },
            Err(NetError::Closed) => {
                // The other device sends the pair secret and closes. If our user has not tapped yet,
                // keep waiting: the secret is already inside the pairing object.
                if h.sas_shown {
                    h.link_closed = true;
                    self.hosting = Some(h);
                } else {
                    self.device.cancel_invite();
                    self.emit(ev("pair_failed", &[("reason", "the other device closed the connection".to_string())]));
                }
            }
            Err(e) => {
                self.device.cancel_invite();
                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
            }
        }
    }

    // -------------------------------------------------------------- pairing: join

    fn join(&mut self, text: &str) {
        if self.hosting.is_some() || self.joining.is_some() {
            self.error("a pairing is already running");
            return;
        }
        let invite = text.trim();
        let now = self.device.platform().now();
        let view = match parse_invite_text(invite, now) {
            Ok(v) => v,
            Err(e) => {
                self.emit(ev("pair_failed", &[("reason", format!("the invite is not valid: {:?}", e))]));
                return;
            }
        };
        let (scanner, first) = match self.device.begin_scan_pairing(invite) {
            Ok(pair) => pair,
            Err(e) => {
                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                return;
            }
        };
        let mut found: Option<(TcpLink, SocketAddr)> = None;
        for hint in view.hints.iter() {
            if let Ok(addr) = hint.parse::<SocketAddr>() {
                if let Ok(link) = TcpLink::connect(addr, CONNECT_TIMEOUT) {
                    found = Some((link, addr));
                    break;
                }
            }
        }
        let (mut link, addr) = match found {
            Some(pair) => pair,
            None => {
                self.emit(ev(
                    "pair_failed",
                    &[("reason", "cannot reach the other device; are both on the same Wi-Fi?".to_string())],
                ));
                return;
            }
        };
        if link.send_all(&first).is_err() {
            self.emit(ev("pair_failed", &[("reason", "the connection broke".to_string())]));
            return;
        }
        self.emit(ev("joining", &[("safety", view.safety_number.clone())]));
        self.joining = Some(Joining { scanner, link, sas_shown: false, started: Instant::now(), addr });
    }

    fn tick_joining(&mut self) {
        let mut j = match self.joining.take() {
            Some(j) => j,
            None => return,
        };
        if j.started.elapsed() > JOIN_LIMIT {
            self.emit(ev("pair_failed", &[("reason", "timed out".to_string())]));
            return;
        }
        match j.link.recv(SHORT) {
            Ok(None) => {
                self.joining = Some(j);
            }
            Ok(Some(bytes)) => match j.scanner.on_bytes(&bytes) {
                Ok(step) => {
                    if j.link.send_all(&step.send).is_err() {
                        self.emit(ev("pair_failed", &[("reason", "the connection broke".to_string())]));
                        return;
                    }
                    if !j.sas_shown {
                        if let Some(sas) = step.sas {
                            j.sas_shown = true;
                            self.emit(ev("sas", &[("code", sas), ("role", "join".to_string())]));
                        }
                    }
                    self.joining = Some(j);
                }
                Err(e) => {
                    self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                }
            },
            Err(e) => {
                self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
            }
        }
    }

    // -------------------------------------------------------------- pairing: confirm, cancel, done

    fn confirm(&mut self, same: bool) {
        if let Some(mut h) = self.hosting.take() {
            if !h.sas_shown {
                self.error("the code is not ready yet");
                self.hosting = Some(h);
                return;
            }
            if !same {
                h.host.reject(&mut self.device);
                self.device.cancel_invite();
                self.emit(ev("pair_failed", &[("reason", "the codes were different; nothing was paired".to_string())]));
                return;
            }
            h.confirmed = true;
            match h.host.confirm(&mut self.device) {
                Ok(Some(record)) => {
                    let addr_text = h.peer_ip.map(|ip| format!("{}:{}", ip, DEFAULT_PORT));
                    self.pair_done(record, addr_text, true);
                }
                Ok(None) => self.hosting = Some(h),
                Err(e) => {
                    self.device.cancel_invite();
                    self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                }
            }
            return;
        }
        if let Some(mut j) = self.joining.take() {
            if !j.sas_shown {
                self.error("the code is not ready yet");
                self.joining = Some(j);
                return;
            }
            if !same {
                j.scanner.reject();
                self.emit(ev("pair_failed", &[("reason", "the codes were different; nothing was paired".to_string())]));
                return;
            }
            match j.scanner.confirm(&mut self.device) {
                Ok((secret_bytes, record)) => {
                    if j.link.send_all(&secret_bytes).is_err() {
                        self.emit(ev("pair_failed", &[("reason", "the connection broke".to_string())]));
                        return;
                    }
                    // The address to connect to later is the one that worked now.
                    let addr_text = j.addr.to_string();
                    self.pair_done(record, Some(addr_text), false);
                }
                Err(e) => {
                    self.emit(ev("pair_failed", &[("reason", format!("{:?}", e))]));
                }
            }
            return;
        }
        self.error("there is nothing to confirm");
    }

    fn cancel(&mut self) {
        let had = self.hosting.is_some() || self.joining.is_some();
        if self.hosting.take().is_some() {
            self.device.cancel_invite();
        }
        self.joining = None;
        if had {
            self.emit(ev("pair_failed", &[("reason", "cancelled".to_string())]));
        }
    }

    /// `addr_text` is where to find the other device later (`ip:port`). The host only knows the
    /// other device's address, and assumes it listens on the default port, like this one.
    fn pair_done(&mut self, record: PairRecord, addr_text: Option<String>, as_host: bool) {
        let peer = record.peer;
        if let Some(text) = addr_text {
            self.device.platform_mut().store_put(&addr_key(&peer), text.as_bytes());
        }
        let name = format!("Device {}", hex(&peer[..2]).to_uppercase());
        let _ = self.device.set_nickname(&peer, &name);
        self.emit(ev(
            "paired",
            &[
                ("peer", hex(&peer)),
                ("safety", safety_number(&peer)),
                ("name", name),
                ("role", if as_host { "host".to_string() } else { "join".to_string() }),
            ],
        ));
        self.send_list();
    }

    // -------------------------------------------------------------- the list

    fn send_list(&mut self) {
        let live_peer = self.live.as_ref().map(|l| l.peer);
        for info in self.device.list_pairs() {
            let addr = match self.device.platform().store_get(&addr_key(&info.peer)) {
                Some(bytes) => String::from_utf8_lossy(&bytes).to_string(),
                None => String::new(),
            };
            self.emit(ev(
                "peer",
                &[
                    ("id", hex(&info.peer)),
                    ("name", info.nickname.clone().unwrap_or_default()),
                    ("safety", info.safety_number.clone()),
                    ("state", format!("{:?}", info.state)),
                    ("live", if live_peer == Some(info.peer) { "1".to_string() } else { "0".to_string() }),
                    ("addr", addr),
                ],
            ));
        }
        self.emit("peers_end".to_string());
    }

    fn forget(&mut self, peer_hex: &str) {
        let peer = match parse_hex_id(peer_hex) {
            Some(p) => p,
            None => {
                self.error("bad device id");
                return;
            }
        };
        if self.live.as_ref().map(|l| l.peer) == Some(peer) {
            self.live = None;
            self.emit(ev("link_down", &[("peer", peer_hex.to_string()), ("reason", "forgotten".to_string())]));
        }
        // The pair machine only lets a device that is disconnected (or blocked) be removed, so
        // "Forget" first disconnects it (this also drops its keys) and then removes it.
        let _ = self.device.apply_pair_event(&peer, Event::UserDisconnect);
        if let Err(e) = self.device.forget_pair(&peer) {
            self.error(&format!("cannot forget: {:?}", e));
        }
        self.device.platform_mut().store_delete(&addr_key(&peer));
        self.send_list();
    }

    // -------------------------------------------------------------- live link

    fn tick_accept(&mut self) {
        loop {
            match self.listener.accept() {
                Ok((stream, _addr)) => {
                    let _ = stream.set_nonblocking(false);
                    if let Ok(link) = TcpLink::from_stream(stream) {
                        self.on_incoming(link);
                    }
                }
                Err(_) => break,
            }
        }
    }

    fn on_incoming(&mut self, link: TcpLink) {
        if let Some(h) = self.hosting.as_mut() {
            // While an invite is open, the first connection is the pairing. Others are dropped.
            if h.link.is_none() && !h.link_closed {
                h.peer_ip = link.peer_addr().ok().map(|a| a.ip());
                h.link = Some(link);
            }
            return;
        }
        if self.incoming.is_some() || self.live.is_some() {
            return;
        }
        let mut connector = match self.device.begin_accept() {
            Ok(c) => c,
            Err(e) => {
                self.error(&format!("cannot accept: {:?}", e));
                return;
            }
        };
        let mut link = link;
        let first = match connector.start() {
            Ok(bytes) => bytes,
            Err(_) => return,
        };
        if link.send_all(&first).is_err() {
            return;
        }
        self.incoming = Some(Handshaking { connector, link, started: Instant::now() });
    }

    fn connect(&mut self, peer_hex: &str) {
        let peer = match parse_hex_id(peer_hex) {
            Some(p) => p,
            None => {
                self.error("bad device id");
                return;
            }
        };
        let fail = |core: &Core, reason: String| {
            core.emit(ev("connect_failed", &[("peer", peer_hex.to_string()), ("reason", reason)]));
        };
        if self.live.is_some() || self.outgoing.is_some() {
            fail(self, "already connected or connecting".to_string());
            return;
        }
        let addr_text = match self.device.platform().store_get(&addr_key(&peer)) {
            Some(bytes) => String::from_utf8_lossy(&bytes).to_string(),
            None => {
                fail(self, "no address is known for this device".to_string());
                return;
            }
        };
        let addr: SocketAddr = match addr_text.parse() {
            Ok(a) => a,
            Err(_) => {
                fail(self, "the stored address is not valid".to_string());
                return;
            }
        };
        let mut connector = match self.device.begin_connect(&peer) {
            Ok(c) => c,
            Err(e) => {
                fail(self, format!("{:?}", e));
                return;
            }
        };
        let mut link = match TcpLink::connect(addr, CONNECT_TIMEOUT) {
            Ok(l) => l,
            Err(e) => {
                fail(self, format!("cannot reach {}: {:?}", addr, e));
                return;
            }
        };
        let first = match connector.start() {
            Ok(bytes) => bytes,
            Err(e) => {
                fail(self, format!("{:?}", e));
                return;
            }
        };
        if link.send_all(&first).is_err() {
            fail(self, "the connection broke".to_string());
            return;
        }
        self.outgoing = Some(Handshaking { connector, link, started: Instant::now() });
    }

    fn tick_handshakes(&mut self) {
        if let Some(h) = self.incoming.take() {
            self.incoming = self.step_handshake(h);
        }
        if let Some(h) = self.outgoing.take() {
            self.outgoing = self.step_handshake(h);
        }
    }

    fn step_handshake(&mut self, mut h: Handshaking) -> Option<Handshaking> {
        if h.started.elapsed() > HANDSHAKE_LIMIT {
            self.emit(ev("link_failed", &[("reason", "the handshake timed out".to_string())]));
            return None;
        }
        match h.link.recv(SHORT) {
            Ok(None) => Some(h),
            Ok(Some(bytes)) => match h.connector.on_bytes(&bytes) {
                Ok(step) => {
                    if h.link.send_all(&step.send).is_err() {
                        self.emit(ev("link_failed", &[("reason", "the connection broke".to_string())]));
                        return None;
                    }
                    match step.established {
                        Some(established) => {
                            self.finish_handshake(h.link, established, step.leftover);
                            None
                        }
                        None => Some(h),
                    }
                }
                Err(e) => {
                    self.emit(ev("link_failed", &[("reason", format!("{:?}", e))]));
                    None
                }
            },
            Err(e) => {
                self.emit(ev("link_failed", &[("reason", format!("{:?}", e))]));
                None
            }
        }
    }

    fn finish_handshake(&mut self, link: TcpLink, established: Established, leftover: Vec<Vec<u8>>) {
        let peer = established.remote.device_id;
        match self.device.authorize_remote(&established.remote) {
            Ok(state) => {
                if self.live.is_some() {
                    return;
                }
                let mut session = Session::new(established.channel);
                let early = session.on_frames(leftover).unwrap_or_default();
                self.live = Some(Live { peer, link, session, ping: None });
                self.emit(ev("link_up", &[("peer", hex(&peer)), ("state", format!("{:?}", state))]));
                for envelope in early {
                    self.handle_envelope(envelope);
                }
            }
            Err(e) => {
                self.emit(ev("link_refused", &[("peer", hex(&peer)), ("reason", format!("{:?}", e))]));
            }
        }
    }

    fn tick_live(&mut self) {
        let mut live = match self.live.take() {
            Some(l) => l,
            None => return,
        };
        match recv_messages(&mut live.link, &mut live.session, SHORT) {
            Ok(envelopes) => {
                self.live = Some(live);
                for envelope in envelopes {
                    self.handle_envelope(envelope);
                }
            }
            Err(e) => {
                let reason = match e {
                    NetError::Closed => "the other device closed the connection".to_string(),
                    other => format!("{:?}", other),
                };
                self.emit(ev("link_down", &[("peer", hex(&live.peer)), ("reason", reason)]));
            }
        }
    }

    fn handle_envelope(&mut self, envelope: Envelope) {
        match envelope.message {
            Message::Ping { nonce } => {
                self.send_live(Message::Pong { nonce });
            }
            Message::Pong { nonce } => {
                let mut result: Option<([u8; 16], u128)> = None;
                if let Some(live) = self.live.as_mut() {
                    if let Some((expected, sent)) = live.ping {
                        if expected == nonce {
                            result = Some((live.peer, sent.elapsed().as_millis()));
                            live.ping = None;
                        }
                    }
                }
                if let Some((peer, ms)) = result {
                    self.emit(ev("pong", &[("peer", hex(&peer)), ("ms", ms.to_string())]));
                }
            }
            Message::Disconnect { .. } => {
                if let Some(live) = self.live.take() {
                    self.emit(ev("link_down", &[("peer", hex(&live.peer)), ("reason", "the other device disconnected".to_string())]));
                }
            }
            _ => {}
        }
    }

    fn send_live(&mut self, message: Message) -> bool {
        self.next_message_id += 1;
        let envelope = Envelope {
            version: PROTOCOL_VERSION,
            session_id: 1,
            message_id: self.next_message_id,
            counter: 0,
            message,
        };
        let failed = match self.live.as_mut() {
            Some(live) => send_message(&mut live.link, &mut live.session, &envelope).is_err(),
            None => return false,
        };
        if failed {
            if let Some(live) = self.live.take() {
                self.emit(ev("link_down", &[("peer", hex(&live.peer)), ("reason", "sending failed".to_string())]));
            }
            return false;
        }
        true
    }

    fn ping(&mut self) {
        if self.live.is_none() {
            self.error("no device is connected");
            return;
        }
        self.next_nonce += 1;
        let nonce = self.next_nonce;
        if self.send_live(Message::Ping { nonce }) {
            if let Some(live) = self.live.as_mut() {
                live.ping = Some((nonce, Instant::now()));
            }
        }
    }

    fn disconnect(&mut self) {
        if self.live.is_none() {
            return;
        }
        self.send_live(Message::Disconnect { reason: 0 });
        if let Some(live) = self.live.take() {
            self.emit(ev("link_down", &[("peer", hex(&live.peer)), ("reason", "you disconnected".to_string())]));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn escaping_round_trips_and_keeps_lines_apart() {
        let nasty = "a|b%c\nd\re%7Cf";
        let escaped = esc(nasty);
        assert!(!escaped.contains('|'));
        assert!(!escaped.contains('\n'));
        assert!(!escaped.contains('\r'));
        assert_eq!(unesc(&escaped), nasty);
        assert_eq!(esc("plain"), "plain");
    }

    #[test]
    fn events_have_the_documented_shape() {
        let line = ev("sas", &[("code", "123456".to_string()), ("role", "host".to_string())]);
        assert_eq!(line, "sas|code=123456|role=host");
        let line = ev("error", &[("text", "a|b".to_string())]);
        assert_eq!(line, "error|text=a%7Cb");
        assert_eq!(ev("peers_end", &[]), "peers_end");
    }

    #[test]
    fn hex_ids_are_strict() {
        let id = [0xABu8; 16];
        assert_eq!(hex(&id).len(), 32);
        assert_eq!(parse_hex_id(&hex(&id)), Some(id));
        assert_eq!(parse_hex_id("abc"), None);
        assert_eq!(parse_hex_id(&"g".repeat(32)), None);
        assert_eq!(parse_hex_id(&"\u{e4}".repeat(16)), None);
        assert_eq!(parse_hex_id(""), None);
    }

    #[test]
    fn commands_are_parsed_strictly() {
        let id = "00112233445566778899aabbccddeeff";
        assert_eq!(parse_cmd("host_start"), Ok(Cmd::HostStart));
        assert_eq!(parse_cmd("host_start\n"), Ok(Cmd::HostStart));
        assert_eq!(parse_cmd("join|RLD1:abc|def"), Ok(Cmd::Join("RLD1:abc|def".to_string())));
        assert!(parse_cmd("join|").is_err());
        assert!(parse_cmd("join").is_err());
        assert_eq!(parse_cmd("confirm|1"), Ok(Cmd::Confirm(true)));
        assert_eq!(parse_cmd("confirm|0"), Ok(Cmd::Confirm(false)));
        assert!(parse_cmd("confirm|2").is_err());
        assert!(parse_cmd("confirm").is_err());
        assert_eq!(parse_cmd("cancel"), Ok(Cmd::Cancel));
        assert_eq!(parse_cmd("list"), Ok(Cmd::List));
        assert_eq!(parse_cmd(&format!("connect|{}", id)), Ok(Cmd::Connect(id.to_string())));
        assert!(parse_cmd("connect|nope").is_err());
        assert_eq!(parse_cmd("ping"), Ok(Cmd::Ping));
        assert_eq!(parse_cmd("disconnect"), Ok(Cmd::Disconnect));
        assert_eq!(parse_cmd(&format!("forget|{}", id)), Ok(Cmd::Forget(id.to_string())));
        assert!(parse_cmd("forget|").is_err());
        assert_eq!(parse_cmd("stop"), Ok(Cmd::Stop));
        assert!(parse_cmd("").is_err());
        assert!(parse_cmd("rm -rf").is_err());
        assert!(parse_cmd("HOST_START").is_err());
    }
}
