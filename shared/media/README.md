# shared/media

Reserved. Camera, microphone, speaker, cast, recording. See docs/v2/10. Status: Planned. No code in documentation-only mode.


## Update 2026-11-09: the pure logic of screen sharing (`rld-media`)

No libraries, no I/O, no unsafe code. `packet.rs` (video packets, strict reading, cutting a frame into packets of at most 1100 bytes), `reassemble.rs` (frames put together under the drop-late rule, key frame request after a loss at most once per second, bounded memory, frame numbers that wrap around) and `rate.rs` (adaptive bitrate, frame rate and resolution plan with three modes: Smooth, Balanced, Sharp). Python model: `tools/reference-model/media_model.py`. Status: **Built-untested** until the next `ci-check` (21 Rust tests, 10 Python tests). Capturing, encoding, decoding and drawing are platform work and **Planned**; the camera, microphone and speaker part of this folder is still **Planned**.
