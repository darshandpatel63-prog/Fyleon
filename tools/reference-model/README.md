# Reference model (development tool, not shipped)

Executable specification of the Phase 1 rules in Python. It exists because the
assistant's build environment has no Rust compiler. It lets the rules and the
known-answer vectors used by `shared/protocol` be checked before CI compiles the
Rust crates.

Run (needs only Python 3):

```
cd tools/reference-model
python3 -m unittest -v test_model
```

Run all files: `python3 -m unittest -v test_model test_network_model test_health_model test_transfer_model test_clipboard_model test_premium_model`.

Status on 2026-10-18: **74 tests (20 + 12 + 11 + 9 + 11 + 11), all passing** (run in the assistant environment).
This proves the **rules**, not the Rust code. Python is never part of the product.

`qr_model.py` / `test_qr_model.py` (2026-10-29): model of the pairing QR content (`shared/identity/src/qr.rs`); Base32 comes from Python's standard library, so it is an independent check; 9 tests; the known-answer string is also a constant in the Rust test.

`session_model.py` / `test_session_model.py` (2026-10-29): model of `shared/session` (reconnect planner and session table); 13 tests; the Rust tests use the same numbers.

`discovery_model.py` / `test_discovery_model.py` (2026-10-30): model of private discovery (`discovery_key`, `beacon_tag`, beacon format, matcher, sightings); HKDF is written with Python's hmac module, so the known answers are an independent check of the Rust code; 6 tests.

`test_pair_secret_model.py` (2026-10-30): known answer and rules for protocol message kind 7 (pair secret); `model.py` now accepts kind 7; 3 tests.

`networking_model.py` / `test_networking_model.py` (2026-10-30): model of the stream framing in `shared/networking`; 5 tests.

`input_model.py` / `test_input_model.py` (2026-11-06): model of the input packet format and the token-bucket rate limiter of `shared/input`; the known-answer packet is also a constant in the Rust test; 3 tests.

`media_model.py` / `test_media_model.py` (2026-11-09): model of the video packet format and of the adaptive bitrate controller of `shared/media`; the known-answer packet is also a constant in the Rust test; 10 tests.

`xfer_model.py` / `test_xfer_model.py` (2026-11-18): model of the file transfer session of `shared/xfer` (wire messages and the sender and receiver state machines, built on `transfer_model.py`); the known-answer messages are also constants in the Rust unit test; 40 tests. A test run with eight deliberate bugs put into the model showed that every one of them makes a test fail.

`clipsync_model.py` / `test_clipsync_model.py` (2026-11-18): model of the clipboard session of `shared/clipsync` (wire messages and the per-peer session, built on `clipboard_model.py`); the known-answer messages are also constants in the Rust unit test; 27 tests. A test run with eleven deliberate bugs put into the model showed that every one of them makes a test fail.
