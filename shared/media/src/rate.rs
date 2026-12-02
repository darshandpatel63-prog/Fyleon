// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! The adaptive plan for the sender: bitrate, frames per second and resolution (docs/v2/13).
//!
//! Once per second the receiver reports the loss (parts per thousand) and the round-trip time.
//! The plan goes **down fast** when the network is bad (a quarter off at 5 % loss or more, a
//! tenth off at 2 % loss or when delay builds up) and **up slowly** when it is good (a tenth more,
//! at least 100 kbit/s, after five good seconds in a row). After a decrease nothing is cut again
//! for two seconds. The plan never goes below the floor of the mode, so the picture degrades
//! (smaller, fewer frames) but is never switched off by this logic.
//!
//! The numbers are design values, not measurements.

pub const COOLDOWN_SECS: u64 = 2;
pub const GOOD_SECONDS_BEFORE_INCREASE: u32 = 5;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum QualityMode {
    /// Keeps the frame rate high, gives up resolution first.
    Smooth,
    Balanced,
    /// Keeps the resolution (sharp text), gives up frame rate first.
    Sharp,
}

impl QualityMode {
    /// (floor, ceiling, start) in kbit/s.
    pub fn bounds(self) -> (u32, u32, u32) {
        match self {
            QualityMode::Smooth => (400, 6000, 2000),
            QualityMode::Balanced => (500, 12000, 3000),
            QualityMode::Sharp => (800, 20000, 4000),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Plan {
    pub kbps: u32,
    pub fps: u8,
    pub scale_percent: u8,
}

/// The picture settings (frames per second, scale in percent) for a bitrate. Different per mode.
pub fn ladder(mode: QualityMode, kbps: u32) -> (u8, u8) {
    match mode {
        QualityMode::Smooth => {
            if kbps >= 4000 {
                (60, 100)
            } else if kbps >= 2500 {
                (60, 75)
            } else if kbps >= 1200 {
                (60, 50)
            } else {
                (30, 50)
            }
        }
        QualityMode::Balanced => {
            if kbps >= 5000 {
                (60, 100)
            } else if kbps >= 2500 {
                (30, 100)
            } else if kbps >= 1200 {
                (30, 75)
            } else if kbps >= 600 {
                (30, 50)
            } else {
                (15, 50)
            }
        }
        QualityMode::Sharp => {
            if kbps >= 8000 {
                (60, 100)
            } else if kbps >= 3000 {
                (30, 100)
            } else if kbps >= 1500 {
                (20, 100)
            } else {
                (15, 100)
            }
        }
    }
}

#[derive(Debug, Clone)]
pub struct BitrateController {
    mode: QualityMode,
    kbps: u32,
    good_streak: u32,
    last_decrease_s: Option<u64>,
    best_rtt_ms: u32,
}

impl BitrateController {
    pub fn new(mode: QualityMode) -> BitrateController {
        let (_, _, start) = mode.bounds();
        BitrateController { mode, kbps: start, good_streak: 0, last_decrease_s: None, best_rtt_ms: 0 }
    }

    pub fn plan(&self) -> Plan {
        let (fps, scale_percent) = ladder(self.mode, self.kbps);
        Plan { kbps: self.kbps, fps, scale_percent }
    }

    /// One report per second: `loss_permille` of frames lost, `rtt_ms` round-trip time (0 = unknown).
    pub fn report(&mut self, now_s: u64, loss_permille: u16, rtt_ms: u32) -> Plan {
        let (floor, ceiling, _) = self.mode.bounds();
        if rtt_ms > 0 && (self.best_rtt_ms == 0 || rtt_ms < self.best_rtt_ms) {
            self.best_rtt_ms = rtt_ms;
        }
        let delay_building =
            self.best_rtt_ms > 0 && rtt_ms > self.best_rtt_ms.saturating_mul(2).saturating_add(20);
        let cooled_down = match self.last_decrease_s {
            None => true,
            Some(t) => now_s.saturating_sub(t) >= COOLDOWN_SECS,
        };
        if loss_permille >= 50 || (delay_building && loss_permille >= 10) {
            if cooled_down {
                self.kbps -= self.kbps / 4;
                self.last_decrease_s = Some(now_s);
            }
            self.good_streak = 0;
        } else if loss_permille >= 20 || delay_building {
            if cooled_down {
                self.kbps -= self.kbps / 10;
                self.last_decrease_s = Some(now_s);
            }
            self.good_streak = 0;
        } else if loss_permille < 10 {
            self.good_streak += 1;
            if self.good_streak >= GOOD_SECONDS_BEFORE_INCREASE {
                self.kbps = self.kbps.saturating_add((self.kbps / 10).max(100));
                self.good_streak = 0;
            }
        } else {
            self.good_streak = 0;
        }
        self.kbps = self.kbps.clamp(floor, ceiling);
        self.plan()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_starts_at_the_mode_default() {
        let c = BitrateController::new(QualityMode::Balanced);
        assert_eq!(c.plan(), Plan { kbps: 3000, fps: 30, scale_percent: 100 });
        let s = BitrateController::new(QualityMode::Smooth);
        assert_eq!(s.plan(), Plan { kbps: 2000, fps: 60, scale_percent: 50 });
        let k = BitrateController::new(QualityMode::Sharp);
        assert_eq!(k.plan(), Plan { kbps: 4000, fps: 30, scale_percent: 100 });
    }

    #[test]
    fn it_goes_down_fast_and_waits_two_seconds_between_cuts() {
        let mut c = BitrateController::new(QualityMode::Balanced);
        assert_eq!(c.report(1, 60, 20).kbps, 2250);
        // inside the cool-down nothing changes
        assert_eq!(c.report(2, 60, 20).kbps, 2250);
        assert_eq!(c.report(3, 60, 20).kbps, 1688);
        // medium loss: a tenth
        assert_eq!(c.report(5, 25, 20).kbps, 1520);
    }

    #[test]
    fn it_goes_up_slowly_after_five_good_seconds() {
        let mut c = BitrateController::new(QualityMode::Balanced);
        for s in 1..=4u64 {
            assert_eq!(c.report(s, 0, 20).kbps, 3000);
        }
        assert_eq!(c.report(5, 0, 20).kbps, 3300);
        for s in 6..=9u64 {
            assert_eq!(c.report(s, 5, 20).kbps, 3300);
        }
        assert_eq!(c.report(10, 5, 20).kbps, 3630);
    }

    #[test]
    fn loss_between_one_and_two_percent_holds_the_plan_and_resets_the_streak() {
        let mut c = BitrateController::new(QualityMode::Balanced);
        for s in 1..=4u64 {
            c.report(s, 0, 20);
        }
        assert_eq!(c.report(5, 15, 20).kbps, 3000);
        // the streak started again
        for s in 6..=9u64 {
            assert_eq!(c.report(s, 0, 20).kbps, 3000);
        }
        assert_eq!(c.report(10, 0, 20).kbps, 3300);
    }

    #[test]
    fn growing_delay_cuts_the_plan() {
        let mut c = BitrateController::new(QualityMode::Balanced);
        c.report(1, 0, 20);
        // 20 ms is the best round trip; 61 ms is more than 2 x 20 + 20
        assert_eq!(c.report(2, 0, 61).kbps, 2700);
        // delay and some loss together: a quarter
        assert_eq!(c.report(4, 12, 90).kbps, 2025);
    }

    #[test]
    fn the_plan_stays_between_floor_and_ceiling() {
        let mut c = BitrateController::new(QualityMode::Smooth);
        let mut now = 0u64;
        for _ in 0..40 {
            now += 3;
            c.report(now, 200, 50);
        }
        assert_eq!(c.plan().kbps, 400);
        assert_eq!(c.plan().fps, 30);
        let mut up = BitrateController::new(QualityMode::Smooth);
        for s in 1..=400u64 {
            up.report(s, 0, 20);
        }
        assert_eq!(up.plan(), Plan { kbps: 6000, fps: 60, scale_percent: 100 });
    }

    #[test]
    fn modes_give_up_different_things_first() {
        assert_eq!(ladder(QualityMode::Smooth, 1500), (60, 50));
        assert_eq!(ladder(QualityMode::Sharp, 1500), (20, 100));
        assert_eq!(ladder(QualityMode::Balanced, 1500), (30, 75));
        assert_eq!(ladder(QualityMode::Balanced, 500), (15, 50));
    }
}
