// Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
//! A per-game key map: turns the computer's keys and mouse movement into touch actions for the
//! phone (G57). Pure logic: it makes a list of touch actions; a platform control path performs them.
//!
//! * `KeyTap` and `ButtonTap`: pressing a key or mouse button touches one point of the screen.
//! * `Joystick`: four movement keys drive one touch around a centre (diagonals are scaled by
//!   0.707 so that they are not faster than straight lines).
//! * `MouseLook`: mouse movement drags one touch inside an area; when the finger would leave the
//!   area it is lifted and put back in the middle; after 150 ms without movement it is lifted.
//! * Each binding uses its own touch id (its position in the list), so touches never mix.
//! * We map input only. There is no aim assist, no recoil control and no macro that plays for the
//!   user (docs/v3/27 "Fair play").

use crate::event::InputEvent;
use std::collections::{BTreeMap, BTreeSet};

pub const MAX_BINDINGS: usize = 64;
pub const LOOK_IDLE_MS: u64 = 150;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Point {
    pub x: u16,
    pub y: u16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rect {
    pub x: u16,
    pub y: u16,
    pub width: u16,
    pub height: u16,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Binding {
    KeyTap { key: u16, at: Point },
    ButtonTap { button: u8, at: Point },
    Joystick { up: u16, down: u16, left: u16, right: u16, center: Point, radius: u16 },
    MouseLook { area: Rect, sensitivity_permille: u16, invert_y: bool },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct KeyMap {
    pub name: String,
    /// The phone screen size in pixels that the points refer to.
    pub width: u16,
    pub height: u16,
    pub bindings: Vec<Binding>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyMapError {
    BadName,
    BadScreen,
    NoBindings,
    TooManyBindings,
    OutOfScreen,
    BadKey,
    BadButton,
    BadRadius,
    BadArea,
    BadSensitivity,
    DuplicateKey(u16),
    DuplicateButton(u8),
    DuplicateLook,
}

fn claim_key(keys: &mut BTreeSet<u16>, key: u16) -> Result<(), KeyMapError> {
    if !(4u16..=231u16).contains(&key) {
        return Err(KeyMapError::BadKey);
    }
    if !keys.insert(key) {
        return Err(KeyMapError::DuplicateKey(key));
    }
    Ok(())
}

impl KeyMap {
    fn check_point(&self, p: Point) -> Result<(), KeyMapError> {
        if p.x >= self.width || p.y >= self.height {
            Err(KeyMapError::OutOfScreen)
        } else {
            Ok(())
        }
    }

    pub fn validate(&self) -> Result<(), KeyMapError> {
        let letters = self.name.chars().count();
        if letters == 0 || letters > 40 || self.name.chars().any(|c| c.is_control()) {
            return Err(KeyMapError::BadName);
        }
        if self.width < 100 || self.width > 10_000 || self.height < 100 || self.height > 10_000 {
            return Err(KeyMapError::BadScreen);
        }
        if self.bindings.is_empty() {
            return Err(KeyMapError::NoBindings);
        }
        if self.bindings.len() > MAX_BINDINGS {
            return Err(KeyMapError::TooManyBindings);
        }
        let mut keys: BTreeSet<u16> = BTreeSet::new();
        let mut buttons: BTreeSet<u8> = BTreeSet::new();
        let mut looks = 0u32;
        for binding in &self.bindings {
            match binding {
                Binding::KeyTap { key, at } => {
                    self.check_point(*at)?;
                    claim_key(&mut keys, *key)?;
                }
                Binding::ButtonTap { button, at } => {
                    self.check_point(*at)?;
                    if !(1u8..=5u8).contains(button) {
                        return Err(KeyMapError::BadButton);
                    }
                    if !buttons.insert(*button) {
                        return Err(KeyMapError::DuplicateButton(*button));
                    }
                }
                Binding::Joystick { up, down, left, right, center, radius } => {
                    self.check_point(*center)?;
                    let max = self.width.min(self.height) / 2;
                    if *radius < 5 || *radius > max {
                        return Err(KeyMapError::BadRadius);
                    }
                    let r = u32::from(*radius);
                    if u32::from(center.x) < r
                        || u32::from(center.y) < r
                        || u32::from(center.x) + r >= u32::from(self.width)
                        || u32::from(center.y) + r >= u32::from(self.height)
                    {
                        return Err(KeyMapError::OutOfScreen);
                    }
                    for key in [up, down, left, right] {
                        claim_key(&mut keys, *key)?;
                    }
                }
                Binding::MouseLook { area, sensitivity_permille, .. } => {
                    looks += 1;
                    if looks > 1 {
                        return Err(KeyMapError::DuplicateLook);
                    }
                    if area.width < 20
                        || area.height < 20
                        || u32::from(area.x) + u32::from(area.width) > u32::from(self.width)
                        || u32::from(area.y) + u32::from(area.height) > u32::from(self.height)
                    {
                        return Err(KeyMapError::BadArea);
                    }
                    if *sensitivity_permille < 10 || *sensitivity_permille > 5000 {
                        return Err(KeyMapError::BadSensitivity);
                    }
                }
            }
        }
        Ok(())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TouchAction {
    Down { id: u8, x: u16, y: u16 },
    Move { id: u8, x: u16, y: u16 },
    Up { id: u8 },
}

pub struct Translator {
    map: KeyMap,
    keys_down: BTreeSet<u16>,
    active: BTreeMap<u8, (u16, u16)>,
    look_offset: (i32, i32),
    last_look_ms: u64,
}

impl Translator {
    pub fn new(map: KeyMap) -> Result<Translator, KeyMapError> {
        map.validate()?;
        Ok(Translator {
            map,
            keys_down: BTreeSet::new(),
            active: BTreeMap::new(),
            look_offset: (0, 0),
            last_look_ms: 0,
        })
    }

    pub fn active_touches(&self) -> usize {
        self.active.len()
    }

    fn clamp(&self, x: i32, y: i32) -> (u16, u16) {
        let max_x = i32::from(self.map.width) - 1;
        let max_y = i32::from(self.map.height) - 1;
        (x.clamp(0, max_x) as u16, y.clamp(0, max_y) as u16)
    }

    fn tap(&mut self, id: u8, at: Point, down: bool, out: &mut Vec<TouchAction>) {
        if down {
            if !self.active.contains_key(&id) {
                self.active.insert(id, (at.x, at.y));
                out.push(TouchAction::Down { id, x: at.x, y: at.y });
            }
        } else if self.active.remove(&id).is_some() {
            out.push(TouchAction::Up { id });
        }
    }

    fn joystick(
        &mut self,
        id: u8,
        keys: [u16; 4],
        center: Point,
        radius: u16,
        out: &mut Vec<TouchAction>,
    ) {
        let [up, down, left, right] = keys;
        let dx = i32::from(self.keys_down.contains(&right)) - i32::from(self.keys_down.contains(&left));
        let dy = i32::from(self.keys_down.contains(&down)) - i32::from(self.keys_down.contains(&up));
        if dx == 0 && dy == 0 {
            if self.active.remove(&id).is_some() {
                out.push(TouchAction::Up { id });
            }
            return;
        }
        let scale: i32 = if dx != 0 && dy != 0 { 707 } else { 1000 };
        let r = i32::from(radius);
        let (x, y) = self.clamp(
            i32::from(center.x) + dx * r * scale / 1000,
            i32::from(center.y) + dy * r * scale / 1000,
        );
        if !self.active.contains_key(&id) {
            out.push(TouchAction::Down { id, x: center.x, y: center.y });
        }
        if self.active.get(&id) != Some(&(x, y)) {
            out.push(TouchAction::Move { id, x, y });
        }
        self.active.insert(id, (x, y));
    }

    fn look(
        &mut self,
        id: u8,
        area: Rect,
        sensitivity: u16,
        invert_y: bool,
        delta: (i32, i32),
        now_ms: u64,
        out: &mut Vec<TouchAction>,
    ) {
        let cx = i32::from(area.x) + i32::from(area.width) / 2;
        let cy = i32::from(area.y) + i32::from(area.height) / 2;
        let center = (cx as u16, cy as u16);
        if !self.active.contains_key(&id) {
            self.look_offset = (0, 0);
            self.active.insert(id, center);
            out.push(TouchAction::Down { id, x: center.0, y: center.1 });
        }
        self.last_look_ms = now_ms;
        let s = i32::from(sensitivity);
        let sign_y = if invert_y { -1 } else { 1 };
        let nx = self.look_offset.0 + delta.0 * s / 1000;
        let ny = self.look_offset.1 + sign_y * delta.1 * s / 1000;
        let half_w = i32::from(area.width) / 2 - 2;
        let half_h = i32::from(area.height) / 2 - 2;
        if nx.abs() > half_w || ny.abs() > half_h {
            // the finger would leave the area: lift it and put it back in the middle
            out.push(TouchAction::Up { id });
            out.push(TouchAction::Down { id, x: center.0, y: center.1 });
            self.look_offset = (0, 0);
            self.active.insert(id, center);
            return;
        }
        self.look_offset = (nx, ny);
        let pos = ((cx + nx) as u16, (cy + ny) as u16);
        if self.active.get(&id) != Some(&pos) {
            out.push(TouchAction::Move { id, x: pos.0, y: pos.1 });
        }
        self.active.insert(id, pos);
    }

    /// Feeds one input event (already validated) and returns the touch actions it causes.
    pub fn feed(&mut self, now_ms: u64, event: &InputEvent) -> Vec<TouchAction> {
        let mut out: Vec<TouchAction> = Vec::new();
        let bindings = std::mem::take(&mut self.map.bindings);
        match event {
            InputEvent::Key { code, down } => {
                if *down {
                    self.keys_down.insert(*code);
                } else {
                    self.keys_down.remove(code);
                }
                for (i, binding) in bindings.iter().enumerate() {
                    let id = i as u8;
                    match binding {
                        Binding::KeyTap { key, at } if key == code => {
                            self.tap(id, *at, *down, &mut out);
                        }
                        Binding::Joystick { up, down: key_down, left, right, center, radius }
                            if [*up, *key_down, *left, *right].contains(code) =>
                        {
                            self.joystick(id, [*up, *key_down, *left, *right], *center, *radius, &mut out);
                        }
                        _ => {}
                    }
                }
            }
            InputEvent::Button { button, down } => {
                for (i, binding) in bindings.iter().enumerate() {
                    if let Binding::ButtonTap { button: b, at } = binding {
                        if b == button {
                            self.tap(i as u8, *at, *down, &mut out);
                        }
                    }
                }
            }
            InputEvent::PointerMove { dx, dy } => {
                for (i, binding) in bindings.iter().enumerate() {
                    if let Binding::MouseLook { area, sensitivity_permille, invert_y } = binding {
                        self.look(
                            i as u8,
                            *area,
                            *sensitivity_permille,
                            *invert_y,
                            (i32::from(*dx), i32::from(*dy)),
                            now_ms,
                            &mut out,
                        );
                    }
                }
            }
            InputEvent::PointerAbs { .. } | InputEvent::Wheel { .. } | InputEvent::Text { .. } => {}
        }
        self.map.bindings = bindings;
        out
    }

    /// Call regularly (for example every 50 ms): lifts the mouse-look touch after a pause.
    pub fn poll(&mut self, now_ms: u64) -> Vec<TouchAction> {
        let mut out: Vec<TouchAction> = Vec::new();
        let look_id = self
            .map
            .bindings
            .iter()
            .position(|b| matches!(b, Binding::MouseLook { .. }))
            .map(|i| i as u8);
        if let Some(id) = look_id {
            if self.active.contains_key(&id) && now_ms.saturating_sub(self.last_look_ms) >= LOOK_IDLE_MS {
                self.active.remove(&id);
                self.look_offset = (0, 0);
                out.push(TouchAction::Up { id });
            }
        }
        out
    }

    /// When the session stops or the mode is switched off: lift every touch and forget all keys.
    pub fn release_all(&mut self) -> Vec<TouchAction> {
        let ids: Vec<u8> = self.active.keys().copied().collect();
        self.active.clear();
        self.keys_down.clear();
        self.look_offset = (0, 0);
        ids.into_iter().map(|id| TouchAction::Up { id }).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const W: u16 = 26;
    const A: u16 = 4;
    const S: u16 = 22;
    const D: u16 = 7;
    const SPACE: u16 = 44;

    fn sample() -> KeyMap {
        KeyMap {
            name: "Test shooter".to_string(),
            width: 2400,
            height: 1080,
            bindings: vec![
                Binding::Joystick { up: W, down: S, left: A, right: D, center: Point { x: 300, y: 800 }, radius: 120 },
                Binding::KeyTap { key: SPACE, at: Point { x: 2200, y: 900 } },
                Binding::ButtonTap { button: 1, at: Point { x: 2100, y: 700 } },
                Binding::MouseLook {
                    area: Rect { x: 1200, y: 100, width: 1100, height: 800 },
                    sensitivity_permille: 1000,
                    invert_y: false,
                },
            ],
        }
    }

    fn key(code: u16, down: bool) -> InputEvent {
        InputEvent::Key { code, down }
    }

    #[test]
    fn a_good_map_is_accepted_and_bad_ones_are_refused() {
        assert_eq!(sample().validate(), Ok(()));
        let with = |f: &dyn Fn(&mut KeyMap)| {
            let mut m = sample();
            f(&mut m);
            m.validate()
        };
        assert_eq!(with(&|m| m.name = String::new()), Err(KeyMapError::BadName));
        assert_eq!(with(&|m| m.name = "a\nb".to_string()), Err(KeyMapError::BadName));
        assert_eq!(with(&|m| m.width = 50), Err(KeyMapError::BadScreen));
        assert_eq!(with(&|m| m.bindings.clear()), Err(KeyMapError::NoBindings));
        assert_eq!(
            with(&|m| m.bindings.push(Binding::KeyTap { key: SPACE, at: Point { x: 10, y: 10 } })),
            Err(KeyMapError::DuplicateKey(SPACE))
        );
        assert_eq!(
            with(&|m| m.bindings.push(Binding::KeyTap { key: 3, at: Point { x: 10, y: 10 } })),
            Err(KeyMapError::BadKey)
        );
        assert_eq!(
            with(&|m| m.bindings.push(Binding::KeyTap { key: 50, at: Point { x: 2400, y: 10 } })),
            Err(KeyMapError::OutOfScreen)
        );
        assert_eq!(
            with(&|m| m.bindings.push(Binding::ButtonTap { button: 1, at: Point { x: 10, y: 10 } })),
            Err(KeyMapError::DuplicateButton(1))
        );
        assert_eq!(
            with(&|m| m.bindings.push(Binding::ButtonTap { button: 9, at: Point { x: 10, y: 10 } })),
            Err(KeyMapError::BadButton)
        );
        assert_eq!(
            with(&|m| m.bindings.push(Binding::MouseLook {
                area: Rect { x: 0, y: 0, width: 100, height: 100 },
                sensitivity_permille: 1000,
                invert_y: false
            })),
            Err(KeyMapError::DuplicateLook)
        );
    }

    #[test]
    fn joystick_radius_area_and_sensitivity_are_checked() {
        let joystick = |radius: u16, cx: u16| {
            let mut m = sample();
            m.bindings[0] = Binding::Joystick {
                up: W, down: S, left: A, right: D, center: Point { x: cx, y: 800 }, radius,
            };
            m.validate()
        };
        assert_eq!(joystick(4, 300), Err(KeyMapError::BadRadius));
        assert_eq!(joystick(541, 600), Err(KeyMapError::BadRadius));
        assert_eq!(joystick(120, 100), Err(KeyMapError::OutOfScreen));
        assert_eq!(joystick(120, 2300), Err(KeyMapError::OutOfScreen));
        assert_eq!(joystick(120, 300), Ok(()));

        let look = |area: Rect, sens: u16| {
            let mut m = sample();
            m.bindings[3] = Binding::MouseLook { area, sensitivity_permille: sens, invert_y: false };
            m.validate()
        };
        let good = Rect { x: 1200, y: 100, width: 1100, height: 800 };
        assert_eq!(look(good, 5), Err(KeyMapError::BadSensitivity));
        assert_eq!(look(good, 5001), Err(KeyMapError::BadSensitivity));
        assert_eq!(look(Rect { width: 19, ..good }, 1000), Err(KeyMapError::BadArea));
        assert_eq!(look(Rect { x: 1500, ..good }, 1000), Err(KeyMapError::BadArea));
        assert_eq!(look(good, 1000), Ok(()));
    }

    #[test]
    fn too_many_bindings_are_refused() {
        let mut m = sample();
        m.bindings = (0..65u16)
            .map(|i| Binding::KeyTap { key: 4 + i, at: Point { x: 10, y: 10 } })
            .collect();
        assert_eq!(m.validate(), Err(KeyMapError::TooManyBindings));
    }

    #[test]
    fn movement_keys_drive_one_touch_around_the_centre() {
        let mut t = Translator::new(sample()).unwrap();
        assert_eq!(
            t.feed(0, &key(W, true)),
            vec![TouchAction::Down { id: 0, x: 300, y: 800 }, TouchAction::Move { id: 0, x: 300, y: 680 }]
        );
        assert_eq!(t.feed(1, &key(W, true)), vec![]);
        assert_eq!(t.feed(2, &key(D, true)), vec![TouchAction::Move { id: 0, x: 384, y: 716 }]);
        assert_eq!(t.feed(3, &key(D, false)), vec![TouchAction::Move { id: 0, x: 300, y: 680 }]);
        assert_eq!(t.feed(4, &key(W, false)), vec![TouchAction::Up { id: 0 }]);
        assert_eq!(t.active_touches(), 0);
        assert_eq!(
            t.feed(5, &key(S, true)),
            vec![TouchAction::Down { id: 0, x: 300, y: 800 }, TouchAction::Move { id: 0, x: 300, y: 920 }]
        );
        // opposite keys cancel
        assert_eq!(t.feed(6, &key(W, true)), vec![TouchAction::Up { id: 0 }]);
    }

    #[test]
    fn taps_follow_the_key_and_the_button() {
        let mut t = Translator::new(sample()).unwrap();
        assert_eq!(t.feed(0, &key(SPACE, true)), vec![TouchAction::Down { id: 1, x: 2200, y: 900 }]);
        assert_eq!(t.feed(1, &key(SPACE, true)), vec![]);
        assert_eq!(t.feed(2, &key(SPACE, false)), vec![TouchAction::Up { id: 1 }]);
        assert_eq!(t.feed(3, &key(SPACE, false)), vec![]);
        let press = InputEvent::Button { button: 1, down: true };
        let lift = InputEvent::Button { button: 1, down: false };
        assert_eq!(t.feed(4, &press), vec![TouchAction::Down { id: 2, x: 2100, y: 700 }]);
        assert_eq!(t.feed(5, &lift), vec![TouchAction::Up { id: 2 }]);
        assert_eq!(t.feed(6, &InputEvent::Button { button: 2, down: true }), vec![]);
        assert_eq!(t.feed(7, &key(99, true)), vec![]);
    }

    #[test]
    fn mouse_look_moves_recentres_and_lifts_after_a_pause() {
        let mut t = Translator::new(sample()).unwrap();
        let mv = |dx: i16, dy: i16| InputEvent::PointerMove { dx, dy };
        assert_eq!(
            t.feed(1000, &mv(10, -5)),
            vec![TouchAction::Down { id: 3, x: 1750, y: 500 }, TouchAction::Move { id: 3, x: 1760, y: 495 }]
        );
        assert_eq!(t.feed(1010, &mv(20, 0)), vec![TouchAction::Move { id: 3, x: 1780, y: 495 }]);
        // a very long move: lift and put back in the middle
        assert_eq!(
            t.feed(1020, &mv(600, 0)),
            vec![TouchAction::Up { id: 3 }, TouchAction::Down { id: 3, x: 1750, y: 500 }]
        );
        assert_eq!(t.poll(1100), vec![]);
        assert_eq!(t.poll(1170), vec![TouchAction::Up { id: 3 }]);
        assert_eq!(t.active_touches(), 0);
        assert_eq!(t.poll(1300), vec![]);
    }

    #[test]
    fn inverted_y_and_low_sensitivity() {
        let mut m = sample();
        m.bindings[3] = Binding::MouseLook {
            area: Rect { x: 1200, y: 100, width: 1100, height: 800 },
            sensitivity_permille: 500,
            invert_y: true,
        };
        let mut t = Translator::new(m).unwrap();
        assert_eq!(
            t.feed(0, &InputEvent::PointerMove { dx: 20, dy: 10 }),
            vec![TouchAction::Down { id: 3, x: 1750, y: 500 }, TouchAction::Move { id: 3, x: 1760, y: 495 }]
        );
    }

    #[test]
    fn release_all_lifts_every_touch_and_forgets_the_keys() {
        let mut t = Translator::new(sample()).unwrap();
        t.feed(0, &key(W, true));
        t.feed(1, &key(SPACE, true));
        t.feed(2, &InputEvent::PointerMove { dx: 1, dy: 1 });
        assert_eq!(t.active_touches(), 3);
        assert_eq!(
            t.release_all(),
            vec![TouchAction::Up { id: 0 }, TouchAction::Up { id: 1 }, TouchAction::Up { id: 3 }]
        );
        assert_eq!(t.active_touches(), 0);
        // a late key-up after the release does nothing
        assert_eq!(t.feed(3, &key(W, false)), vec![]);
        assert!(t.release_all().is_empty());
    }

    #[test]
    fn other_events_and_bad_maps() {
        let mut t = Translator::new(sample()).unwrap();
        assert_eq!(t.feed(0, &InputEvent::PointerAbs { x: 1, y: 1 }), vec![]);
        assert_eq!(t.feed(0, &InputEvent::Wheel { dx: 0, dy: 1 }), vec![]);
        assert_eq!(t.feed(0, &InputEvent::Text { text: "a".to_string() }), vec![]);
        let mut bad = sample();
        bad.bindings.clear();
        assert!(Translator::new(bad).is_err());
    }
}
