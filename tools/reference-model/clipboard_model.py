# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the clipboard manager rules (docs/v2/09, docs/v3/05 Round 4 matrix).

Mirrors shared/clipboard. Development tool only, never shipped.
"""
MIN_TTL = 300
SENSITIVE_TTL = 60
MAX_SYNC = {"Text": 1024 * 1024, "RichText": 1024 * 1024, "Image": 8 * 1024 * 1024, "FileList": 64 * 1024}


class ClipError(Exception):
    def __init__(self, kind):
        super().__init__(kind)
        self.kind = kind


def effective_ttl(requested, plan_max):
    return max(min(requested, plan_max), MIN_TTL)


class Clipboard:
    def __init__(self, max_items, max_pins, plan_max_ttl, requested_ttl):
        self.max_items, self.max_pins = max_items, max_pins
        self.ttl = effective_ttl(requested_ttl, plan_max_ttl)
        self.items, self.next_id = [], 1

    def _item_ttl(self, item):
        return min(self.ttl, SENSITIVE_TTL) if item["sensitive"] else self.ttl

    def _expired(self, item, now):
        return (not item["pinned"]) and now >= item["created"] + self._item_ttl(item)

    def copy(self, kind, data, sensitive, origin, now):
        if self.items:
            top = self.items[-1]
            if top["kind"] == kind and top["data"] == data and top["sensitive"] == sensitive and top["origin"] == origin:
                top["created"] = now
                return top["id"]
        item = {"id": self.next_id, "kind": kind, "data": data, "sensitive": sensitive,
                "origin": origin, "created": now, "pinned": False}
        self.next_id += 1
        self.items.append(item)
        if self.max_items is not None:
            while sum(1 for i in self.items if not i["pinned"]) > self.max_items:
                for idx, i in enumerate(self.items):
                    if not i["pinned"]:
                        del self.items[idx]
                        break
        return item["id"]

    def history(self, now):
        return [i for i in reversed(self.items) if not self._expired(i, now)]

    def current(self, now):
        h = self.history(now)
        return h[0] if h else None

    def expire(self, now):
        self.items = [i for i in self.items if not self._expired(i, now)]

    def pin(self, item_id):
        item = next((i for i in self.items if i["id"] == item_id), None)
        if item is None:
            raise ClipError("Unknown")
        if item["pinned"]:
            return
        if sum(1 for i in self.items if i["pinned"]) >= self.max_pins:
            raise ClipError("PinLimit")
        item["pinned"] = True

    def unpin(self, item_id):
        for i in self.items:
            if i["id"] == item_id:
                i["pinned"] = False

    def remove(self, item_id):
        self.items = [i for i in self.items if i["id"] != item_id]

    def clear_all(self):
        self.items = []

    def wipe_from_peer(self, peer):
        self.items = [i for i in self.items if i["origin"] != peer]

    def preview(self, item_id):
        item = next((i for i in self.items if i["id"] == item_id), None)
        if item is None:
            return None
        if item["sensitive"]:
            return "\u2022\u2022\u2022\u2022\u2022\u2022"
        if item["kind"] in ("Text", "RichText"):
            return item["data"].decode("utf-8", "replace")[:80]
        return f"[{item['kind']}: {len(item['data'])} bytes]"


def decide_send(mode, kind, size, sensitive):
    if mode in ("Off", "ReceiveOnly"):
        return "Blocked:NotAllowed"
    if sensitive:
        return "Blocked:Sensitive"
    if size > MAX_SYNC[kind]:
        return "UseFileTransfer"
    return "Send"


def decide_receive(mode, kind, size):
    if mode in ("Off", "SendOnly"):
        return "Reject:NotAllowed"
    if size > MAX_SYNC[kind]:
        return "Reject:TooLarge"
    return "Accept"


def auto_targets(share_mode, item_kind, size, sensitive, origin, peers):
    if share_mode != "Shared" or origin != "Local":
        return []
    return [p for p, mode in peers if decide_send(mode, item_kind, size, sensitive) == "Send"]
