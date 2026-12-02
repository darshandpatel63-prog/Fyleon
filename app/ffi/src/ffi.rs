// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The C functions that the Flutter app calls through `dart:ffi` (docs/v3/35).
//!
//! This is the only module of the crate that is allowed to contain unsafe code. The rules:
//! * Every pointer is checked for null and every length is limited before a slice is made.
//! * Text must be valid UTF-8 and at most 64 KB.
//! * Nothing panics across the boundary: each function catches panics and returns -9.
//! * The functions return at once. Anything that waits for the network runs on the worker thread
//!   (`core.rs`); the answers come back as events that the app polls with `rld_poll`.
//! * `rld_alloc` and `rld_free` give the app memory without any extra package.
//! * No secret is ever returned: only the text events that `core.rs` documents.
//!
//! Return codes: 0 or a length on success; -1 bad arguments; -2 already started; -3 start failed
//! (see `rld_last_error`); -4 the command was refused (see `rld_last_error`); -5 not started;
//! -9 internal error.

use crate::core::{Config, Handle, CORE_VERSION, DEFAULT_PORT};
use std::path::PathBuf;
use std::sync::Mutex;

static HANDLE: Mutex<Option<Handle>> = Mutex::new(None);
static LAST_ERROR: Mutex<String> = Mutex::new(String::new());

const MAX_TEXT: usize = 64 * 1024;
const MAX_POLL: usize = 1024 * 1024;

fn set_error(text: &str) {
    if let Ok(mut slot) = LAST_ERROR.lock() {
        *slot = text.to_string();
    }
}

fn guard<F: FnOnce() -> i32>(f: F) -> i32 {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
        Ok(code) => code,
        Err(_) => {
            set_error("internal error: a panic was stopped at the boundary");
            -9
        }
    }
}

/// The caller promises that `ptr` points to `len` readable bytes for the time of the call.
unsafe fn text_from<'a>(ptr: *const u8, len: usize) -> Option<&'a str> {
    if ptr.is_null() || len == 0 || len > MAX_TEXT {
        return None;
    }
    let bytes = std::slice::from_raw_parts(ptr, len);
    std::str::from_utf8(bytes).ok()
}

/// The version of this interface. The app checks it first, so that a library that does not match
/// the app is noticed at once.
#[no_mangle]
pub extern "C" fn rld_version() -> u32 {
    CORE_VERSION
}

/// Reserves `len` bytes that the app can fill (text for `rld_send`, room for `rld_poll`). The memory
/// belongs to this library: give it back with `rld_free` and the same `len`. Returns null when
/// `len` is 0 or more than 1 MB.
#[no_mangle]
pub extern "C" fn rld_alloc(len: usize) -> *mut u8 {
    if len == 0 || len > MAX_POLL {
        return std::ptr::null_mut();
    }
    let boxed: Box<[u8]> = vec![0u8; len].into_boxed_slice();
    Box::into_raw(boxed) as *mut u8
}

/// Gives back memory from `rld_alloc`. A null pointer or a wrong length is ignored.
#[no_mangle]
pub unsafe extern "C" fn rld_free(ptr: *mut u8, len: usize) {
    if ptr.is_null() || len == 0 || len > MAX_POLL {
        return;
    }
    let slice = std::slice::from_raw_parts_mut(ptr, len);
    drop(Box::from_raw(slice as *mut [u8]));
}

/// Starts the core. `dir` is the app's private folder (UTF-8). `port` 0 means the default port.
#[no_mangle]
pub unsafe extern "C" fn rld_start(dir: *const u8, dir_len: usize, port: u16) -> i32 {
    guard(|| {
        let text = match text_from(dir, dir_len) {
            Some(t) => t,
            None => {
                set_error("the folder name is empty, too long or not valid UTF-8");
                return -1;
            }
        };
        let mut slot = match HANDLE.lock() {
            Ok(s) => s,
            Err(_) => return -9,
        };
        if slot.is_some() {
            return -2;
        }
        let config = Config {
            data_dir: PathBuf::from(text),
            port: if port == 0 { DEFAULT_PORT } else { port },
            hint_ip: None,
        };
        match Handle::start(config) {
            Ok(handle) => {
                *slot = Some(handle);
                0
            }
            Err(e) => {
                set_error(&e);
                -3
            }
        }
    })
}

/// Queues one command (see `core.rs` for the list). Returns 0 when it was accepted.
#[no_mangle]
pub unsafe extern "C" fn rld_send(cmd: *const u8, cmd_len: usize) -> i32 {
    guard(|| {
        let text = match text_from(cmd, cmd_len) {
            Some(t) => t,
            None => {
                set_error("the command is empty, too long or not valid UTF-8");
                return -1;
            }
        };
        let slot = match HANDLE.lock() {
            Ok(s) => s,
            Err(_) => return -9,
        };
        match slot.as_ref() {
            None => -5,
            Some(handle) => match handle.send(text) {
                Ok(()) => 0,
                Err(e) => {
                    set_error(&e);
                    -4
                }
            },
        }
    })
}

/// Copies the waiting events into `out` (whole lines, joined by a line break) and returns the number
/// of bytes written (0 when there is nothing). `cap` is the size of `out`, at most 1 MB.
#[no_mangle]
pub unsafe extern "C" fn rld_poll(out: *mut u8, cap: usize) -> i32 {
    guard(|| {
        if out.is_null() || cap == 0 || cap > MAX_POLL {
            return -1;
        }
        let slot = match HANDLE.lock() {
            Ok(s) => s,
            Err(_) => return -9,
        };
        let handle = match slot.as_ref() {
            Some(h) => h,
            None => return -5,
        };
        let text = handle.poll(cap);
        let bytes = text.as_bytes();
        if bytes.len() > cap {
            return -9;
        }
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len());
        bytes.len() as i32
    })
}

/// Copies the text of the last error into `out` and returns its length (0 when there is none).
#[no_mangle]
pub unsafe extern "C" fn rld_last_error(out: *mut u8, cap: usize) -> i32 {
    guard(|| {
        if out.is_null() || cap == 0 || cap > MAX_POLL {
            return -1;
        }
        let text = match LAST_ERROR.lock() {
            Ok(t) => t.clone(),
            Err(_) => return -9,
        };
        let bytes = text.as_bytes();
        let n = if bytes.len() > cap { cap } else { bytes.len() };
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, n);
        n as i32
    })
}

/// Stops the core and waits for its thread. Calling it twice is fine.
#[no_mangle]
pub extern "C" fn rld_stop() -> i32 {
    guard(|| {
        let taken = match HANDLE.lock() {
            Ok(mut slot) => slot.take(),
            Err(_) => return -9,
        };
        if let Some(handle) = taken {
            handle.stop();
        }
        0
    })
}
