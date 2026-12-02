// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! Two safety helpers for the phone side.
//!
//! * [`RateLimiter`]: a token bucket in whole events (kept in thousandths so no floating point is
//!   needed). A peer that sends faster than the allowed rate is refused, not queued.
//! * [`KeyTracker`]: remembers which keys and buttons are held down and, when the session stops,
//!   gives the release events so that nothing stays stuck on the phone.

use crate::event::{InputError, InputEvent};
use std::collections::BTreeSet;

pub const MAX_PRESSED: usize = 64;

#[derive(Debug, Clone)]
pub struct RateLimiter {
    capacity_milli: u64,
    refill_per_ms: u64,
    tokens_milli: u64,
    last_ms: u64,
}

impl RateLimiter {
    /// `capacity` events of burst, `refill_per_sec` events per second. Starts full.
    pub fn new(capacity: u32, refill_per_sec: u32) -> RateLimiter {
        let cap = u64::from(capacity) * 1000;
        RateLimiter { capacity_milli: cap, refill_per_ms: u64::from(refill_per_sec), tokens_milli: cap, last_ms: 0 }
    }

    /// The default for input: a burst of 200 events and 1000 events per second.
    pub fn for_input() -> RateLimiter {
        RateLimiter::new(200, 1000)
    }

    /// Takes `n` events from the bucket if they are available. `now_ms` may only go forward;
    /// a clock that goes back gives no refill.
    pub fn allow(&mut self, now_ms: u64, n: u32) -> bool {
        let elapsed = now_ms.saturating_sub(self.last_ms);
        if now_ms > self.last_ms {
            self.last_ms = now_ms;
        }
        self.tokens_milli = self
            .tokens_milli
            .saturating_add(elapsed.saturating_mul(self.refill_per_ms))
            .min(self.capacity_milli);
        let need = u64::from(n) * 1000;
        if self.tokens_milli >= need {
            self.tokens_milli -= need;
            true
        } else {
            false
        }
    }
}

#[derive(Debug, Default)]
pub struct KeyTracker {
    keys: BTreeSet<u16>,
    buttons: BTreeSet<u8>,
}

impl KeyTracker {
    pub fn new() -> KeyTracker {
        KeyTracker::default()
    }

    pub fn pressed(&self) -> usize {
        self.keys.len() + self.buttons.len()
    }

    pub fn apply(&mut self, event: &InputEvent) -> Result<(), InputError> {
        match event {
            InputEvent::Key { code, down } => {
                if *down {
                    if self.keys.len() >= MAX_PRESSED && !self.keys.contains(code) {
                        return Err(InputError::TooManyPressed);
                    }
                    self.keys.insert(*code);
                } else {
                    self.keys.remove(code);
                }
            }
            InputEvent::Button { button, down } => {
                if *down {
                    self.buttons.insert(*button);
                } else {
                    self.buttons.remove(button);
                }
            }
            _ => {}
        }
        Ok(())
    }

    /// Release events for everything still held, keys first, in ascending order. Clears the tracker.
    pub fn release_all(&mut self) -> Vec<InputEvent> {
        let mut out: Vec<InputEvent> = Vec::new();
        for code in self.keys.iter() {
            out.push(InputEvent::Key { code: *code, down: false });
        }
        for button in self.buttons.iter() {
            out.push(InputEvent::Button { button: *button, down: false });
        }
        self.keys.clear();
        self.buttons.clear();
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rate_limiter_matches_the_python_model() {
        let steps: [(u64, u32); 8] = [
            (1000, 10),
            (1000, 1),
            (1001, 1),
            (1010, 9),
            (1010, 1),
            (500, 1),
            (10_000_000, 11),
            (10_000_000, 10),
        ];
        let mut limiter = RateLimiter::new(10, 1000);
        let got: Vec<bool> = steps.iter().map(|(now, n)| limiter.allow(*now, *n)).collect();
        assert_eq!(got, vec![true, false, true, true, false, false, false, true]);
    }

    #[test]
    fn default_limiter_allows_a_burst_and_then_refuses_a_flood() {
        let mut limiter = RateLimiter::for_input();
        assert!(limiter.allow(5_000, 200));
        assert!(!limiter.allow(5_000, 1));
        assert!(limiter.allow(5_100, 100));
    }

    #[test]
    fn tracker_releases_everything_that_is_held() {
        let mut t = KeyTracker::new();
        t.apply(&InputEvent::Key { code: 26, down: true }).unwrap();
        t.apply(&InputEvent::Key { code: 4, down: true }).unwrap();
        t.apply(&InputEvent::Key { code: 4, down: true }).unwrap();
        t.apply(&InputEvent::Button { button: 1, down: true }).unwrap();
        t.apply(&InputEvent::Key { code: 26, down: false }).unwrap();
        t.apply(&InputEvent::PointerMove { dx: 1, dy: 1 }).unwrap();
        assert_eq!(t.pressed(), 2);
        let released = t.release_all();
        assert_eq!(
            released,
            vec![InputEvent::Key { code: 4, down: false }, InputEvent::Button { button: 1, down: false }]
        );
        assert_eq!(t.pressed(), 0);
        assert!(t.release_all().is_empty());
    }

    #[test]
    fn too_many_held_keys_are_refused() {
        let mut t = KeyTracker::new();
        for code in 4u16..(4 + MAX_PRESSED as u16) {
            t.apply(&InputEvent::Key { code, down: true }).unwrap();
        }
        assert_eq!(
            t.apply(&InputEvent::Key { code: 200, down: true }),
            Err(InputError::TooManyPressed)
        );
        // a key that is already held is not "one more"
        assert!(t.apply(&InputEvent::Key { code: 4, down: true }).is_ok());
    }
}
