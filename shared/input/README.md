# shared/input (rld-input)

The pure logic behind "the computer's mouse and keyboard also work on the phone, and can play phone games" (G56, G57, `docs/v3/27`). No I/O, no clock of its own, no unsafe code, no libraries.

* `event.rs`: input events (key, relative and absolute pointer, button, wheel, text), strict validation, wire format (a packet holds 1 to 64 events; USB key usages 4 to 231; buttons 1 to 5; text up to 64 bytes without control characters). Python model: `tools/reference-model/input_model.py`.
* `guard.rs`: a token-bucket rate limit (default: burst 200, 1000 events per second) and a tracker that releases every held key and button when the session stops.
* `keymap.rs`: a per-game key map (tap, mouse-button tap, virtual joystick from four keys with 0.707 diagonals, mouse look with recentring and a 150 ms idle lift) validated strictly, and a `Translator` that turns events into touch actions (`Down`, `Move`, `Up`).

Not here: capturing the computer's keyboard, performing touches on the phone (the control path of decision D-38), deciding who may send input (permissions and the `Input` grant), the key-map editor screen. We map input only: no aim assist, no recoil control, no macros that play for the user.

Status (2026-11-06): **Built-untested** until the next `ci-check` (17 Rust tests, 3 Python tests).
