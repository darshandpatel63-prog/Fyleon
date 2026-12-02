# Camera, microphone, speaker, cast and recording (F20-F23)

Every media feature is its own capability (file 06), shows a **visible indicator on the source device** while active, and can be stopped there at any time. None of them can run silently.

## Remote camera (F22)

| Item | Plan |
|---|---|
| Use case | Computer asks the phone to take a photo or video; the file is saved on the computer |
| Controls | Front/back, zoom, flash, resolution, burst, video |
| Consent | "Ask each time" by default. Trusted peers may be allowed per capability |
| Indicator | Persistent notification and on-screen dot on the phone; a clear banner on the viewer |
| Live preview | Optional, adaptive quality |
| Storage | Saved on the requester by default; the source keeps nothing unless the owner asks |

## Phone as webcam and microphone (F23)

| Target OS | Mechanism | Status |
|---|---|---|
| Windows | System virtual-camera API on current Windows 11 builds; virtual audio device for the microphone | OS-limited, driver/signing work; *unverified details* |
| macOS | Camera extension and audio server plug-in | OS-limited, signing and notarization |
| Linux | PipeWire virtual source; v4l2loopback needs a kernel module | OS-limited |
| Other | Not available | N |

Calls: the phone microphone can feed a laptop call, with echo cancellation, a mute button on both devices, and an indicator on the phone.

## Speaker (F21)

One device plays another's sound.

| Direction | Capture on the sender | Notes |
|---|---|---|
| PC to phone/tablet/TV | System loopback capture | Works without drivers on Windows and Linux; macOS needs a permission |
| Phone to PC | Android playback capture, only for apps that allow it | Some apps block capture; document |
| Any to any | Choose one or many sinks | Multi-room sync with clock alignment and a jitter buffer |
| Latency modes | Music (more buffer, in sync across devices), Video (low delay, lip-sync), Call (lowest) |

DRM-protected audio/video may be silent or black by design; the UI says so.

## Cast and mirror ("Miracast", F20)

| Layer | Plan |
|---|---|
| Baseline | **RemoteLinkDesk Cast**: our own encrypted protocol between any two supported devices, in any direction (phone to TV, laptop to tablet, tablet to laptop, etc.) |
| Standards interop | Miracast / Wi-Fi Display, Google Cast and AirPlay are **optional later items**. Phones usually cannot act as a standard Miracast receiver and apps usually cannot implement it without system privileges, so interop means "open the system cast UI where the OS has one" |
| Options | Mirror whole screen, one window/app, extend screen, audio only, with or without input back-channel |
| Quality | Same adaptive modes as sessions (file 13) |

## Screen recording (F23)

- Controller-side recording of a session, or host-side recording of its own screen.
- Needs the separate **record** capability and an indicator on the recorded device.
- Saved locally as standard video with optional system audio and microphone.
- Recording while the phone is the microphone for a call is supported ("call plus screen record").
- No recording is stored anywhere else; none is uploaded.

## Background operation (F23, F29)

| OS | How it keeps running |
|---|---|
| Android | Foreground service with the correct service type and a visible notification; battery-optimization exemption **requested politely, never forced**; Android 14+ service-type rules apply |
| Windows | Service for the host, user-session agent for the UI; autostart choice; tray icon |
| macOS | Launch agent; permission prompts explained |
| Linux | systemd user service |
| iOS | Tight limits: camera/microphone stop in the background except through approved audio/VoIP modes; document and design around it |

The persistent status indicator is **mandatory** (no stealth, `BLUEPRINT.md` section 20).

## Acceptance

- Camera, microphone, speaker, cast and record each: start/stop on both devices, indicator always visible on the source, revoked capability stops the stream within about one second.
- Audio and video stay within about 40 ms of each other in Video latency mode (design target).
