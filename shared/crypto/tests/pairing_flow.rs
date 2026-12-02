// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The whole QR pairing flow of docs/v2/05, from the invite to the first encrypted message.
//!
//! Order that the app must follow:
//! 1. Host: `InviteStore::issue`, then show the QR text from `InvitePayload::encode`.
//! 2. Scanner: `InvitePayload::decode`, `check_time`, `pairing_psk`, handshake that must end with
//!    exactly the inviter's id from the QR (`finish(Some(&payload.inviter))`).
//! 3. Host: handshake with the same psk. A failed handshake goes to `AttemptLimiter`.
//! 4. Both screens show the six-digit code; the owners compare.
//! 5. Host: `InviteStore::redeem` only after the handshake worked. `Expired` or `AlreadyUsed`
//!    means the pairing must be refused.

use rld_crypto::{
    beacon_tag, discovery_key, pairing_psk, seal_pair_secret, CryptoError, Handshake, IdentityKeys,
    NoiseStatic, PairSecret, SecretReceiver, SecureChannel, Sha256Hasher,
};
use rld_protocol::{encode, Envelope, Message, PROTOCOL_VERSION};
use rld_identity::invite::{AttemptLimiter, IssueError, InviteStore, RedeemError};
use rld_identity::qr::{InvitePayload, QrError};
use rld_identity::DeviceId;

const NOW: u64 = 1_700_000_000;
const SECRET: &[u8] = b"0123456789abcdef-this-is-the-qr-secret";

struct Outcome {
    scanner_sas: String,
    host_sas: String,
    scanner_channel: SecureChannel,
    host_channel: SecureChannel,
    host_sees: DeviceId,
}

fn keys(n: u8) -> IdentityKeys {
    IdentityKeys::from_seed(&[n; 32])
}

fn new_invite(store: &mut InviteStore<Sha256Hasher>, host: &IdentityKeys) -> String {
    store.issue(SECRET, NOW, 300).unwrap();
    let payload = InvitePayload {
        inviter: host.device_id(),
        secret: SECRET.to_vec(),
        expires_at: NOW + 300,
        scope: 0,
        hints: vec!["192.168.1.20:47600".to_string()],
    };
    payload.encode().unwrap()
}

fn run(
    scanner: &IdentityKeys,
    host: &IdentityKeys,
    scanner_psk: &[u8; 32],
    host_psk: &[u8; 32],
    expected_host: &DeviceId,
) -> Result<Outcome, CryptoError> {
    let ns = NoiseStatic::generate()?;
    let nh = NoiseStatic::generate()?;
    let mut init = Handshake::initiator_paired(&ns, scanner, scanner_psk)?;
    let mut resp = Handshake::responder_paired(&nh, host, host_psk)?;
    let m1 = init.write()?;
    resp.read(&m1)?;
    let m2 = resp.write()?;
    init.read(&m2)?;
    let m3 = init.write()?;
    resp.read(&m3)?;
    let scanner_sas = init.sas().ok_or(CryptoError::BadState)?;
    let host_sas = resp.sas().ok_or(CryptoError::BadState)?;
    let (scanner_channel, _) = init.finish(Some(expected_host))?;
    let (host_channel, remote) = resp.finish(None)?;
    Ok(Outcome { scanner_sas, host_sas, scanner_channel, host_channel, host_sees: remote.device_id })
}

#[test]
fn qr_pairing_works_from_invite_to_first_message_and_the_invite_dies() {
    let host = keys(1);
    let scanner = keys(2);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);

    let payload = InvitePayload::decode(&text).unwrap();
    payload.check_time(NOW + 10).unwrap();
    let scanner_psk = pairing_psk(&payload.secret).unwrap();
    let host_psk = pairing_psk(SECRET).unwrap();

    let mut out = run(&scanner, &host, &scanner_psk, &host_psk, &payload.inviter).unwrap();
    assert_eq!(out.scanner_sas, out.host_sas);
    assert_eq!(out.host_sees, scanner.device_id());

    assert_eq!(store.redeem(SECRET, NOW + 12), Ok(()));
    let packet = out.scanner_channel.seal(b"hello after pairing").unwrap();
    assert_eq!(out.host_channel.open(&packet).unwrap(), b"hello after pairing".to_vec());

    // a photo of the QR is useless now
    assert_eq!(store.redeem(SECRET, NOW + 20), Err(RedeemError::AlreadyUsed));
    assert_eq!(store.issue(SECRET, NOW + 20, 300), Err(IssueError::AlreadyIssued));
}

#[test]
fn someone_who_has_the_secret_but_not_the_inviters_key_is_refused_by_the_scanner() {
    let host = keys(1);
    let attacker = keys(9);
    let scanner = keys(2);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);
    let payload = InvitePayload::decode(&text).unwrap();
    let psk = pairing_psk(&payload.secret).unwrap();

    let result = run(&scanner, &attacker, &psk, &psk, &payload.inviter);
    assert_eq!(result.err(), Some(CryptoError::WrongPeer));
}

