"""Unit tests for compare_evals.py (stdlib unittest).

Run: python -m unittest discover -s tools/analysis -p "test_*.py"
"""
import os
import random
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compare_evals as ce  # noqa: E402


def match(seed, **kw):
    m = {"seed": seed, "fitness": 0.0, "swat_kia": 0, "swat_wia": 0, "win": False,
         "duration": 100.0, "enemy_killed": 0}
    metrics = kw.pop("metrics", None)
    m.update(kw)
    if metrics is not None:
        m["metrics"] = metrics
    return m


class MergeRunsTests(unittest.TestCase):
    def test_single_run_unchanged(self):
        e = {"matches": [match(1, fitness=3.0)]}
        self.assertIs(ce.merge_runs([e]), e)

    def test_average_per_seed_and_common_seeds(self):
        a = {"matches": [match(1, fitness=-10.0, swat_kia=4, win=True,
                               metrics={"rooms_cleared": 2, "kia_ctx": {"X": 2}}),
                         match(2, fitness=0.0)]}
        b = {"matches": [match(1, fitness=-20.0, swat_kia=6, win=False,
                               metrics={"rooms_cleared": 1, "kia_ctx": {"Y": 4}})]}
        m = ce.merge_runs([a, b])
        self.assertEqual(m["runs"], 2)
        self.assertEqual([x["seed"] for x in m["matches"]], [1])
        x = m["matches"][0]
        self.assertAlmostEqual(ce.metric_value(x, "fitness"), -15.0)
        self.assertAlmostEqual(ce.metric_value(x, "swat_kia"), 5.0)
        self.assertAlmostEqual(ce.metric_value(x, "win"), 0.5)
        self.assertAlmostEqual(ce.metric_value(x, "rooms_cleared"), 1.5)
        self.assertEqual(x["metrics"]["kia_ctx"], {"X": 1.0, "Y": 2.0})


class PairedTests(unittest.TestCase):
    def test_intersection_and_order(self):
        base = {"matches": [match(5), match(1), match(3)]}
        new = {"matches": [match(3), match(9), match(1)]}
        prs = ce.paired(base, new)
        self.assertEqual([p[0] for p in prs], [1, 3])
        self.assertIs(prs[0][1], base["matches"][1])
        self.assertIs(prs[0][2], new["matches"][2])

    def test_empty(self):
        self.assertEqual(ce.paired({"matches": []}, {"matches": [match(1)]}), [])
        self.assertEqual(ce.paired({}, {}), [])


class BootstrapTests(unittest.TestCase):
    def test_ci_contains_true_mean(self):
        rng = random.Random(7)
        diffs = [rng.gauss(2.0, 1.0) for _ in range(60)]
        mean, lo, hi = ce.bootstrap_ci(diffs, 2000, random.Random(1))
        self.assertLessEqual(lo, 2.0)
        self.assertGreaterEqual(hi, 2.0)
        self.assertLessEqual(lo, mean)
        self.assertGreaterEqual(hi, mean)

    def test_deterministic(self):
        diffs = [1.0, -2.0, 3.5, 0.0, 4.0, -1.0]
        a = ce.bootstrap_ci(diffs, 500, random.Random(12345))
        b = ce.bootstrap_ci(diffs, 500, random.Random(12345))
        self.assertEqual(a, b)

    def test_zero_variance(self):
        mean, lo, hi = ce.bootstrap_ci([0.7] * 20, 500, random.Random(3))
        self.assertEqual(lo, hi)
        self.assertEqual(lo, mean)
        self.assertAlmostEqual(mean, 0.7)

    def test_empty(self):
        self.assertEqual(ce.bootstrap_ci([], 100, random.Random(1)), (0.0, 0.0, 0.0))


class CtxDeltaTests(unittest.TestCase):
    def test_delta(self):
        b1 = match(1, metrics={"kia_ctx": {"A": 4, "B": 2}})
        b2 = match(2, metrics={"kia_ctx": {"A": 2}})
        n1 = match(1, metrics={"kia_ctx": {"A": 1, "C": 2}})
        n2 = match(2)  # no metrics at all
        d = ce.ctx_delta([(1, b1, n1), (2, b2, n2)])
        self.assertEqual(d["A"], (3.0, 0.5, -2.5))
        self.assertEqual(d["B"], (1.0, 0.0, -1.0))
        self.assertEqual(d["C"], (0.0, 1.0, 1.0))

    def test_empty(self):
        self.assertEqual(ce.ctx_delta([]), {})


class MetricValueTests(unittest.TestCase):
    def test_lookup(self):
        m = match(1, fitness=-5.5, win=True, metrics={"rooms_cleared": 3, "fitness": 99.0, "x": 1.5})
        self.assertEqual(ce.metric_value(m, "fitness"), -5.5)  # top-level wins over metrics
        self.assertEqual(ce.metric_value(m, "rooms_cleared"), 3.0)  # falls back to metrics
        self.assertEqual(ce.metric_value(m, "win"), 1.0)  # bool
        self.assertEqual(ce.metric_value(match(1, win=False), "win"), 0.0)
        self.assertEqual(ce.metric_value(m, "does_not_exist"), 0.0)  # missing
        self.assertEqual(ce.metric_value(match(1), "rooms_cleared"), 0.0)  # no metrics dict


class DecideTests(unittest.TestCase):
    @staticmethod
    def res(f_lo=-1, f_mean=0, kia_hi=1, win_mean=0):
        return {
            "fitness": {"mean": f_mean, "lo": f_lo, "hi": f_mean + 5},
            "swat_kia": {"mean": kia_hi - 1, "lo": kia_hi - 2, "hi": kia_hi},
            "win": {"mean": win_mean, "lo": win_mean - 0.1, "hi": win_mean + 0.1},
        }

    def test_keep_on_fitness(self):
        self.assertTrue(ce.decide(self.res(f_lo=0.5)).startswith("KEEP"))

    def test_keep_on_kia_with_win_not_lower(self):
        self.assertTrue(ce.decide(self.res(kia_hi=-0.1, win_mean=0.0)).startswith("KEEP"))

    def test_kia_better_but_win_lower(self):
        self.assertTrue(ce.decide(self.res(kia_hi=-0.1, win_mean=-0.05)).startswith("NOT KEEP"))

    def test_inconclusive(self):
        self.assertEqual(ce.decide(self.res()), "NOT KEEP / INCONCLUSIVE (try 60 seeds)")

    def test_fitness_lo_exactly_zero_is_not_keep(self):
        self.assertTrue(ce.decide(self.res(f_lo=0.0)).startswith("NOT KEEP"))

    def test_missing_metrics(self):
        self.assertTrue(ce.decide({}).startswith("NOT KEEP"))


class VerdictTests(unittest.TestCase):
    def test_directions(self):
        self.assertEqual(ce.verdict("fitness", 1, 2), "BETTER")
        self.assertEqual(ce.verdict("fitness", -2, -1), "WORSE")
        self.assertEqual(ce.verdict("swat_kia", -2, -1), "BETTER")
        self.assertEqual(ce.verdict("swat_kia", 1, 2), "WORSE")
        self.assertEqual(ce.verdict("swat_kia", -1, 1), "INCONCLUSIVE")
        self.assertEqual(ce.verdict("exposed_time", 1, 2), "CHANGED")


if __name__ == "__main__":
    unittest.main()
