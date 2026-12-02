// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
#![forbid(unsafe_code)]
//! Crypto glue built ONLY from audited libraries (no custom cryptography).
//!
//! * `Sha256Hasher`: implements `rld_identity::Hasher256`.
//! * `IdentityKeys` / `Ed25519Verifier`: Ed25519 identity and signature checking.
//! * `Handshake` / `SecureChannel`: Noise XX (via `snow`) with a signed identity binding
//!   and replay protection.
//! Randomness is never generated here except by `snow` for fresh Noise keys; Ed25519 seeds
//! are supplied by the caller (platform secure random).

use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use hkdf::Hkdf;
use rld_identity::{DeviceId, Hasher256, SignatureVerifier};
use rld_protocol::ReplayWindow;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;

const NOISE_PARAMS: &str = "Noise_XX_25519_ChaChaPoly_BLAKE2s";
const NOISE_PARAMS_PSK: &str = "Noise_XXpsk3_25519_ChaChaPoly_BLAKE2s";
const BIND_CONTEXT: &[u8] = b"RLD-NOISE-BIND-v1";
const TAG_LEN: usize = 16;
const MAX_NOISE_MESSAGE: usize = 65535;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CryptoError {
    BadKey,
    HandshakeFailed,
    WrongPeer,
    BadBinding,
    Decrypt,
    Replay,
    TooLarge,
    BadState,
    CounterExhausted,
}

pub mod pair_secret;
pub use pair_secret::{seal_pair_secret, PairSecret, SecretReceiver};

pub struct Sha256Hasher;

impl Hasher256 for Sha256Hasher {
    fn hash(&self, data: &[u8]) -> [u8; 32] {
        let mut h = Sha256::new();
        h.update(data);
        let out = h.finalize();
        let mut a = [0u8; 32];
        a.copy_from_slice(&out);
        a
    }
}

/// A device id is the first 16 bytes of SHA-256 of its Ed25519 public key.
pub fn device_id_from_public_key(public_key: &[u8; 32]) -> DeviceId {
    let h = Sha256Hasher.hash(public_key);
    let mut id = [0u8; 16];
    id.copy_from_slice(&h[..16]);
    id
}

/// Turns the high-entropy secret from the QR code into the 32-byte Noise pre-shared key (HKDF-SHA256).
pub fn pairing_psk(invite_secret: &[u8]) -> Result<[u8; 32], CryptoError> {
    let hk = Hkdf::<Sha256>::new(Some(b"RLD-PAIR-v1"), invite_secret);
    let mut okm = [0u8; 32];
    hk.expand(b"RLD-pairing-psk", &mut okm).map_err(|_| CryptoError::BadKey)?;
    Ok(okm)
}

/// Key for private discovery, derived from the pair secret that both devices hold after pairing
/// (HKDF-SHA256). Strangers cannot compute it, so they cannot recognise a device (docs/v2/12).
pub fn discovery_key(pair_secret: &[u8; 32]) -> Result<[u8; 32], CryptoError> {
    let hk = Hkdf::<Sha256>::new(Some(b"RLD-DISC-v1"), pair_secret);
    let mut okm = [0u8; 32];
    hk.expand(b"RLD-discovery-key", &mut okm).map_err(|_| CryptoError::BadKey)?;
    Ok(okm)
}

/// The 16-byte presence tag that `sender` announces during time slot `epoch`. It changes every
/// slot and is different for every sender, so an observer sees random-looking bytes. A tag is only
/// a hint "this device may be near"; trust always comes from the handshake.
pub fn beacon_tag(
    discovery_key: &[u8; 32],
    epoch: u64,
    sender: &DeviceId,
) -> Result<[u8; 16], CryptoError> {
    let hk = Hkdf::<Sha256>::new(Some(b"RLD-BEACON-v1"), discovery_key);
    let mut info: Vec<u8> = Vec::with_capacity(24);
    info.extend_from_slice(&epoch.to_be_bytes());
    info.extend_from_slice(sender);
    let mut tag = [0u8; 16];
    hk.expand(&info, &mut tag).map_err(|_| CryptoError::BadKey)?;
    Ok(tag)
}

