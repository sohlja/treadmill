"""Tests use real frames from the official app's Bluetooth log."""

import unittest

from fitshow import STATUS_QUERY, DistanceEstimate, frame, parse_status, unframe


def hx(s: str) -> bytes:
    return bytes.fromhex(s)


class FitShow(unittest.TestCase):
    def test_status_query_matches_app(self):
        self.assertEqual(STATUS_QUERY, hx("02 51 51 03"))

    def test_frame_checksum_matches_app(self):
        self.assertEqual(frame(hx("50 05")), hx("02 50 05 55 03"))
        self.assertEqual(frame(hx("52 01 aa 13 00 00")), hx("02 52 01 aa 13 00 00 ea 03"))

    def test_broken_checksum_rejected(self):
        self.assertIsNone(unframe(hx("02 51 00 52 03")))

    def test_idle(self):
        self.assertEqual(parse_status(hx("02 51 00 51 03")), {"state": "idle"})

    def test_countdown(self):
        self.assertEqual(parse_status(hx("02 51 02 05 56 03")), {"state": "starting", "countdown_s": 5})

    def test_running(self):
        got = parse_status(hx("02 51 03 3c 00 00 0a 00 00 00 01 00 00 00 01 64 03"))
        self.assertEqual(got["state"], "running")
        self.assertEqual(got["speed_kmh"], 6.0)
        self.assertEqual(got["elapsed_s"], 10)
        self.assertEqual(got["distance_km"], 0.0)  # under 10 m; 8-9 is calories

    def test_running_slow(self):
        got = parse_status(hx("02 51 03 08 00 00 25 00 00 00 03 00 00 00 01 7d 03"))
        self.assertEqual((got["speed_kmh"], got["elapsed_s"], got["distance_km"]), (0.8, 37, 0.0))

    def test_time_is_minutes_and_seconds(self):
        # Console showed 1:00 where big-endian decoding gave 4:16.
        got = parse_status(frame(hx("51 03 3c 00 01 00 00 00 00 05 00 00")))
        self.assertEqual(got["elapsed_s"], 60)
        got = parse_status(frame(hx("51 03 3c 00 0c 22 00 00 00 05 00 00")))
        self.assertEqual(got["elapsed_s"], 12 * 60 + 34)

    def test_distance_not_calories(self):
        # Real frames: console went 0.19 -> 0.20 km at 1:10; 14 kcal in 8-9.
        before = parse_status(hx("02 51 03 78 00 01 0a 00 01 00 0e 00 00 00 02 2c 03"))
        after = parse_status(hx("02 51 03 78 00 01 0a 00 02 00 0e 00 00 00 02 2f 03"))
        self.assertEqual((before["distance_km"], after["distance_km"]), (0.1, 0.2))
        self.assertEqual(after["elapsed_s"], 70)

    def test_distance_estimate_fills_hundredths(self):
        d = DistanceEstimate()
        self.assertEqual(d.update(0.1, 12.0, 40), 0.10)
        self.assertEqual(d.update(0.1, 12.0, 49), 0.13)   # 9 s at 12 km/h = 30 m
        self.assertEqual(d.update(0.1, 12.0, 90), 0.19)   # never passes the next step
        self.assertEqual(d.update(0.2, 12.0, 91), 0.20)   # treadmill step resets it
        self.assertEqual(d.update(0.0, 0.0, 0), 0.00)     # new workout

    def test_padded_reply_from_windows(self):
        data = hx("02 51 00 51 03 00 00 00 00 00 00 00 52 03 91 9e 70 22 ce 58 01 a4")
        self.assertEqual(parse_status(data), {"state": "idle"})

    def test_running_with_padding(self):
        data = hx("02 51 03 3c 00 00 0a 00 00 00 01 00 00 00 01 64 03 00 00 52 03 91")
        self.assertEqual(parse_status(data)["speed_kmh"], 6.0)

    def test_pace(self):
        from live import fmt_pace
        self.assertEqual([fmt_pace(v) for v in (12.0, 6.0, 0.8, 9.5, 0)],
                         ["5:00", "10:00", "75:00", "6:19", "--:--"])

    def test_other_frames_ignored(self):
        self.assertIsNone(parse_status(hx("02 50 05 f0 08 0f 00 01 10 b3 03")))


if __name__ == "__main__":
    unittest.main()
