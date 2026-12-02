// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The five C functions, called the way the Flutter app calls them: with raw pointers and lengths.
//! One test only, because the functions work on one global core.

use rld_ffi::ffi::*;
use std::time::{Duration, Instant};

#[test]
fn the_c_functions_check_their_arguments_and_run_the_core() {
    assert_eq!(rld_version(), 1);
    let mut buf = vec![0u8; 8192];
    let list = b"list";

    // memory for the app: a null pointer for a bad size, a usable block otherwise
    assert!(rld_alloc(0).is_null());
    assert!(rld_alloc(2 * 1024 * 1024).is_null());
    let block = rld_alloc(64);
    assert!(!block.is_null());
    unsafe {
        std::ptr::write_bytes(block, 0xAB, 64);
        rld_free(block, 64);
        rld_free(std::ptr::null_mut(), 64); // ignored
        rld_free(block, 0); // ignored (and the block is already gone, so nothing is touched)
    }

    unsafe {
        // before the start
        assert_eq!(rld_poll(buf.as_mut_ptr(), buf.len()), -5);
        assert_eq!(rld_send(list.as_ptr(), list.len()), -5);

        // bad arguments are refused, nothing crashes
        assert_eq!(rld_start(std::ptr::null(), 0, 0), -1);
        assert_eq!(rld_start(std::ptr::null(), 5, 0), -1);
        let junk = [0xFFu8, 0xFE, 0xFD];
        assert_eq!(rld_start(junk.as_ptr(), junk.len(), 0), -1);
        assert_eq!(rld_send(std::ptr::null(), 0), -1);
        assert_eq!(rld_poll(std::ptr::null_mut(), 10), -1);
        assert_eq!(rld_poll(buf.as_mut_ptr(), 0), -1);
        assert_eq!(rld_last_error(std::ptr::null_mut(), 10), -1);
    }

    let dir = std::env::temp_dir().join(format!("rld-ffi-c-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let dir_text = dir.to_string_lossy().to_string();
    let dir_bytes = dir_text.as_bytes();

    unsafe {
        assert_eq!(rld_start(dir_bytes.as_ptr(), dir_bytes.len(), 0), 0);
        assert_eq!(rld_start(dir_bytes.as_ptr(), dir_bytes.len(), 0), -2); // only once

        // a good command is queued, a bad one is refused with a reason
        assert_eq!(rld_send(list.as_ptr(), list.len()), 0);
        let bad = b"nonsense";
        assert_eq!(rld_send(bad.as_ptr(), bad.len()), -4);
        let n = rld_last_error(buf.as_mut_ptr(), buf.len());
        assert!(n > 0);
        let reason = String::from_utf8(buf[..n as usize].to_vec()).unwrap();
        assert!(reason.contains("unknown command"));
        let not_text = [0xFFu8, 0xFE];
        assert_eq!(rld_send(not_text.as_ptr(), not_text.len()), -1);

        // the events of the start and of the list arrive
        let mut text = String::new();
        let deadline = Instant::now() + Duration::from_secs(10);
        while !(text.contains("ready|device=") && text.contains("peers_end")) {
            let n = rld_poll(buf.as_mut_ptr(), buf.len());
            assert!(n >= 0);
            text.push_str(std::str::from_utf8(&buf[..n as usize]).unwrap());
            text.push('\n');
            assert!(Instant::now() < deadline, "no events: {}", text);
            std::thread::sleep(Duration::from_millis(20));
        }
        assert!(text.contains("version=1"));

        // a tiny buffer never overruns: events that cannot fit are kept or dropped, never half written
        assert_eq!(rld_send(list.as_ptr(), list.len()), 0);
        std::thread::sleep(Duration::from_millis(200));
        let mut small = [0u8; 4];
        let n = rld_poll(small.as_mut_ptr(), small.len());
        assert!(n >= 0 && (n as usize) <= small.len());

        assert_eq!(rld_stop(), 0);
        assert_eq!(rld_stop(), 0); // twice is fine
        assert_eq!(rld_send(list.as_ptr(), list.len()), -5);
    }
    let _ = std::fs::remove_dir_all(&dir);
}