fn sas_from_handshake_hash(hash: &[u8]) -> String {
    let mut data: Vec<u8> = b"RLD-SAS-v1".to_vec();
    data.extend_from_slice(hash);
    let h = Sha256Hasher.hash(&data);
    let n = u32::from_be_bytes([h[0], h[1], h[2], h[3]]) % 1_000_000;
    format!("{:06}", n)
}

pub struct IdentityKeys {
    signing: SigningKey,
}

impl IdentityKeys {
    /// `seed` must come from the platform's secure random generator.
    pub fn from_seed(seed: &[u8; 32]) -> Self {
        IdentityKeys { signing: SigningKey::from_bytes(seed) }
    }

    pub fn public_key(&self) -> [u8; 32] {
        self.signing.verifying_key().to_bytes()
    }

    pub fn device_id(&self) -> DeviceId {
        device_id_from_public_key(&self.public_key())
    }

    pub fn sign(&self, message: &[u8]) -> Vec<u8> {
        self.signing.sign(message).to_bytes().to_vec()
    }
}

/// Knows the public keys of the devices it may verify, found by device id.
pub struct Ed25519Verifier {
    keys: BTreeMap<DeviceId, VerifyingKey>,
}

impl Ed25519Verifier {
    pub fn new() -> Self {
        Ed25519Verifier { keys: BTreeMap::new() }
    }

    /// Returns the device id derived from the public key.
    pub fn add_public_key(&mut self, public_key: &[u8; 32]) -> Result<DeviceId, CryptoError> {
        let vk = VerifyingKey::from_bytes(public_key).map_err(|_| CryptoError::BadKey)?;
        let id = device_id_from_public_key(public_key);
        self.keys.insert(id, vk);
        Ok(id)
    }
}

impl Default for Ed25519Verifier {
    fn default() -> Self {
        Ed25519Verifier::new()
    }
}

impl SignatureVerifier for Ed25519Verifier {
    fn verify(&self, signer: &DeviceId, message: &[u8], signature: &[u8]) -> bool {
        let vk = match self.keys.get(signer) {
            Some(k) => k,
            None => return false,
        };
        let sig = match Signature::from_slice(signature) {
            Ok(s) => s,
            Err(_) => return false,
        };
        vk.verify(message, &sig).is_ok()
    }
}

/// A fresh X25519 key pair for the Noise handshake.
pub struct NoiseStatic {
    pub public: [u8; 32],
    private: Vec<u8>,
}

