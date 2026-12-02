// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! What the core needs from the phone or computer it runs on. The app implements this once per
//! system (secure storage = Android Keystore or Windows credential storage); the tests use a fake.

pub trait Platform {
    /// Seconds since 1970 (the same clock for both devices, within a few seconds).
    fn now(&self) -> u64;
    /// Fills `out` with bytes from the platform's secure random generator. Never from a
    /// predictable source.
    fn random(&mut self, out: &mut [u8]);
    /// Secret values (identity seed, pair secrets). Must be protected storage, not a plain file.
    fn store_get(&self, key: &str) -> Option<Vec<u8>>;
    fn store_put(&mut self, key: &str, value: &[u8]);
    /// Removes a value for good (used when a pair is disconnected or blocked and its keys must go).
    fn store_delete(&mut self, key: &str);
}
