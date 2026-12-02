// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Two cores (two "devices") in one process, each with its own folder, talk over real TCP on
//! 127.0.0.1: pairing with the six-digit code, a live link, ping in both directions, disconnect,
//! restart with the same identity, forgetting a device, and bad input.

use rld_ffi::core::{unesc, Config, Handle};
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread::sleep;
use std::time::{Duration, Instant};

static COUNTER: AtomicU64 = AtomicU64::new(0);

fn temp_dir(tag: &str) -> PathBuf {
    let n = COUNTER.fetch_add(1, Ordering::SeqCst);
    let dir = std::env::temp_dir().join(format!("rld-ffi-it-{}-{}-{}", tag, std::process::id(), n));
    let _ = std::fs::remove_dir_all(&dir);
    dir
}

fn config(dir: &PathBuf) -> Config {
    Config { data_dir: dir.clone(), port: 0, hint_ip: Some("127.0.0.1".to_string()) }
}

fn line_name(line: &str) -> &str {
    line.split('|').next().unwrap_or("")
}

fn fields(line: &str) -> HashMap<String, String> {
    let mut map = HashMap::new();
    for part in line.split('|').skip(1) {
        if let Some((k, v)) = part.split_once('=') {
            map.insert(k.to_string(), unesc(v));
        }
    }
    map
}

struct Probe {
    name: &'static str,
    dir: PathBuf,
    handle: Option<Handle>,
    seen: Vec<String>,
}

impl Probe {
    fn new(name: &'static str) -> Probe {
        let dir = temp_dir(name);
        let handle = Handle::start(config(&dir)).unwrap();
        Probe { name, dir, handle: Some(handle), seen: Vec::new() }
    }

    fn handle(&self) -> &Handle {
        self.handle.as_ref().unwrap()
    }

    fn send(&self, cmd: &str) {
        self.handle().send(cmd).unwrap();
    }

    /// Waits for an event with this name and returns its fields. Any failure event that is not the
    /// one waited for fails the test at once, with the text of the event.
    fn wait(&mut self, event: &str) -> HashMap<String, String> {
        let deadline = Instant::now() + Duration::from_secs(20);
        loop {
            if let Some(pos) = self.seen.iter().position(|l| line_name(l) == event) {
                let line = self.seen.remove(pos);
                return fields(&line);
            }
            let polled = self.handle().poll(64 * 1024);
            for l in polled.lines() {
                self.seen.push(l.to_string());
            }
            let bad = self.seen.iter().find(|l| {
                let n = line_name(l);
                // a failure event is only a surprise when it is not the one this call waits for
                n != event
                    && (n == "pair_failed" || n == "link_failed" || n == "link_refused" || n == "connect_failed" || n == "error")
            });
            if let Some(bad) = bad {
                panic!("{}: unexpected event while waiting for {}: {} (all events seen: {:?})", self.name, event, bad, self.seen);
            }
            if Instant::now() > deadline {
                panic!("{}: timed out waiting for {}; seen so far: {:?}", self.name, event, self.seen);
            }
            sleep(Duration::from_millis(20));
        }
    }

    fn restart(&mut self) {
        let old = self.handle.take().unwrap();
        old.stop();
        self.handle = Some(Handle::start(config(&self.dir)).unwrap());
        self.seen.clear();
    }
}

