"""Unit tests for sweep_doctrine.py (stdlib unittest)."""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sweep_doctrine as sw  # noqa: E402

GD = os.path.join(sw.ROOT_DIR, "scripts", "ai", "swat", "swat_doctrine.gd")


def row(value=1.0, fit=0.0, fit_lo=-5.0, fit_hi=5.0, kia_lo=-1.0, kia_hi=1.0, win=0.0):
    return {"value": value, "fit_mean": fit, "fit_lo": fit_lo, "fit_hi": fit_hi, "kia_mean": 0.0,
            "kia_lo": kia_lo, "kia_hi": kia_hi, "win_mean": win, "rooms_mean": 0.0}


class ValueGridTests(unittest.TestCase):
    def test_endpoints_included(self):
        g = sw.value_grid(0.0, 10.0, 5.0, 5)
        self.assertEqual(g[0], 0.0)
        self.assertEqual(g[-1], 10.0)

    def test_drops_value_near_default(self):
        self.assertEqual(sw.value_grid(0.0, 10.0, 5.0, 5), [0.0, 2.5, 7.5, 10.0])
        self.assertEqual(sw.value_grid(0.0, 10.0, 2.55, 5), [0.0, 5.0, 7.5, 10.0])

    def test_n_below_two(self):
        self.assertEqual(sw.value_grid(1.0, 9.0, 5.0, 1), [1.0, 9.0])
        self.assertEqual(sw.value_grid(1.0, 9.0, 5.0, 0), [1.0, 9.0])

    def test_rounding(self):
        self.assertEqual(sw.value_grid(0.0, 1.0, 0.5, 4), [0.0, 0.333, 0.667, 1.0])

    def test_n2_with_default_at_end(self):
        self.assertEqual(sw.value_grid(0.0, 10.0, 0.0, 2), [10.0])


class SweepFilesTests(unittest.TestCase):
    def test_names(self):
        self.assertEqual(sw.sweep_files("resmoke_cd", [2, 3.5, 0.333], "r"),
                         ["r/resmoke_cd_2.json", "r/resmoke_cd_3.5.json", "r/resmoke_cd_0.333.json"])


class ClassifyTests(unittest.TestCase):
    def test_candidate_fitness(self):
        self.assertEqual(sw.classify([row(fit_lo=1.0), row()]), "CANDIDATE")

    def test_candidate_kia(self):
        self.assertEqual(sw.classify([row(kia_hi=-0.1, win=0.0)]), "CANDIDATE")
        self.assertNotEqual(sw.classify([row(kia_hi=-0.1, win=-0.1)]), "CANDIDATE")

    def test_harmful_edge(self):
        self.assertEqual(sw.classify([row(fit_hi=-1.0, fit=-20.0), row()]), "HARMFUL_EDGE")

    def test_candidate_beats_harmful(self):
        self.assertEqual(sw.classify([row(fit_hi=-1.0), row(fit_lo=2.0)]), "CANDIDATE")

    def test_freeze(self):
        self.assertEqual(sw.classify([row(fit=-3.0), row(fit=4.0)], noise=15.0), "FREEZE")

    def test_weak(self):
        self.assertEqual(sw.classify([row(fit=-10.0), row(fit=12.0)], noise=15.0), "WEAK")


class GeneSpaceTests(unittest.TestCase):
    def test_matches_gd(self):
        with open(GD, "r", encoding="utf-8") as f:
            src = f.read()
        genes = {m[0]: (float(m[1]), float(m[2])) for m in re.findall(r'\["(\w+)", ([\d.]+), ([\d.]+)\]', src)}
        for name, (lo, hi, dflt) in sw.GENE_SPACE.items():
            self.assertIn(name, genes)
            self.assertEqual((lo, hi), genes[name], name)
            self.assertTrue(lo <= dflt <= hi, name)
            m = re.search(r"var %s := ([\d.]+)" % name, src)
            self.assertIsNotNone(m, name)
            self.assertEqual(float(m.group(1)), dflt, name)

    def test_default_genes_known(self):
        for g in sw.DEFAULT_GENES:
            self.assertIn(g, sw.GENE_SPACE)


if __name__ == "__main__":
    unittest.main()
