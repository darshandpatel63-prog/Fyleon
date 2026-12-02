# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the stream framing in shared/networking (framing.rs).

Frame = length u16 big endian | payload, payload 1 to 65535 bytes. A zero length is an error and
kills the reader. The reader keeps less than one frame of data after each call.
"""
import struct

MAX_FRAME_PAYLOAD = 65535


class FrameError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def encode_frame(payload):
    if len(payload) == 0:
        raise FrameError("Empty")
    if len(payload) > MAX_FRAME_PAYLOAD:
        raise FrameError("TooLarge")
    return struct.pack(">H", len(payload)) + payload


class FrameReader:
    def __init__(self):
        self.buf = b""
        self.broken = False

    def push(self, data):
        if self.broken:
            raise FrameError("Broken")
        self.buf += data
        frames = []
        pos = 0
        while True:
            if len(self.buf) - pos < 2:
                break
            (length,) = struct.unpack(">H", self.buf[pos:pos + 2])
            if length == 0:
                self.broken = True
                self.buf = b""
                raise FrameError("Empty")
            if len(self.buf) - pos - 2 < length:
                break
            frames.append(self.buf[pos + 2:pos + 2 + length])
            pos += 2 + length
        self.buf = self.buf[pos:]
        return frames
