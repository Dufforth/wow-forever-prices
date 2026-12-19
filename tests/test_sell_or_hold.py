import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import sell_or_hold as soh  # noqa: E402

DAY = soh.DAY


class SeriesTests(unittest.TestCase):
    def test_missing_days_keep_the_last_price_and_launch_days_are_left_out(self):
        first = soh.FIRST_DAY
        times = [first - DAY, first, first + 3 * DAY]
        self.assertEqual(soh.daily_prices(times, [900, 100, 130]), [100, 100, 100, 130])

    def test_an_item_never_seen_has_no_prices(self):
        self.assertEqual(soh.daily_prices([soh.FIRST_DAY], [None]), [])


class ForecastTests(unittest.TestCase):
    def test_outcomes_group_by_the_move_before(self):
        outcomes = soh.past_outcomes([100, 100, 100, 100, 110, 121, 133], 3)
        self.assertEqual([group for group, _ in outcomes], [0])
        self.assertAlmostEqual(outcomes[0][1], 0.33)

    def test_outcomes_never_use_days_after_the_last_price(self):
        prices = [100, 100, 100, 100, 110, 121, 133, 5]
        self.assertEqual(soh.past_outcomes(prices[:7], 3), soh.past_outcomes(prices, 3)[:1])

    def test_few_own_cases_count_less_than_the_market(self):
        market = {0: [0.10] * 500}
        change, chance = soh.forecast([(0, -0.10)] * 3, market, 0, 3)
        self.assertGreater(change, 0)
        change, _ = soh.forecast([(0, -0.10)] * 90, market, 0, 3)
        self.assertLess(change, 0)
        self.assertTrue(0 <= chance <= 1)

    def test_no_similar_cases_gives_no_forecast(self):
        self.assertIsNone(soh.forecast([], {}, 0, 3))


class VerdictTests(unittest.TestCase):
    def test_a_spike_is_sold_even_if_a_rise_is_expected(self):
        self.assertEqual(soh.verdict((0.2, 0.9), 0.15)[0], "SELL NOW")

    def test_expected_fall_sells_expected_rise_holds(self):
        self.assertEqual(soh.verdict((-0.05, 0.3), 0)[0], "SELL")
        self.assertEqual(soh.verdict((0.08, 0.7), 0)[0], "HOLD")

    def test_never_holds_an_item_whose_recent_waits_mostly_lost(self):
        self.assertEqual(soh.verdict((0.08, 0.7), 0, 0.2)[0], "LEAN SELL")
        self.assertEqual(soh.verdict((0.08, 0.7), 0, 0.6)[0], "HOLD")

    def test_no_expected_gain_and_losing_waits_leans_to_selling(self):
        self.assertEqual(soh.verdict((0.0, 0.5), 0, 0.1)[0], "LEAN SELL")
        self.assertEqual(soh.verdict((0.0, 0.5), 0, 0.6)[0], "NO CLEAR EDGE")

    def test_recent_waits_counts_only_the_last_ones(self):
        self.assertEqual(soh.recent_waits([(0, -1)] * 50 + [(0, 1)] * soh.RECENT_WAITS), 1)
        self.assertIsNone(soh.recent_waits([]))

    def test_weak_or_missing_evidence_is_no_clear_edge(self):
        self.assertEqual(soh.verdict((0.01, 0.5), 0)[0], "NO CLEAR EDGE")
        self.assertEqual(soh.verdict((0.08, 0.5), 0)[0], "NO CLEAR EDGE")
        self.assertEqual(soh.verdict(None, 0)[0], "NO CLEAR EDGE")


if __name__ == "__main__":
    unittest.main()