impl NoiseStatic {
    /// Uses the operating system random generator through `snow`.
    pub fn generate() -> Result<NoiseStatic, CryptoError> {
        let params: snow::params::NoiseParams = NOISE_PARAMS.parse().map_err(|_| CryptoError::HandshakeFailed)?;
        let kp = snow::Builder::new(params).generate_keypair().map_err(|_| CryptoError::HandshakeFailed)?;
        if kp.public.len() != 32 {
            return Err(CryptoError::BadKey);
        }
        let mut public = [0u8; 32];
        public.copy_from_slice(&kp.public);
        Ok(NoiseStatic { public, private: kp.private })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RemoteIdentity {
    pub device_id: DeviceId,
    pub ed_public: [u8; 32],
}

/// Noise XX handshake with a signed binding between the Noise key and the Ed25519 identity.
pub struct Handshake {
    state: snow::HandshakeState,
    binding: Vec<u8>,
    is_initiator: bool,
    writes: u8,
    remote: Option<RemoteIdentity>,
}

fn binding_message(noise_public: &[u8]) -> Vec<u8> {
    let mut m: Vec<u8> = BIND_CONTEXT.to_vec();
    m.extend_from_slice(noise_public);
    m
}

impl Handshake {
    fn new(
        noise: &NoiseStatic,
        identity: &IdentityKeys,
        initiator: bool,
        psk: Option<&[u8; 32]>,
    ) -> Result<Handshake, CryptoError> {
        let name = if psk.is_some() { NOISE_PARAMS_PSK } else { NOISE_PARAMS };
        let params: snow::params::NoiseParams = name.parse().map_err(|_| CryptoError::HandshakeFailed)?;
        let mut builder = snow::Builder::new(params).local_private_key(&noise.private);
        if let Some(key) = psk {
            builder = builder.psk(3, key);
        }
        let built = if initiator { builder.build_initiator() } else { builder.build_responder() };
        let state = built.map_err(|_| CryptoError::HandshakeFailed)?;
        let mut binding: Vec<u8> = identity.public_key().to_vec();
        binding.extend_from_slice(&identity.sign(&binding_message(&noise.public)));
        Ok(Handshake { state, binding, is_initiator: initiator, writes: 0, remote: None })
    }

    pub fn initiator(noise: &NoiseStatic, identity: &IdentityKeys) -> Result<Handshake, CryptoError> {
        Handshake::new(noise, identity, true, None)
    }

    pub fn responder(noise: &NoiseStatic, identity: &IdentityKeys) -> Result<Handshake, CryptoError> {
        Handshake::new(noise, identity, false, None)
    }

    /// First-time pairing: both sides also mix in a secret that only the QR code carries.
    /// A man in the middle who never saw the QR cannot finish this handshake.
    pub fn initiator_paired(noise: &NoiseStatic, identity: &IdentityKeys, psk: &[u8; 32]) -> Result<Handshake, CryptoError> {
        Handshake::new(noise, identity, true, Some(psk))
    }

    pub fn responder_paired(noise: &NoiseStatic, identity: &IdentityKeys, psk: &[u8; 32]) -> Result<Handshake, CryptoError> {
        Handshake::new(noise, identity, false, Some(psk))
    }

    /// Six digits both screens show; the owner confirms they match (docs/v2/05).
    /// Only available once the handshake is finished, before `finish` is called.
    pub fn sas(&self) -> Option<String> {
        if !self.state.is_handshake_finished() {
            return None;
        }
        Some(sas_from_handshake_hash(self.state.get_handshake_hash()))
    }

    pub fn is_finished(&self) -> bool {
        self.state.is_handshake_finished()
    }

    /// Next outgoing handshake message. The identity binding travels inside the
    /// second message (responder) and the third message (initiator).
    pub fn write(&mut self) -> Result<Vec<u8>, CryptoError> {
        let carries_binding = (self.is_initiator && self.writes == 1) || (!self.is_initiator && self.writes == 0);
        let payload: Vec<u8> = if carries_binding { self.binding.clone() } else { Vec::new() };
        let mut buf = vec![0u8; MAX_NOISE_MESSAGE];
        let n = self.state.write_message(&payload, &mut buf).map_err(|_| CryptoError::HandshakeFailed)?;
        buf.truncate(n);
        self.writes += 1;
        Ok(buf)
    }

    /// Process an incoming handshake message and verify the identity binding when it arrives.
    pub fn read(&mut self, message: &[u8]) -> Result<(), CryptoError> {
        let mut payload = vec![0u8; MAX_NOISE_MESSAGE];
        let n = self.state.read_message(message, &mut payload).map_err(|_| CryptoError::HandshakeFailed)?;
        payload.truncate(n);
        if payload.is_empty() {
            return Ok(());
        }
        if payload.len() != 96 {
            return Err(CryptoError::BadBinding);
        }
        let remote_static = match self.state.get_remote_static() {
            Some(k) => k.to_vec(),
            None => return Err(CryptoError::BadBinding),
        };
        let mut ed_public = [0u8; 32];
        ed_public.copy_from_slice(&payload[..32]);
        let vk = VerifyingKey::from_bytes(&ed_public).map_err(|_| CryptoError::BadBinding)?;
        let sig = Signature::from_slice(&payload[32..96]).map_err(|_| CryptoError::BadBinding)?;
        vk.verify(&binding_message(&remote_static), &sig).map_err(|_| CryptoError::BadBinding)?;
        self.remote = Some(RemoteIdentity { device_id: device_id_from_public_key(&ed_public), ed_public });
        Ok(())
    }

    /// Finish after all three messages. If `expected_peer` is given the remote device id must match.
    pub fn finish(self, expected_peer: Option<&DeviceId>) -> Result<(SecureChannel, RemoteIdentity), CryptoError> {
        if !self.state.is_handshake_finished() {
            return Err(CryptoError::BadState);
        }
        let remote = match self.remote {
            Some(r) => r,
            None => return Err(CryptoError::BadBinding),
        };
        if let Some(expected) = expected_peer {
            if remote.device_id != *expected {
                return Err(CryptoError::WrongPeer);
            }
        }
        let transport = self.state.into_stateless_transport_mode().map_err(|_| CryptoError::HandshakeFailed)?;
        Ok((SecureChannel { transport, send_counter: 0, replay: ReplayWindow::new() }, remote))
    }

    #[cfg(test)]
    fn with_binding(mut self, binding: Vec<u8>) -> Handshake {
        self.binding = binding;
        self
    }
}

/// Encrypted, authenticated packets. Wire format: counter (8 bytes, big endian) + ciphertext.
/// Out-of-order delivery is allowed inside the replay window; replays are rejected.
pub struct SecureChannel {
    transport: snow::StatelessTransportState,
    send_counter: u64,
    replay: ReplayWindow,
}

impl SecureChannel {
    pub fn seal(&mut self, plaintext: &[u8]) -> Result<Vec<u8>, CryptoError> {
        if plaintext.len() + TAG_LEN > MAX_NOISE_MESSAGE {
            return Err(CryptoError::TooLarge);
        }
        if self.send_counter == u64::MAX {
            return Err(CryptoError::CounterExhausted);
        }
        let counter = self.send_counter;
        let mut buf = vec![0u8; plaintext.len() + TAG_LEN];
        let n = self
            .transport
            .write_message(counter, plaintext, &mut buf)
            .map_err(|_| CryptoError::HandshakeFailed)?;
        buf.truncate(n);
        self.send_counter += 1;
        let mut out: Vec<u8> = counter.to_be_bytes().to_vec();
        out.extend_from_slice(&buf);
        Ok(out)
    }

    pub fn open(&mut self, packet: &[u8]) -> Result<Vec<u8>, CryptoError> {
        if packet.len() < 8 + TAG_LEN {
            return Err(CryptoError::Decrypt);
        }
        let mut c = [0u8; 8];
        c.copy_from_slice(&packet[..8]);
        let counter = u64::from_be_bytes(c);
        let ciphertext = &packet[8..];
        let mut buf = vec![0u8; ciphertext.len()];
        let n = self.transport.read_message(counter, ciphertext, &mut buf).map_err(|_| CryptoError::Decrypt)?;
        buf.truncate(n);
        // only a packet that authenticated may move the replay window
        if !self.replay.check_and_update(counter) {
            return Err(CryptoError::Replay);
        }
        Ok(buf)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rld_identity::revocation::{RevocationList, RevocationRecord};
    use std::collections::BTreeSet;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect::<String>()
    }

    fn from_hex(s: &str) -> Vec<u8> {
        (0..s.len() / 2).map(|i| u8::from_str_radix(&s[2 * i..2 * i + 2], 16).unwrap()).collect()
    }

    fn rfc8032_keys() -> IdentityKeys {
        let seed = from_hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
        let mut s = [0u8; 32];
        s.copy_from_slice(&seed);
        IdentityKeys::from_seed(&s)
    }

    fn keys(seed_byte: u8) -> IdentityKeys {
        IdentityKeys::from_seed(&[seed_byte; 32])
    }

    /// Runs the three handshake messages and returns both finished channels.
    fn connect(
        a: &IdentityKeys,
        b: &IdentityKeys,
    ) -> Result<((SecureChannel, RemoteIdentity), (SecureChannel, RemoteIdentity)), CryptoError> {
        let na = NoiseStatic::generate()?;
        let nb = NoiseStatic::generate()?;
        let mut init = Handshake::initiator(&na, a)?;
        let mut resp = Handshake::responder(&nb, b)?;
        let m1 = init.write()?;
        resp.read(&m1)?;
        let m2 = resp.write()?;
        init.read(&m2)?;
        let m3 = init.write()?;
        resp.read(&m3)?;
        Ok((init.finish(Some(&b.device_id()))?, resp.finish(Some(&a.device_id()))?))
    }

    #[test]
    fn sha256_known_answer() {
        assert_eq!(
            hex(&Sha256Hasher.hash(b"abc")),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }

    #[test]
    fn ed25519_rfc8032_test_vector_1() {
        let k = rfc8032_keys();
        assert_eq!(hex(&k.public_key()), "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
        assert_eq!(
            hex(&k.sign(b"")),
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"
        );
    }

    #[test]
    fn device_id_is_a_hash_prefix() {
        let k = rfc8032_keys();
        let full = Sha256Hasher.hash(&k.public_key());
        assert_eq!(k.device_id()[..], full[..16]);
    }

    #[test]
    fn verifier_accepts_good_and_rejects_bad() {
        let k = keys(1);
        let mut v = Ed25519Verifier::new();
        let id = v.add_public_key(&k.public_key()).unwrap();
        assert_eq!(id, k.device_id());
        let sig = k.sign(b"hello");
        assert!(v.verify(&id, b"hello", &sig));
        assert!(!v.verify(&id, b"hellp", &sig)); // message changed
        assert!(!v.verify(&id, b"hello", &sig[..63])); // wrong length
        let mut bad = sig.clone();
        bad[0] ^= 0xff;
        assert!(!v.verify(&id, b"hello", &bad));
        assert!(!v.verify(&[0u8; 16], b"hello", &sig)); // unknown signer
    }

    #[test]
    fn real_signatures_work_with_the_revocation_list() {
        let admin = keys(2);
        let victim = keys(3);
        let mut verifier = Ed25519Verifier::new();
        verifier.add_public_key(&admin.public_key()).unwrap();
        let mut rec = RevocationRecord {
            target: victim.device_id(),
            counter: 1,
            signer: admin.device_id(),
            signature: Vec::new(),
        };
        rec.signature = admin.sign(&rec.signing_bytes());
        let mut admins = BTreeSet::new();
        admins.insert(admin.device_id());
        let mut list = RevocationList::new(verifier);
        assert!(list.apply(&rec, &admins).is_ok());
        assert!(list.is_revoked(&victim.device_id()));
        let mut forged = rec.clone();
        forged.counter = 2; // signature no longer matches
        assert!(list.apply(&forged, &admins).is_err());
    }

    #[test]
    fn handshake_authenticates_both_sides_and_messages_flow() {
        let a = keys(10);
        let b = keys(11);
        let ((mut ca, ra), (mut cb, rb)) = connect(&a, &b).unwrap();
        assert_eq!(ra.device_id, b.device_id());
        assert_eq!(rb.device_id, a.device_id());
        let p1 = ca.seal(b"hello from A").unwrap();
        assert_eq!(cb.open(&p1).unwrap(), b"hello from A".to_vec());
        let p2 = cb.seal(b"hello from B").unwrap();
        assert_eq!(ca.open(&p2).unwrap(), b"hello from B".to_vec());
    }

    #[test]
    fn tampering_and_replay_are_rejected() {
        let ((mut ca, _), (mut cb, _)) = connect(&keys(10), &keys(11)).unwrap();
        let p = ca.seal(b"secret").unwrap();
        let mut flipped = p.clone();
        let last = flipped.len() - 1;
        flipped[last] ^= 1;
        assert_eq!(cb.open(&flipped), Err(CryptoError::Decrypt));
        assert_eq!(cb.open(&p[..10]), Err(CryptoError::Decrypt));
        assert_eq!(cb.open(&p).unwrap(), b"secret".to_vec());
        assert_eq!(cb.open(&p), Err(CryptoError::Replay)); // same packet again
    }

    #[test]
    fn out_of_order_packets_inside_the_window_are_accepted() {
        let ((mut ca, _), (mut cb, _)) = connect(&keys(10), &keys(11)).unwrap();
        let p0 = ca.seal(b"zero").unwrap();
        let p1 = ca.seal(b"one").unwrap();
        let p2 = ca.seal(b"two").unwrap();
        assert_eq!(cb.open(&p2).unwrap(), b"two".to_vec());
        assert_eq!(cb.open(&p0).unwrap(), b"zero".to_vec());
        assert_eq!(cb.open(&p1).unwrap(), b"one".to_vec());
        assert_eq!(cb.open(&p1), Err(CryptoError::Replay));
    }

    #[test]
    fn oversize_plaintext_is_refused() {
        let ((mut ca, _), _) = connect(&keys(10), &keys(11)).unwrap();
        let big = vec![0u8; MAX_NOISE_MESSAGE];
        assert_eq!(ca.seal(&big), Err(CryptoError::TooLarge));
        assert!(ca.seal(&vec![0u8; MAX_NOISE_MESSAGE - TAG_LEN]).is_ok());
    }

    #[test]
    fn wrong_expected_peer_is_refused() {
        let a = keys(10);
        let b = keys(11);
        let na = NoiseStatic::generate().unwrap();
        let nb = NoiseStatic::generate().unwrap();
        let mut init = Handshake::initiator(&na, &a).unwrap();
        let mut resp = Handshake::responder(&nb, &b).unwrap();
        let m1 = init.write().unwrap();
        resp.read(&m1).unwrap();
        let m2 = resp.write().unwrap();
        init.read(&m2).unwrap();
        let m3 = init.write().unwrap();
        resp.read(&m3).unwrap();
        let someone_else = keys(99).device_id();
        assert_eq!(init.finish(Some(&someone_else)).err(), Some(CryptoError::WrongPeer));
    }

    #[test]
    fn a_binding_made_for_another_noise_key_is_refused() {
        let a = keys(10);
        let b = keys(11);
        let na = NoiseStatic::generate().unwrap();
        let nb = NoiseStatic::generate().unwrap();
        let other_noise = NoiseStatic::generate().unwrap();
        // B signs a binding for a DIFFERENT noise key, then uses its real handshake key
        let mut forged: Vec<u8> = b.public_key().to_vec();
        forged.extend_from_slice(&b.sign(&binding_message(&other_noise.public)));
        let mut init = Handshake::initiator(&na, &a).unwrap();
        let mut resp = Handshake::responder(&nb, &b).unwrap().with_binding(forged);
        let m1 = init.write().unwrap();
        resp.read(&m1).unwrap();
        let m2 = resp.write().unwrap();
        assert_eq!(init.read(&m2), Err(CryptoError::BadBinding));
    }

    fn paired(
        a: &IdentityKeys,
        b: &IdentityKeys,
        secret_a: &[u8],
        secret_b: &[u8],
    ) -> Result<(String, String, SecureChannel, SecureChannel), CryptoError> {
        let na = NoiseStatic::generate()?;
        let nb = NoiseStatic::generate()?;
        let psk_a = pairing_psk(secret_a)?;
        let psk_b = pairing_psk(secret_b)?;
        let mut init = Handshake::initiator_paired(&na, a, &psk_a)?;
        let mut resp = Handshake::responder_paired(&nb, b, &psk_b)?;
        let m1 = init.write()?;
        resp.read(&m1)?;
        let m2 = resp.write()?;
        init.read(&m2)?;
        let m3 = init.write()?;
        resp.read(&m3)?;
        let sas_a = init.sas().ok_or(CryptoError::BadState)?;
        let sas_b = resp.sas().ok_or(CryptoError::BadState)?;
        let (ca, _) = init.finish(Some(&b.device_id()))?;
        let (cb, _) = resp.finish(Some(&a.device_id()))?;
        Ok((sas_a, sas_b, ca, cb))
    }

    #[test]
    fn pairing_with_the_same_qr_secret_works_and_both_screens_show_the_same_code() {
        let secret = b"0123456789abcdef-qr-secret";
        let (sas_a, sas_b, mut ca, mut cb) = paired(&keys(20), &keys(21), secret, secret).unwrap();
        assert_eq!(sas_a, sas_b);
        assert_eq!(sas_a.len(), 6);
        assert!(sas_a.chars().all(|c| c.is_ascii_digit()));
        let p = ca.seal(b"first message after pairing").unwrap();
        assert_eq!(cb.open(&p).unwrap(), b"first message after pairing".to_vec());
    }

    #[test]
    fn pairing_with_a_different_secret_fails() {
        let result = paired(&keys(20), &keys(21), b"0123456789abcdef-secret-one", b"0123456789abcdef-secret-two");
        assert_eq!(result.err(), Some(CryptoError::HandshakeFailed));
    }

    #[test]
    fn pairing_psk_is_deterministic_and_secret_dependent() {
        let a1 = pairing_psk(b"secret-number-one-1234").unwrap();
        let a2 = pairing_psk(b"secret-number-one-1234").unwrap();
        let b1 = pairing_psk(b"secret-number-two-1234").unwrap();
        assert_eq!(a1, a2);
        assert_ne!(a1, b1);
    }

    #[test]
    fn sas_is_only_available_when_the_handshake_is_finished() {
        let na = NoiseStatic::generate().unwrap();
        let init = Handshake::initiator(&na, &keys(10)).unwrap();
        assert_eq!(init.sas(), None);
    }

    #[test]
    fn finishing_early_is_a_state_error() {
        let a = keys(10);
        let na = NoiseStatic::generate().unwrap();
        let init = Handshake::initiator(&na, &a).unwrap();
        assert_eq!(init.finish(None).err(), Some(CryptoError::BadState));
    }
}
