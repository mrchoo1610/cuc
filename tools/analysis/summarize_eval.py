#!/usr/bin/env python3
"""Summary of one eval_doctrine.gd JSON file (the P9.0-style table).

Usage: python tools/analysis/summarize_eval.py <eval.json> [--top 15]
"""
import argparse
import json
import sys
from collections import Counter


def avg(xs):
    return sum(xs) / len(xs) if xs else 0.0


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("eval")
    ap.add_argument("--top", type=int, default=15)
    args = ap.parse_args(argv)
    try:
        with open(args.eval, "r", encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        print("ERROR: cannot read %s: %s" % (args.eval, e), file=sys.stderr)
        return 1
    ms = data.get("matches", [])
    n = len(ms)
    if n == 0:
        print("no matches")
        return 0

    wins = sum(1 for m in ms if m.get("win"))
    capped = sum(1 for m in ms if float(m.get("duration", 0)) >= float(m.get("time_limit", 240.0)) - 0.1)
    print("== Summary: %s" % args.eval)
    if data.get("overrides"):
        print("overrides: %s" % json.dumps(data["overrides"]))
    print("seeds: %d" % n)
    print("win rate: %d/%d (%.1f%%)" % (wins, n, 100.0 * wins / n))
    print("SWAT KIA / WIA avg: %.2f / %.2f" % (avg([m.get("swat_kia", 0) for m in ms]), avg([m.get("swat_wia", 0) for m in ms])))
    print("enemy killed / surrendered avg: %.1f / %.1f" % (avg([m.get("enemy_killed", 0) for m in ms]), avg([m.get("enemy_surrendered", 0) for m in ms])))
    print("avg fitness: %.2f" % avg([m.get("fitness", 0) for m in ms]))
    print("avg duration: %.1fs" % avg([m.get("duration", 0) for m in ms]))
    print("matches hitting the time cap: %d/%d" % (capped, n))

    print("\n== KIA distribution (matches per KIA count)")
    dist = Counter(int(m.get("swat_kia", 0)) for m in ms)
    for k in sorted(dist, reverse=True):
        print("  KIA %d: %d matches" % (k, dist[k]))

    ctx, killer = Counter(), Counter()
    for m in ms:
        for k, v in ((m.get("metrics") or {}).get("kia_ctx") or {}).items():
            (killer if k.startswith("killer_") else ctx)[k] += float(v)
    total = sum(ctx.values())
    print("\n== kia_ctx top %d (total %d KIA, avg %.2f/match)" % (args.top, total, total / n))
    for k, v in sorted(ctx.items(), key=lambda kv: (-kv[1], kv[0]))[:args.top]:
        print("  %-44s %6d  %5.1f%%" % (k, v, 100.0 * v / total if total else 0.0))
    ktotal = sum(killer.values())
    print("\n== killer_* (second classification of the same deaths; total %d)" % ktotal)
    for k, v in sorted(killer.items(), key=lambda kv: (-kv[1], kv[0]))[:args.top]:
        print("  %-44s %6d  %5.1f%%" % (k, v, 100.0 * v / ktotal if ktotal else 0.0))

    pt = {}
    for m in ms:
        for k, v in (m.get("phase_times") or {}).items():
            pt.setdefault(k, []).append(float(v))
    print("\n== avg phase_times (s; averaged over all matches, missing = 0)")
    for k in sorted(pt, key=lambda k: -sum(pt[k])):
        print("  %-14s %7.1f" % (k, sum(pt[k]) / n))

    nums = {}
    for m in ms:
        for k, v in (m.get("metrics") or {}).items():
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                nums.setdefault(k, []).append(float(v))
    print("\n== avg of numeric metrics (over matches that report them; n = reporting matches)")
    for k in sorted(nums):
        print("  %-28s %9.2f   (n=%d)" % (k, avg(nums[k]), len(nums[k])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
