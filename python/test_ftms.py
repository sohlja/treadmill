import unittest

from ftms import parse_treadmill_data


class ParseTreadmillData(unittest.TestCase):
    def test_speed_only(self):
        # flags 0x0000 -> speed present; 1050 * 0.01 = 10.5 km/h
        self.assertEqual(parse_treadmill_data(bytes([0x00, 0x00, 0x1A, 0x04])), {"speed_kmh": 10.5})

    def test_speed_distance_incline_time(self):
        flags = (1 << 2) | (1 << 3) | (1 << 10)
        data = (flags.to_bytes(2, "little")
                + (850).to_bytes(2, "little")            # 8.5 km/h
                + (1234).to_bytes(3, "little")           # 1234 m
                + (15).to_bytes(2, "little", signed=True)  # 1.5 %
                + (0).to_bytes(2, "little", signed=True)   # ramp angle
                + (605).to_bytes(2, "little"))           # 10:05
        self.assertEqual(parse_treadmill_data(data), {
            "speed_kmh": 8.5, "distance_m": 1234, "incline_pct": 1.5,
            "ramp_angle_deg": 0.0, "elapsed_s": 605,
        })

    def test_more_data_bit_means_no_speed(self):
        flags = 0x01 | (1 << 7)
        data = flags.to_bytes(2, "little") + (42).to_bytes(2, "little") + (600).to_bytes(2, "little") + bytes([10])
        self.assertEqual(parse_treadmill_data(data),
                         {"energy_kcal": 42, "energy_kcal_h": 600, "energy_kcal_min": 10})

    def test_negative_incline(self):
        flags = 0x01 | (1 << 3)
        data = flags.to_bytes(2, "little") + (-20).to_bytes(2, "little", signed=True) + bytes(2)
        self.assertEqual(parse_treadmill_data(data)["incline_pct"], -2.0)

    def test_truncated_packet_keeps_complete_fields(self):
        flags = 1 << 2
        data = flags.to_bytes(2, "little") + (500).to_bytes(2, "little") + bytes([1])
        self.assertEqual(parse_treadmill_data(data), {"speed_kmh": 5.0})

    def test_too_short(self):
        self.assertEqual(parse_treadmill_data(b"\x00"), {})


if __name__ == "__main__":
    unittest.main()
