# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Reference model of the session layer (shared/session: reconnect.rs and table.rs).

Written first, in plain Python, so the Rust tests can use the same numbers.
Pair states are strings: Connected, Away, Paused, Disconnected, Blocked, NeedsReview.
"""

CAP_ORDER = {"ViewScreen": 1, "ViewAudio": 2, "Record": 3, "Pointer": 10, "Keyboard": 11}
MAX_LOG = 1000


class ReconnectPolicy:
    def __init__(self, first=1, cap=300, max_jitter=200):
        self.first, self.cap, self.max_jitter = first, cap, max_jitter

    def delay(self, failures, jitter=0):
        base = min(self.first * (1 << min(failures, 20)), self.cap)
        j = min(jitter, self.max_jitter)
        return base + base * j // 1000


class Planner:
    def __init__(self, policy=None):
        self.policy = policy or ReconnectPolicy()
        self.failures = 0
        self.next_at = 0

    def record_failure(self, now, jitter=0):
        self.next_at = now + self.policy.delay(self.failures, jitter)
        self.failures += 1

    def reset(self, now):
        self.failures = 0
        self.next_at = now

    def record_success(self):
        self.failures = 0
        self.next_at = 0


def plan(state, auto, away_since, planner, now, window, network_up):
    """Returns a tuple: ("Idle",) ("Stop", reason) ("WaitForNetwork",) ("Wait", until) ("Attempt", kind)."""
    if state == "Connected":
        return ("Idle",)
    if state in ("Paused", "Disconnected", "Blocked", "NeedsReview"):
        return ("Stop", state)
    # Away
    if not auto:
        return ("Stop", "AutoReconnectOff")
    if not network_up:
        return ("WaitForNetwork",)
    if now < planner.next_at:
        return ("Wait", planner.next_at)
    kind = "Resume" if away_since is not None and now - away_since <= window else "Rehandshake"
    return ("Attempt", kind)


class SessionError(Exception):
    pass


class Table:
    def __init__(self):
        self.next_id = 0
        self.sessions = []
        self.log = []

    def _record(self, at, sid, kind):
        if len(self.log) >= MAX_LOG:
            self.log.pop(0)
        self.log.append((at, sid, kind))

    def _find(self, sid):
        for s in self.sessions:
            if s["id"] == sid:
                return s
        raise SessionError("UnknownSession")

    @staticmethod
    def live(s):
        return s["state"][0] != "Ended"

    def open(self, pair_id, grants, now):
        if any(s["pair_id"] == pair_id and self.live(s) for s in self.sessions):
            raise SessionError("AlreadyOpen")
        self.next_id += 1
        grants = sorted(set(grants), key=lambda c: CAP_ORDER[c])
        self.sessions.append(dict(id=self.next_id, pair_id=pair_id, grants=grants,
                                  started_at=now, state=("Active",)))
        self._record(now, self.next_id, "Opened")
        return self.next_id

    def suspend(self, sid, now):
        s = self._find(sid)
        if s["state"] != ("Active",):
            raise SessionError("NotActive")
        s["state"] = ("Suspended", now)
        self._record(now, sid, "Suspended")

    def resume(self, sid, now, window, current):
        s = self._find(sid)
        if s["state"][0] != "Suspended":
            raise SessionError("NotSuspended")
        if now - s["state"][1] > window:
            raise SessionError("WindowExpired")
        before = len(s["grants"])
        s["grants"] = [c for c in s["grants"] if c in current]
        s["state"] = ("Active",)
        self._record(now, sid, "Resumed")
        if len(s["grants"]) < before:
            self._record(now, sid, "GrantsReduced")
        return list(s["grants"])

    def expire_suspended(self, now, window):
        ids = []
        for s in self.sessions:
            if s["state"][0] == "Suspended" and now - s["state"][1] > window:
                s["state"] = ("Ended", "WindowExpired")
                ids.append(s["id"])
        for sid in ids:
            self._record(now, sid, ("Ended", "WindowExpired"))
        return ids

    def end(self, sid, reason, now):
        s = self._find(sid)
        if not self.live(s):
            raise SessionError("AlreadyEnded")
        s["state"] = ("Ended", reason)
        self._record(now, sid, ("Ended", reason))

    def end_all(self, reason, now):
        ids = [s["id"] for s in self.sessions if self.live(s)]
        for sid in ids:
            self.end(sid, reason, now)
        return ids

    def on_pair_state(self, pair_id, state, now):
        changed = []
        for sid in [s["id"] for s in self.sessions if s["pair_id"] == pair_id and self.live(s)]:
            try:
                if state in ("Away", "Paused"):
                    self.suspend(sid, now)
                elif state == "Disconnected":
                    self.end(sid, "UserDisconnect", now)
                elif state == "Blocked":
                    self.end(sid, "Blocked", now)
                elif state == "NeedsReview":
                    self.end(sid, "SecurityFinding", now)
                else:
                    continue
                changed.append(sid)
            except SessionError:
                pass
        return changed

    def visible(self):
        return [s for s in self.sessions if self.live(s)]

    def active_count(self):
        return sum(1 for s in self.sessions if s["state"] == ("Active",))

    def indicator_required(self):
        return self.active_count() > 0
