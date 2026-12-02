# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of shared/media: the video packet header and the adaptive bitrate controller.

packet = kind u8 (1) | frame_id u32 | index u16 | count u16 | flags u8 (bit 0 = key frame) |
         timestamp_ms u32 (all big endian) | payload (1 to 1100 bytes)
"""
import struct

MAX_PAYLOAD = 1100
MAX_PACKETS = 4096
MAX_FRAME = 4 * 1024 * 1024
COOLDOWN = 2
GOOD_BEFORE_INCREASE = 5

BOUNDS = {"smooth": (400, 6000, 2000), "balanced": (500, 12000, 3000), "sharp": (800, 20000, 4000)}


class MediaError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def encode_packet(frame_id, index, count, keyframe, timestamp_ms, payload):
    if count == 0 or count > MAX_PACKETS or index >= count:
        raise MediaError("BadHeader")
    if not payload or len(payload) > MAX_PAYLOAD:
        raise MediaError("BadPayloadSize")
    return bytes([1]) + struct.pack(">IHHBI", frame_id, index, count, 1 if keyframe else 0, timestamp_ms) + payload


def packetize(frame_id, timestamp_ms, keyframe, data, max_payload):
    if not data:
        raise MediaError("Empty")
    if len(data) > MAX_FRAME:
        raise MediaError("TooLarge")
    if max_payload <= 0 or max_payload > MAX_PAYLOAD:
        raise MediaError("BadPayloadSize")
    count = -(-len(data) // max_payload)
    if count > MAX_PACKETS:
        raise MediaError("TooLarge")
    return [encode_packet(frame_id, i, count, keyframe, timestamp_ms, data[i * max_payload:(i + 1) * max_payload])
            for i in range(count)]


def ladder(mode, kbps):
    if mode == "smooth":
        table = [(4000, 60, 100), (2500, 60, 75), (1200, 60, 50)]
        rest = (30, 50)
    elif mode == "balanced":
        table = [(5000, 60, 100), (2500, 30, 100), (1200, 30, 75), (600, 30, 50)]
        rest = (15, 50)
    else:
        table = [(8000, 60, 100), (3000, 30, 100), (1500, 20, 100)]
        rest = (15, 100)
    for need, fps, scale in table:
        if kbps >= need:
            return fps, scale
    return rest


class Controller:
    def __init__(self, mode):
        self.mode = mode
        self.kbps = BOUNDS[mode][2]
        self.good = 0
        self.last_decrease = None
        self.best_rtt = 0

    def plan(self):
        fps, scale = ladder(self.mode, self.kbps)
        return (self.kbps, fps, scale)

    def report(self, now_s, loss_permille, rtt_ms):
        floor, ceiling, _ = BOUNDS[self.mode]
        if rtt_ms > 0 and (self.best_rtt == 0 or rtt_ms < self.best_rtt):
            self.best_rtt = rtt_ms
        delay = self.best_rtt > 0 and rtt_ms > self.best_rtt * 2 + 20
        cooled = self.last_decrease is None or now_s - self.last_decrease >= COOLDOWN
        if loss_permille >= 50 or (delay and loss_permille >= 10):
            if cooled:
                self.kbps -= self.kbps // 4
                self.last_decrease = now_s
            self.good = 0
        elif loss_permille >= 20 or delay:
            if cooled:
                self.kbps -= self.kbps // 10
                self.last_decrease = now_s
            self.good = 0
        elif loss_permille < 10:
            self.good += 1
            if self.good >= GOOD_BEFORE_INCREASE:
                self.kbps += max(self.kbps // 10, 100)
                self.good = 0
        else:
            self.good = 0
        self.kbps = max(floor, min(ceiling, self.kbps))
        return self.plan()