impl Drop for Probe {
    fn drop(&mut self) {
        if let Some(h) = self.handle.take() {
            h.stop();
        }
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

/// A hosts, B joins, both confirm. Returns the two device ids.
fn pair(a: &mut Probe, b: &mut Probe) -> (String, String) {
    let id_a = a.wait("ready")["device"].clone();
    let id_b = b.wait("ready")["device"].clone();
    a.send("host_start");
    let invite = a.wait("invite");
    b.send(&format!("join|{}", invite["text"]));
    b.wait("joining");
    let sas_b = b.wait("sas");
    let sas_a = a.wait("sas");
    assert_eq!(sas_a["code"], sas_b["code"]);
    a.send("confirm|1");
    b.send("confirm|1");
    let paired_a = a.wait("paired");
    let paired_b = b.wait("paired");
    assert_eq!(paired_a["peer"], id_b);
    assert_eq!(paired_b["peer"], id_a);
    (id_a, id_b)
}

#[test]
fn pair_connect_ping_and_disconnect() {
    let mut a = Probe::new("a");
    let mut b = Probe::new("b");
    let id_a = a.wait("ready")["device"].clone();
    let id_b = b.wait("ready")["device"].clone();
    assert_eq!(id_a.len(), 32);
    assert_ne!(id_a, id_b);

    a.send("host_start");
    let invite = a.wait("invite");
    assert!(invite["addr"].starts_with("127.0.0.1:"));
    assert!(!invite["text"].is_empty());
    b.send(&format!("join|{}", invite["text"]));
    let joining = b.wait("joining");
    assert!(!joining["safety"].is_empty());
    let sas_b = b.wait("sas");
    let sas_a = a.wait("sas");
    assert_eq!(sas_a["code"], sas_b["code"]);
    assert_eq!(sas_a["code"].len(), 6);
    assert_eq!(sas_a["role"], "host");
    assert_eq!(sas_b["role"], "join");

    a.send("confirm|1");
    b.send("confirm|1");
    let paired_a = a.wait("paired");
    let paired_b = b.wait("paired");
    assert_eq!(paired_a["peer"], id_b);
    assert_eq!(paired_b["peer"], id_a);
    assert!(paired_a["name"].starts_with("Device "));
    assert!(!paired_a["safety"].is_empty());

    // the list is sent after pairing, and the other device is on it, not connected yet
    let peer_a = a.wait("peer");
    assert_eq!(peer_a["id"], id_b);
    assert_eq!(peer_a["live"], "0");
    a.wait("peers_end");
    let peer_b = b.wait("peer");
    assert_eq!(peer_b["id"], id_a);
    assert!(peer_b["addr"].starts_with("127.0.0.1:"));
    b.wait("peers_end");

    // B connects to A: both sides see the link and the paired device
    b.send(&format!("connect|{}", id_a));
    let up_b = b.wait("link_up");
    let up_a = a.wait("link_up");
    assert_eq!(up_b["peer"], id_a);
    assert_eq!(up_a["peer"], id_b);

    // ping works in both directions
    b.send("ping");
    let pong_b = b.wait("pong");
    assert_eq!(pong_b["peer"], id_a);
    assert!(pong_b["ms"].parse::<u64>().unwrap() < 5000);
    a.send("ping");
    let pong_a = a.wait("pong");
    assert_eq!(pong_a["peer"], id_b);

    // the list shows the live link
    a.send("list");
    assert_eq!(a.wait("peer")["live"], "1");
    a.wait("peers_end");

    // B disconnects: A is told
    b.send("disconnect");
    b.wait("link_down");
    let down_a = a.wait("link_down");
    assert!(down_a["reason"].contains("disconnected"));
    b.send("ping");
    b.wait("error"); // no device is connected any more
}

#[test]
fn identity_and_pairs_survive_a_restart_and_forget_works() {
    let mut a = Probe::new("a");
    let mut b = Probe::new("b");
    let (id_a, id_b) = pair(&mut a, &mut b);

    a.restart();
    assert_eq!(a.wait("ready")["device"], id_a); // the same identity after a restart
    a.send("list");
    let peer = a.wait("peer");
    assert_eq!(peer["id"], id_b);
    assert!(peer["name"].starts_with("Device "));
    a.wait("peers_end");

    a.send(&format!("forget|{}", id_b));
    a.wait("peers_end");
    assert!(a.seen.iter().all(|l| line_name(l) != "peer"));
    a.restart();
    a.wait("ready");
    a.send("list");
    a.wait("peers_end");
    assert!(a.seen.iter().all(|l| line_name(l) != "peer")); // still forgotten after a restart
}

#[test]
fn different_codes_pair_nothing() {
    let mut a = Probe::new("a");
    let mut b = Probe::new("b");
    a.wait("ready");
    b.wait("ready");
    a.send("host_start");
    let invite = a.wait("invite");
    b.send(&format!("join|{}", invite["text"]));
    b.wait("joining");
    b.wait("sas");
    a.wait("sas");
    a.send("confirm|0"); // the user says the codes are different
    let failed_a = a.wait("pair_failed");
    assert!(failed_a["reason"].contains("different"));
    b.wait("pair_failed"); // B learns that the other side closed the connection
    a.send("list");
    a.wait("peers_end");
    b.send("list");
    b.wait("peers_end");
    assert!(a.seen.iter().all(|l| line_name(l) != "peer"));
    assert!(b.seen.iter().all(|l| line_name(l) != "peer"));
}

#[test]
fn bad_input_gives_clear_events_and_never_a_crash() {
    let mut a = Probe::new("a");
    a.wait("ready");
    assert!(a.handle().send("nonsense").is_err()); // refused at once
    assert!(a.handle().send("confirm|9").is_err());
    a.send("join|this is not an invite");
    assert!(a.wait("pair_failed")["reason"].contains("not valid"));
    a.send("confirm|1");
    a.wait("error"); // nothing to confirm
    a.send("ping");
    a.wait("error"); // not connected
    a.send(&format!("connect|{}", "00".repeat(16)));
    a.wait("connect_failed"); // an unknown device has no address
    a.send("cancel"); // nothing to cancel: no event, no crash
    a.send("host_start");
    a.wait("invite");
    a.send("host_start");
    a.wait("error"); // a pairing is already running
    a.send("cancel");
    assert!(a.wait("pair_failed")["reason"].contains("cancelled"));
}
