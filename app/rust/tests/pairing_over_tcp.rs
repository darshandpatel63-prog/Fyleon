// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The whole QR pairing between two app cores over a real TCP socket (loopback), each core in its
//! own thread. Everything that crosses between threads is plain text or numbers.

use rld_app_core::ceremony::{Device, PairRecord};
use rld_app_core::platform::Platform;
use rld_networking::tcp::{accept_timeout, TcpLink};
use std::collections::BTreeMap;
use std::net::{SocketAddr, TcpListener};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::thread;
use std::time::Duration;

const T0: u64 = 1_700_000_000;
const WAIT: Duration = Duration::from_secs(5);

struct Fake {
    now: u64,
    counter: u8,
    store: BTreeMap<String, Vec<u8>>,
}

impl Fake {
    fn new(now: u64, start: u8) -> Fake {
        Fake { now, counter: start, store: BTreeMap::new() }
    }
}

impl Platform for Fake {
    fn now(&self) -> u64 {
        self.now
    }
    fn random(&mut self, out: &mut [u8]) {
        for b in out.iter_mut() {
            self.counter = self.counter.wrapping_add(37);
            *b = self.counter | 1;
        }
    }
    fn store_get(&self, key: &str) -> Option<Vec<u8>> {
        self.store.get(key).cloned()
    }
    fn store_put(&mut self, key: &str, value: &[u8]) {
        self.store.insert(key.to_string(), value.to_vec());
    }
    fn store_delete(&mut self, key: &str) {
        self.store.remove(key);
    }
}

fn text<E: std::fmt::Debug>(e: E) -> String {
    format!("{:?}", e)
}

fn host_side(
    listener: TcpListener,
    text_tx: Sender<String>,
    sas_tx: Sender<String>,
    confirm_rx: Receiver<()>,
) -> Result<PairRecord, String> {
    let mut dev = Device::new(Fake::new(T0, 1)).map_err(text)?;
    let offer = dev.create_invite(Vec::new()).map_err(text)?;
    text_tx.send(offer.text).map_err(text)?;
    let mut host = dev.begin_host_pairing().map_err(text)?;
    let mut link = accept_timeout(&listener, WAIT).map_err(text)?;
    let mut confirmed = false;
    loop {
        let bytes = match link.recv(WAIT).map_err(text)? {
            Some(b) => b,
            None => return Err("host timed out".to_string()),
        };
        let step = host.on_bytes(&mut dev, &bytes).map_err(text)?;
        link.send_all(&step.send).map_err(text)?;
        if !confirmed {
            let shown = host.sas().map(|s| s.to_string());
            if let Some(sas) = shown {
                sas_tx.send(sas).map_err(text)?;
                confirm_rx.recv_timeout(WAIT).map_err(text)?;
                confirmed = true;
                if let Some(record) = host.confirm(&mut dev).map_err(text)? {
                    return Ok(record);
                }
            }
        } else if let Some(record) = host.finish_if_ready(&mut dev).map_err(text)? {
            return Ok(record);
        }
    }
}

fn scanner_side(
    addr: SocketAddr,
    qr_text: String,
    sas_tx: Sender<String>,
    confirm_rx: Receiver<()>,
) -> Result<PairRecord, String> {
    let mut dev = Device::new(Fake::new(T0, 100)).map_err(text)?;
    let (mut scanner, first) = dev.begin_scan_pairing(&qr_text).map_err(text)?;
    let mut link = TcpLink::connect(addr, WAIT).map_err(text)?;
    link.send_all(&first).map_err(text)?;
    loop {
        let bytes = match link.recv(WAIT).map_err(text)? {
            Some(b) => b,
            None => return Err("scanner timed out".to_string()),
        };
        let step = scanner.on_bytes(&bytes).map_err(text)?;
        link.send_all(&step.send).map_err(text)?;
        if let Some(sas) = step.sas {
            sas_tx.send(sas).map_err(text)?;
            confirm_rx.recv_timeout(WAIT).map_err(text)?;
            let (secret_bytes, record) = scanner.confirm(&mut dev).map_err(text)?;
            link.send_all(&secret_bytes).map_err(text)?;
            return Ok(record);
        }
    }
}

#[test]
fn qr_pairing_over_a_real_tcp_socket() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let (text_tx, text_rx) = channel::<String>();
    let (host_sas_tx, host_sas_rx) = channel::<String>();
    let (host_confirm_tx, host_confirm_rx) = channel::<()>();
    let (scan_sas_tx, scan_sas_rx) = channel::<String>();
    let (scan_confirm_tx, scan_confirm_rx) = channel::<()>();

    let host = thread::spawn(move || host_side(listener, text_tx, host_sas_tx, host_confirm_rx));
    let qr_text = text_rx.recv_timeout(WAIT).unwrap();
    let scanner =
        thread::spawn(move || scanner_side(addr, qr_text, scan_sas_tx, scan_confirm_rx));

    let host_sas = host_sas_rx.recv_timeout(WAIT).unwrap();
    let scan_sas = scan_sas_rx.recv_timeout(WAIT).unwrap();
    assert_eq!(host_sas, scan_sas);
    assert_eq!(host_sas.len(), 6);

    host_confirm_tx.send(()).unwrap();
    scan_confirm_tx.send(()).unwrap();
    let host_record = host.join().unwrap().unwrap();
    let scan_record = scanner.join().unwrap().unwrap();
    assert_eq!(host_record.pair_secret, scan_record.pair_secret);
    assert_ne!(host_record.peer, scan_record.peer);
}
