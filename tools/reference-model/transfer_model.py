# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the safe file-transfer rules (docs/v2/09, docs/v2/12 T-12..T-14).

Mirrors shared/transfer. Development tool only, never shipped.
"""
MAX_NAME_BYTES = 255
MAX_PATH_BYTES = 1024
MAX_DEPTH = 16
RESERVED = {"CON", "PRN", "AUX", "NUL"} | {f"COM{i}" for i in range(1, 10)} | {f"LPT{i}" for i in range(1, 10)}
FORBIDDEN = set('<>:"|?*/\\')
BIDI = {0x200E, 0x200F} | set(range(0x202A, 0x202F)) | set(range(0x2066, 0x206A))
EXEC_EXT = {"exe", "msi", "bat", "cmd", "com", "scr", "ps1", "vbs", "vbe", "js", "jse", "jar", "apk", "sh",
            "app", "dmg", "pkg", "deb", "rpm", "appimage", "lnk", "reg", "hta", "dll", "msix", "cpl", "wsf"}
ARCHIVE_EXT = {"zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "iso"}


class TransferError(Exception):
    def __init__(self, kind, detail=None):
        super().__init__(kind if detail is None else f"{kind}:{detail}")
        self.kind, self.detail = kind, detail


def _bad_char(c):
    o = ord(c)
    return o < 32 or 127 <= o <= 159 or o in BIDI or c in FORBIDDEN


def sanitize_name(name):
    if name == "":
        raise TransferError("Empty")
    if name in (".", ".."):
        raise TransferError("DotName")
    if "/" in name or "\\" in name:
        raise TransferError("Separator")
    if any(_bad_char(c) for c in name):
        raise TransferError("BadChar")
    if len(name.encode("utf-8")) > MAX_NAME_BYTES:
        raise TransferError("TooLong")
    if name.endswith(".") or name.endswith(" "):
        raise TransferError("TrailingDotOrSpace")
    stem = name.split(".")[0].rstrip(" ").upper()
    if stem in RESERVED:
        raise TransferError("Reserved")
    return name


def sanitize_path(path):
    if path.startswith("/") or path.startswith("\\"):
        raise TransferError("Absolute")
    if len(path.encode("utf-8")) > MAX_PATH_BYTES:
        raise TransferError("PathTooLong")
    parts = path.split("/")
    if len(parts) > MAX_DEPTH:
        raise TransferError("TooDeep")
    return [sanitize_name(p) for p in parts]


def file_risk(name):
    if "." not in name:
        return "Normal"
    ext = name.rsplit(".", 1)[1].lower()
    if ext in EXEC_EXT:
        return "Executable"
    if ext in ARCHIVE_EXT:
        return "Archive"
    return "Normal"


def validate_manifest(entries, max_files, max_total, max_file):
    """entries: list of (components list, size). Raises TransferError."""
    if len(entries) > max_files:
        raise TransferError("TooManyFiles")
    total = 0
    keys = set()
    for idx, (comps, size) in enumerate(entries):
        if size > max_file:
            raise TransferError("FileTooLarge", idx)
        total += size
        if total > max_total:
            raise TransferError("TotalTooLarge")
        key = "/".join(comps).lower()
        if key in keys:
            raise TransferError("DuplicatePath", idx)
        keys.add(key)
    for idx, (comps, _) in enumerate(entries):
        for n in range(1, len(comps)):
            if "/".join(comps[:n]).lower() in keys:
                raise TransferError("PrefixConflict", idx)


def chunk_count(size, chunk_size):
    if chunk_size == 0:
        raise TransferError("BadChunkSize")
    return (size + chunk_size - 1) // chunk_size


class ChunkMap:
    def __init__(self, total):
        self.total, self.bits = total, [False] * total

    def mark(self, i):
        if i >= self.total:
            raise TransferError("OutOfRange")
        newly = not self.bits[i]
        self.bits[i] = True
        return newly

    def missing(self):
        return [i for i, b in enumerate(self.bits) if not b]

    def is_complete(self):
        return all(self.bits)

    def to_bytes(self):
        out = bytearray((self.total + 7) // 8)
        for i, b in enumerate(self.bits):
            if b:
                out[i // 8] |= 1 << (i % 8)
        return bytes(out)

    @staticmethod
    def from_bytes(total, data):
        if len(data) != (total + 7) // 8:
            raise TransferError("BadLength")
        m = ChunkMap(total)
        for i in range(len(data) * 8):
            bit = (data[i // 8] >> (i % 8)) & 1
            if i >= total:
                if bit:
                    raise TransferError("StrayBits")
            elif bit:
                m.bits[i] = True
        return m


def partial_name(name):
    return name + ".rldpart"


def finish(chunkmap, expected_hash, actual_hash):
    if not chunkmap.is_complete():
        raise TransferError("NotComplete")
    if expected_hash != actual_hash:
        raise TransferError("HashMismatch")


def check_ratio(compressed, uncompressed, max_ratio):
    if compressed == 0:
        if uncompressed != 0:
            raise TransferError("RatioTooHigh")
        return
    if uncompressed > compressed * max_ratio:
        raise TransferError("RatioTooHigh")


def check_space(free, needed, reserve=64 * 1024 * 1024):
    if needed + reserve > free:
        raise TransferError("NoSpace")
