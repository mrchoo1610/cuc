#!/usr/bin/env python3
"""Paired comparison of two eval_doctrine.gd JSON files (Phase 9, P9.2 decision rule).

Usage:
    python tools/analysis/compare_evals.py <base.json> <new.json>
        [--metrics fitness,swat_kia,win,rooms_cleared] [--boot 10000] [--json out.json]

base / new may each be a comma-separated list of repeated runs (same seeds); they are pooled by
averaging each seed over the runs (seeds missing from any run are dropped) before pairing.

Matches are paired by seed; for each metric the mean difference (new - base) gets a 95% percentile
bootstrap CI (resampling pairs with replacement, fixed RNG seed -> deterministic output).
Exit code is 0 unless an input file cannot be read.
"""
import argparse
import json
import random
import sys

RNG_SEED = 12345
DEFAULT_METRICS = ["fitness", "swat_kia", "win", "rooms_cleared"]
# +1: higher is better, -1: lower is better; metrics not listed have no direction (reported as CHANGED).
DIRECTION = {
    "fitness": 1, "win": 1, "rooms_cleared": 1, "enemy_killed": 1,
    "swat_kia": -1, "swat_wia": -1, "duration": -1,
}


def load_eval(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def _avg_num(vals):
    """Mean of numeric/bool values (bool -> 0/1); non-numeric values are ignored."""
    nums = [(1.0 if v else 0.0) if isinstance(v, bool) else float(v) for v in vals
            if isinstance(v, (int, float, bool))]
    return sum(nums) / len(nums) if nums else 0.0


def average_match(ms):
    """One synthetic match from repeated runs of the same seed: numeric top-level fields, numeric
    metrics and kia_ctx counts are averaged (missing -> 0 for metrics/kia_ctx)."""
    out = {"seed": ms[0]["seed"]}
    for k in set().union(*[set(m) for m in ms]):
        if k in ("seed", "metrics"):
            continue
        vals = [m.get(k) for m in ms]
        if all(isinstance(v, (int, float, bool)) for v in vals):
            out[k] = _avg_num(vals)
    mets = [m.get("metrics") or {} for m in ms]
    om = {}
    for k in set().union(*[set(x) for x in mets]):
        if k == "kia_ctx":
            continue
        vals = [x.get(k, 0) for x in mets]
        if all(isinstance(v, (int, float, bool)) for v in vals):
            om[k] = _avg_num(vals)
    ctxs = [x.get("kia_ctx") or {} for x in mets]
    om["kia_ctx"] = {k: _avg_num([c.get(k, 0) for c in ctxs]) for k in set().union(*[set(c) for c in ctxs])}
    out["metrics"] = om
    return out


def merge_runs(evals):
    """Pools repeated eval runs (same seeds) into one eval: seeds present in every run, each averaged.
    A single eval is returned unchanged."""
    if len(evals) == 1:
        return evals[0]
    maps = [{m["seed"]: m for m in e.get("matches", [])} for e in evals]
    common = sorted(set.intersection(*[set(mp) for mp in maps]))
    merged = dict(evals[0])
    merged["matches"] = [average_match([mp[s] for mp in maps]) for s in common]
    merged["runs"] = len(evals)
    return merged


def paired(base, new):
    """Matches present in both evals (intersection by seed), sorted by seed: [(seed, base_match, new_match)]."""
    bm = {m["seed"]: m for m in base.get("matches", [])}
    nm = {m["seed"]: m for m in new.get("matches", [])}
    return [(s, bm[s], nm[s]) for s in sorted(set(bm) & set(nm))]


def metric_value(match, key):
    """Top-level key first, then match['metrics'][key]; missing -> 0; bool -> 0/1."""
    if key in match:
        v = match[key]
    else:
        v = (match.get("metrics") or {}).get(key, 0)
    if isinstance(v, bool):
        return 1.0 if v else 0.0
    if isinstance(v, (int, float)):
        return float(v)
    return 0.0


def bootstrap_ci(diffs, n_boot, rng):
    """Returns (mean, lo, hi): 95% percentile bootstrap CI of the mean, resampling with replacement."""
    n = len(diffs)
    if n == 0:
        return (0.0, 0.0, 0.0)
    mean = sum(diffs) / n
    if n_boot <= 0:
        return (mean, mean, mean)
    means = []
    for _ in range(n_boot):
        means.append(sum(rng.choices(diffs, k=n)) / n)
    means.sort()
    lo = means[int(0.025 * (n_boot - 1))]
    hi = means[int(round(0.975 * (n_boot - 1)))]
    if lo == hi:
        # zero-variance input: float summation noise must not make the CI differ from the mean
        lo = hi = mean
    return (mean, lo, hi)


def ctx_delta(pairs):
    """{ctx: (base_avg_per_match, new_avg_per_match, delta)} over the paired matches, from metrics.kia_ctx."""
    n = len(pairs)
    if n == 0:
        return {}
    bsum, nsum = {}, {}
    for _s, b, m in pairs:
        for k, v in ((b.get("metrics") or {}).get("kia_ctx") or {}).items():
            bsum[k] = bsum.get(k, 0.0) + float(v)
        for k, v in ((m.get("metrics") or {}).get("kia_ctx") or {}).items():
            nsum[k] = nsum.get(k, 0.0) + float(v)
    out = {}
    for k in set(bsum) | set(nsum):
        ba = bsum.get(k, 0.0) / n
        na = nsum.get(k, 0.0) / n
        out[k] = (ba, na, na - ba)
    return out


def verdict(metric, lo, hi):
    d = DIRECTION.get(metric)
    if lo > 0:
        return "CHANGED" if d is None else ("BETTER" if d > 0 else "WORSE")
    if hi < 0:
        return "CHANGED" if d is None else ("WORSE" if d > 0 else "BETTER")
    return "INCONCLUSIVE"


def analyse(prs, metrics, n_boot):
    """{metric: {base_mean, new_mean, mean, lo, hi, verdict}} for the paired matches."""
    results = {}
    for key in metrics:
        bvals = [metric_value(b, key) for _s, b, _m in prs]
        nvals = [metric_value(m, key) for _s, _b, m in prs]
        diffs = [n - b for b, n in zip(bvals, nvals)]
        mean, lo, hi = bootstrap_ci(diffs, n_boot, random.Random(RNG_SEED))
        n = max(1, len(prs))
        results[key] = {
            "base_mean": sum(bvals) / n, "new_mean": sum(nvals) / n,
            "mean": mean, "lo": lo, "hi": hi, "verdict": verdict(key, lo, hi),
        }
    return results


def decide(results):
    """P9.2 rule. KEEP if CI lower bound of d(fitness) > 0, or (CI upper bound of d(swat_kia) < 0 and mean d(win) >= 0)."""
    fit = results.get("fitness")
    kia = results.get("swat_kia")
    win = results.get("win")
    if fit is not None and fit["lo"] > 0:
        return "KEEP (fitness CI lower bound > 0)"
    if kia is not None and win is not None and kia["hi"] < 0 and win["mean"] >= 0:
        return "KEEP (KIA CI upper bound < 0, win not lower)"
    return "NOT KEEP / INCONCLUSIVE (try 60 seeds)"


def main(argv=None):
    ap = argparse.ArgumentParser(description="Paired comparison of two eval JSON files.")
    ap.add_argument("base")
    ap.add_argument("new")
    ap.add_argument("--metrics", default=",".join(DEFAULT_METRICS))
    ap.add_argument("--boot", type=int, default=10000)
    ap.add_argument("--json", default=None)
    args = ap.parse_args(argv)

    try:
        base = merge_runs([load_eval(p) for p in args.base.split(",") if p.strip()])
        new = merge_runs([load_eval(p) for p in args.new.split(",") if p.strip()])
    except (OSError, ValueError) as e:
        print("ERROR: cannot read input: %s" % e, file=sys.stderr)
        return 1

    bv, nv = base.get("fitness_version", 1), new.get("fitness_version", 1)
    if bv != nv:
        print("WARNING: different fitness_version (base=%s, new=%s); fitness is not comparable" % (bv, nv), file=sys.stderr)
    bs = {m["seed"] for m in base.get("matches", [])}
    ns = {m["seed"] for m in new.get("matches", [])}
    if bs - ns:
        print("WARNING: seeds only in base: %s" % sorted(int(x) for x in bs - ns), file=sys.stderr)
    if ns - bs:
        print("WARNING: seeds only in new: %s" % sorted(int(x) for x in ns - bs), file=sys.stderr)

    prs = paired(base, new)
    metrics = [m.strip() for m in args.metrics.split(",") if m.strip()]
    results = analyse(prs, metrics, args.boot)
    ctx = ctx_delta(prs)

    print("base: %s  (runs: %d)" % (args.base, base.get("runs", 1)))
    print("new:  %s  (runs: %d)" % (args.new, new.get("runs", 1)))
    if new.get("overrides"):
        print("new overrides: %s" % json.dumps(new["overrides"]))
    print("paired seeds: %d  (bootstrap %d, rng seed %d)" % (len(prs), args.boot, RNG_SEED))
    print()
    print("%-16s %10s %10s %10s   %-22s %s" % ("metric", "base", "new", "delta", "95% CI", "verdict"))
    for key in metrics:
        r = results[key]
        print("%-16s %10.3f %10.3f %+10.3f   [%+9.3f, %+9.3f]  %s" % (
            key, r["base_mean"], r["new_mean"], r["mean"], r["lo"], r["hi"], r["verdict"]))
    print()
    print("kia_ctx delta (avg per match, top 15 by |delta|)")
    print("%-44s %8s %8s %8s" % ("context", "base", "new", "delta"))
    for k, (ba, na, d) in sorted(ctx.items(), key=lambda kv: (-abs(kv[1][2]), kv[0]))[:15]:
        print("%-44s %8.2f %8.2f %+8.2f" % (k, ba, na, d))
    print()
    decision = decide(results)
    print("DECISION: %s" % decision)

    if args.json:
        out = {"base": args.base, "new": args.new, "pairs": len(prs), "metrics": results,
               "kia_ctx_delta": {k: {"base": v[0], "new": v[1], "delta": v[2]} for k, v in ctx.items()},
               "decision": decision}
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(out, f, indent=2)
    return 0


if __name__ == "__main__":
    sys.exit(main())
