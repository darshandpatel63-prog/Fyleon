# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
import unittest

import session_model as m

WINDOW = 600


class ReconnectTests(unittest.TestCase):
    def test_delays_double_and_stop_at_the_cap(self):
        p = m.ReconnectPolicy()
        self.assertEqual([p.delay(n) for n in range(11)], [1, 2, 4, 8, 16, 32, 64, 128, 256, 300, 300])
        self.assertEqual(p.delay(500), 300)

    def test_jitter_is_added_but_limited(self):
        p = m.ReconnectPolicy()
        self.assertEqual(p.delay(9, 200), 360)
        self.assertEqual(p.delay(9, 999), 360)
        self.assertEqual(p.delay(9, 100), 330)
        self.assertEqual(p.delay(0, 500), 1)

    def test_away_pair_is_retried_with_growing_waits(self):
        pl = m.Planner()
        pl.reset(100)
        self.assertEqual(m.plan("Away", True, 100, pl, 100, WINDOW, True), ("Attempt", "Resume"))
        pl.record_failure(100)
        self.assertEqual(m.plan("Away", True, 100, pl, 100, WINDOW, True), ("Wait", 101))
        self.assertEqual(m.plan("Away", True, 100, pl, 101, WINDOW, True), ("Attempt", "Resume"))
        pl.record_failure(101)
        self.assertEqual(m.plan("Away", True, 100, pl, 102, WINDOW, True), ("Wait", 103))
        self.assertEqual(pl.failures, 2)

    def test_window_network_and_auto_switch(self):
        pl = m.Planner()
        self.assertEqual(m.plan("Away", True, 100, pl, 100 + WINDOW, WINDOW, True), ("Attempt", "Resume"))
        self.assertEqual(m.plan("Away", True, 100, pl, 101 + WINDOW, WINDOW, True), ("Attempt", "Rehandshake"))
        self.assertEqual(m.plan("Away", True, 100, pl, 200, WINDOW, False), ("WaitForNetwork",))
        self.assertEqual(m.plan("Away", False, 100, pl, 200, WINDOW, True), ("Stop", "AutoReconnectOff"))

    def test_sighting_resets_the_waits(self):
        pl = m.Planner()
        for t in range(9):
            pl.record_failure(100 + t)
        self.assertEqual(pl.next_at, 108 + 256)
        pl.reset(500)
        self.assertEqual(m.plan("Away", True, 100, pl, 500, WINDOW, True), ("Attempt", "Resume"))
        pl.record_failure(500)
        pl.record_success()
        self.assertEqual((pl.failures, pl.next_at), (0, 0))

    def test_only_away_pairs_are_retried(self):
        pl = m.Planner()
        self.assertEqual(m.plan("Connected", True, None, pl, 5, WINDOW, True), ("Idle",))
        for state in ("Paused", "Disconnected", "Blocked", "NeedsReview"):
            self.assertEqual(m.plan(state, True, None, pl, 5, WINDOW, True), ("Stop", state))


class TableTests(unittest.TestCase):
    def test_open_and_indicator(self):
        t = m.Table()
        self.assertFalse(t.indicator_required())
        sid = t.open(1, ["Keyboard", "ViewScreen", "Keyboard"], 100)
        self.assertEqual(sid, 1)
        self.assertTrue(t.indicator_required())
        self.assertEqual(t.sessions[0]["grants"], ["ViewScreen", "Keyboard"])
        with self.assertRaises(m.SessionError):
            t.open(1, ["ViewScreen"], 101)
        self.assertEqual(t.open(2, ["ViewScreen"], 101), 2)

    def test_resume_restores_exactly_the_old_grants(self):
        t = m.Table()
        sid = t.open(1, ["ViewScreen", "Keyboard"], 100)
        t.suspend(sid, 200)
        self.assertFalse(t.indicator_required())
        back = t.resume(sid, 200 + WINDOW, WINDOW, ["ViewScreen", "Keyboard", "Pointer"])
        self.assertEqual(back, ["ViewScreen", "Keyboard"])

    def test_resume_never_adds_and_drops_removed(self):
        t = m.Table()
        sid = t.open(1, ["ViewScreen", "Keyboard"], 100)
        t.suspend(sid, 200)
        self.assertEqual(t.resume(sid, 210, WINDOW, ["ViewScreen", "Pointer"]), ["ViewScreen"])
        self.assertIn("GrantsReduced", [k for _, _, k in t.log])

    def test_window_expiry(self):
        t = m.Table()
        sid = t.open(1, ["ViewScreen"], 100)
        t.suspend(sid, 200)
        with self.assertRaises(m.SessionError):
            t.resume(sid, 200 + WINDOW + 1, WINDOW, ["ViewScreen"])
        self.assertEqual(t.expire_suspended(200 + WINDOW, WINDOW), [])
        self.assertEqual(t.expire_suspended(200 + WINDOW + 1, WINDOW), [sid])
        self.assertEqual(t.visible(), [])
        t.open(1, ["ViewScreen"], 900)

    def test_end_all_and_log(self):
        t = m.Table()
        t.open(1, ["ViewScreen"], 100)
        second = t.open(2, ["ViewScreen"], 100)
        t.suspend(second, 101)
        self.assertEqual(t.end_all("Shutdown", 110), [1, 2])
        self.assertFalse(t.indicator_required())
        self.assertEqual(len(t.log), 5)

    def test_pair_states_move_sessions(self):
        t = m.Table()
        a = t.open(1, ["ViewScreen"], 100)
        self.assertEqual(t.on_pair_state(1, "Away", 110), [a])
        self.assertEqual(t.sessions[0]["state"], ("Suspended", 110))
        self.assertEqual(t.on_pair_state(1, "Away", 111), [])
        self.assertEqual(t.on_pair_state(1, "Connected", 112), [])
        self.assertEqual(t.on_pair_state(1, "Disconnected", 120), [a])
        self.assertEqual(t.sessions[0]["state"], ("Ended", "UserDisconnect"))
        b = t.open(2, ["ViewScreen"], 130)
        t.on_pair_state(2, "Blocked", 131)
        self.assertEqual(t._find(b)["state"], ("Ended", "Blocked"))
        c = t.open(3, ["ViewScreen"], 140)
        t.on_pair_state(3, "NeedsReview", 141)
        self.assertEqual(t._find(c)["state"], ("Ended", "SecurityFinding"))

    def test_log_keeps_the_newest_entries(self):
        t = m.Table()
        for pair in range(600):
            sid = t.open(pair, ["ViewScreen"], pair)
            t.end(sid, "UserDisconnect", pair)
        self.assertEqual(len(t.log), m.MAX_LOG)
        self.assertEqual(t.log[0][1], 101)
        self.assertEqual(t.log[-1][1], 600)


if __name__ == "__main__":
    unittest.main()