#[test]
fn someone_without_the_secret_cannot_pair_and_is_locked_out_after_three_tries() {
    let host = keys(1);
    let attacker = keys(9);
    let host_psk = pairing_psk(SECRET).unwrap();
    let mut limiter = AttemptLimiter::new(3, 60);
    for i in 0..3u64 {
        assert!(limiter.allow(NOW + i));
        let guess = pairing_psk(format!("wrong-guess-number-{}-xxxxxxxx", i).as_bytes()).unwrap();
        let result = run(&attacker, &host, &guess, &host_psk, &host.device_id());
        assert_eq!(result.err(), Some(CryptoError::HandshakeFailed));
        limiter.record_failure(NOW + i);
    }
    assert!(!limiter.allow(NOW + 3));
    assert!(limiter.allow(NOW + 2 + 60));
}

#[test]
fn an_old_qr_is_refused_before_any_connection() {
    let host = keys(1);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);
    let payload = InvitePayload::decode(&text).unwrap();
    assert_eq!(payload.check_time(NOW + 300 + 31), Err(QrError::Expired));
}

#[test]
fn a_handshake_that_finishes_after_the_invite_expired_must_not_be_trusted() {
    let host = keys(1);
    let scanner = keys(2);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);
    let payload = InvitePayload::decode(&text).unwrap();
    let psk = pairing_psk(&payload.secret).unwrap();
    assert!(run(&scanner, &host, &psk, &psk, &payload.inviter).is_ok());
    assert_eq!(store.redeem(SECRET, NOW + 301), Err(RedeemError::Expired));
}

#[test]
fn after_pairing_a_secret_sent_over_the_channel_gives_both_devices_the_same_discovery_tags() {
    let host = keys(1);
    let scanner = keys(2);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);
    let payload = InvitePayload::decode(&text).unwrap();
    let psk = pairing_psk(&payload.secret).unwrap();
    let mut out = run(&scanner, &host, &psk, &psk, &payload.inviter).unwrap();

    // the app makes this value with the platform's secure random generator and keeps it in the
    // device's secure storage; it travels only inside the encrypted channel
    let pair_secret = [0x5au8; 32];
    let packet = out.scanner_channel.seal(&pair_secret).unwrap();
    let received = out.host_channel.open(&packet).unwrap();
    assert_eq!(received, pair_secret.to_vec());
    let mut got = [0u8; 32];
    got.copy_from_slice(&received);

    let key_scanner = discovery_key(&pair_secret).unwrap();
    let key_host = discovery_key(&got).unwrap();
    assert_eq!(key_scanner, key_host);
    let tag_seen_by_host = beacon_tag(&key_host, 7, &scanner.device_id()).unwrap();
    assert_eq!(tag_seen_by_host, beacon_tag(&key_scanner, 7, &scanner.device_id()).unwrap());
    assert_ne!(tag_seen_by_host, beacon_tag(&key_scanner, 7, &host.device_id()).unwrap());
}

#[test]
fn the_pair_secret_is_accepted_once_and_never_twice() {
    let host = keys(1);
    let scanner = keys(2);
    let mut store = InviteStore::new(Sha256Hasher);
    let text = new_invite(&mut store, &host);
    let payload = InvitePayload::decode(&text).unwrap();
    let psk = pairing_psk(&payload.secret).unwrap();
    let mut out = run(&scanner, &host, &psk, &psk, &payload.inviter).unwrap();

    // a message of another kind is not a pair secret and does not use up the one chance
    let ping = encode(&Envelope {
        version: PROTOCOL_VERSION,
        session_id: 0,
        message_id: 2,
        counter: 0,
        message: Message::Ping { nonce: 1 },
    })
    .unwrap();
    let ping_packet = out.scanner_channel.seal(&ping).unwrap();
    let mut receiver = SecretReceiver::new();
    assert_eq!(receiver.open(&mut out.host_channel, &ping_packet).err(), Some(CryptoError::BadState));

    let secret = PairSecret::from_random([0x42u8; 32]).unwrap();
    let packet = seal_pair_secret(&mut out.scanner_channel, &secret).unwrap();
    let got = receiver.open(&mut out.host_channel, &packet).unwrap();
    assert_eq!(got, secret);
    assert_eq!(got.discovery_key().unwrap(), secret.discovery_key().unwrap());

    // the same packet again, and a second (different) secret, are both refused
    assert!(receiver.open(&mut out.host_channel, &packet).is_err());
    let other = PairSecret::from_random([0x43u8; 32]).unwrap();
    let second = seal_pair_secret(&mut out.scanner_channel, &other).unwrap();
    assert_eq!(receiver.open(&mut out.host_channel, &second).err(), Some(CryptoError::BadState));
}

#[test]
fn pair_secret_rules_and_no_printing() {
    assert_eq!(PairSecret::from_random([0u8; 32]).err(), Some(CryptoError::BadKey));
    assert_eq!(PairSecret::from_stored(&[1u8; 31]).err(), Some(CryptoError::BadKey));
    let stored = PairSecret::from_stored(&[7u8; 32]).unwrap();
    assert_eq!(stored.as_bytes(), &[7u8; 32]);
    let text = format!("{:?}", stored);
    assert!(text.contains("redacted"));
    assert!(!text.contains('7'));
}
