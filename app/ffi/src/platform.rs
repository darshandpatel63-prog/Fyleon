// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The platform side of the core as a folder of small files: the identity seed, the pair secrets,
//! the pair list and the last known address of each paired device.
//!
//! KNOWN LIMIT (docs/v3/35, risk R-49): these files are in the app's private folder, but they are not
//! in the Android Keystore or the Windows credential store yet. The trait in `rld_app_core::platform`
//! asks for protected storage; this test build does not have it. Before a real release the storage
//! must move to the system's secure storage.

use rld_app_core::platform::Platform;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub struct FilePlatform {
    dir: PathBuf,
}

impl FilePlatform {
    pub fn new(dir: &Path) -> Result<FilePlatform, String> {
        fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {}", dir.display(), e))?;
        Ok(FilePlatform { dir: dir.to_path_buf() })
    }

    /// One file per key. Every byte that is not a letter, a digit, `_` or `-` is written as `%XX`,
    /// so two different keys never share a file and a key can never leave the folder.
    fn file_for(&self, key: &str) -> PathBuf {
        let mut name = String::with_capacity(key.len() + 4);
        for b in key.bytes() {
            if b.is_ascii_alphanumeric() || b == b'_' || b == b'-' {
                name.push(b as char);
            } else {
                name.push_str(&format!("%{:02X}", b));
            }
        }
        name.push_str(".bin");
        self.dir.join(name)
    }
}

#[cfg(unix)]
fn restrict(path: &Path) {
    use std::os::unix::fs::PermissionsExt;
    let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
}

#[cfg(not(unix))]
fn restrict(_path: &Path) {}

impl Platform for FilePlatform {
    fn now(&self) -> u64 {
        match SystemTime::now().duration_since(UNIX_EPOCH) {
            Ok(d) => d.as_secs(),
            Err(_) => 0,
        }
    }

    fn random(&mut self, out: &mut [u8]) {
        // If the system gives no random bytes the buffer stays all zero, and the core refuses to
        // make an identity or an invite from it (CoreError::NoRandom).
        if getrandom::getrandom(out).is_err() {
            for b in out.iter_mut() {
                *b = 0;
            }
        }
    }

    fn store_get(&self, key: &str) -> Option<Vec<u8>> {
        fs::read(self.file_for(key)).ok()
    }

    fn store_put(&mut self, key: &str, value: &[u8]) {
        let path = self.file_for(key);
        let tmp = path.with_extension("tmp");
        if fs::write(&tmp, value).is_err() {
            return;
        }
        restrict(&tmp);
        let _ = fs::rename(&tmp, &path);
    }

    fn store_delete(&mut self, key: &str) {
        let _ = fs::remove_file(self.file_for(key));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};

    static COUNTER: AtomicU64 = AtomicU64::new(0);

    pub fn temp_dir(tag: &str) -> PathBuf {
        let n = COUNTER.fetch_add(1, Ordering::SeqCst);
        let dir = std::env::temp_dir().join(format!("rld-ffi-{}-{}-{}", tag, std::process::id(), n));
        let _ = fs::remove_dir_all(&dir);
        dir
    }

    #[test]
    fn put_get_delete_round_trip() {
        let dir = temp_dir("rt");
        let mut p = FilePlatform::new(&dir).unwrap();
        assert_eq!(p.store_get("pair:ab"), None);
        p.store_put("pair:ab", b"secret");
        assert_eq!(p.store_get("pair:ab"), Some(b"secret".to_vec()));
        p.store_put("pair:ab", b"newer");
        assert_eq!(p.store_get("pair:ab"), Some(b"newer".to_vec()));
        p.store_delete("pair:ab");
        assert_eq!(p.store_get("pair:ab"), None);
        p.store_delete("pair:ab"); // deleting twice is fine
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn different_keys_never_share_a_file_and_cannot_leave_the_folder() {
        let dir = temp_dir("keys");
        let mut p = FilePlatform::new(&dir).unwrap();
        p.store_put("pair:ab", b"1");
        p.store_put("pair_ab", b"2");
        p.store_put("../escape", b"3");
        assert_eq!(p.store_get("pair:ab"), Some(b"1".to_vec()));
        assert_eq!(p.store_get("pair_ab"), Some(b"2".to_vec()));
        assert_eq!(p.store_get("../escape"), Some(b"3".to_vec()));
        assert!(!dir.parent().unwrap().join("escape.bin").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn values_survive_a_restart() {
        let dir = temp_dir("restart");
        {
            let mut p = FilePlatform::new(&dir).unwrap();
            p.store_put("identity_seed", &[7u8; 32]);
        }
        let p = FilePlatform::new(&dir).unwrap();
        assert_eq!(p.store_get("identity_seed"), Some(vec![7u8; 32]));
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn random_is_filled_and_time_is_sane() {
        let dir = temp_dir("rand");
        let mut p = FilePlatform::new(&dir).unwrap();
        let mut a = [0u8; 32];
        let mut b = [0u8; 32];
        p.random(&mut a);
        p.random(&mut b);
        assert_ne!(a, [0u8; 32]);
        assert_ne!(a, b);
        assert!(p.now() > 1_700_000_000);
        let _ = fs::remove_dir_all(&dir);
    }

    #[cfg(unix)]
    #[test]
    fn files_are_private_to_the_app() {
        use std::os::unix::fs::PermissionsExt;
        let dir = temp_dir("perm");
        let mut p = FilePlatform::new(&dir).unwrap();
        p.store_put("identity_seed", &[1u8; 32]);
        let mode = fs::metadata(p.file_for("identity_seed")).unwrap().permissions().mode();
        assert_eq!(mode & 0o077, 0);
        let _ = fs::remove_dir_all(&dir);
    }
}
