"""One-at-a-time sensitivity sweep of SwatDoctrine genes (Phase 9 P9.18 C). Python stdlib only.

  python tools/analysis/sweep_doctrine.py run --genes=resmoke_cd --values=5 --seeds=30 --jobs=6 [--force] [--dry-run]
  python tools/analysis/sweep_doctrine.py report --base=f1.json,f2.json [--genes=...] [--out=docs/sweep-report.md]

`run` calls tools/eval_doctrine.gd once per (gene, value) and skips runs whose output file already exists (resume).
`report` compares each sweep file with the pooled baseline (compare_evals) and classifies each gene.
"""
import argparse
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import compare_evals as ce  # noqa: E402

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEFAULT_SWEEP_ROOT = "training/evals/sweep"
DEFAULT_GODOT = r"D:\ChungPX3\Setups\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe"
DEFAULT_NOISE = 15.0

# gene -> (lo, hi, default); must match GENES in scripts/ai/swat/swat_doctrine.gd and the default of the @export var.
GENE_SPACE = {
    "room_start_dist": (10.0, 60.0, 45.0),
    "drill_trigger_dist": (8.0, 30.0, 14.0),
    "screen_min_dist": (4.0, 16.0, 8.0),
    "resmoke_cd": (1.5, 8.0, 3.0),
    "secure_max": (4.0, 30.0, 12.0),
    "secure_quiet": (1.0, 10.0, 4.0),
    "bound_timeout": (3.0, 12.0, 7.0),
    "cohesion_factor": (1.5, 4.0, 2.5),
    "bound_length": (3.0, 15.0, 8.0),
    "aggression": (0.0, 1.0, 0.5),
    "formation_spacing": (1.5, 6.0, 3.0),
    "abort_casualty_ratio": (0.0, 1.0, 0.75),
    "u_smoke": (0.0, 3.0, 1.0),
    "u_flash": (0.0, 3.0, 1.0),
    "u_frag": (0.0, 3.0, 1.0),
}
DEFAULT_GENES = list(GENE_SPACE.keys())


def fmt_value(v):
    return "%g" % v


def value_grid(lo, hi, default, n):
    """n evenly spaced values over [lo, hi] incl. both ends (3 decimals); values within 2% of the range of
    `default` are dropped (the default is already the baseline). n < 2 -> [lo, hi]."""
    if n < 2:
        vals = [lo, hi]
    else:
        vals = [lo + (hi - lo) * i / (n - 1) for i in range(n)]
    vals = [round(v, 3) for v in vals]
    width = hi - lo
    return [v for v in vals if abs(v - default) >= 0.02 * width]


def sweep_files(gene, values, root):
    """Output paths '<root>/<gene>_<value>.json' (value formatted with %g)."""
    return [os.path.join(root, "%s_%s.json" % (gene, fmt_value(v))).replace("\\", "/") for v in values]


def classify(rows, noise=DEFAULT_NOISE):
    """rows: [{value, fit_mean, fit_lo, fit_hi, kia_mean, kia_lo, kia_hi, win_mean, rooms_mean}] (deltas vs baseline)."""
    if not rows:
        return "WEAK"
    for r in rows:
        if r["fit_lo"] > 0 or (r["kia_hi"] < 0 and r["win_mean"] >= 0):
            return "CANDIDATE"
    if any(r["fit_hi"] < 0 for r in rows):
        return "HARMFUL_EDGE"
    fits = [r["fit_mean"] for r in rows]
    if max(fits) - min(fits) < noise:
        return "FREEZE"
    return "WEAK"


def godot_exe():
    return os.environ.get("GODOT") or DEFAULT_GODOT


def build_command(gene, value, out_path, seeds, jobs, godot=None):
    return [
        godot or godot_exe(), "--headless", "--path", ROOT_DIR, "--script", "res://tools/eval_doctrine.gd", "--",
        "--doctrine=res://training/baseline_doctrine.tres", "--seeds=%d" % seeds, "--start_seed=2000", "--preset=2",
        "--jobs=%d" % jobs, "--set=%s:%s" % (gene, fmt_value(value)), "--out=res://%s" % out_path,
    ]


def _gene_list(arg):
    if not arg:
        return list(DEFAULT_GENES)
    genes = [g.strip() for g in arg.split(",") if g.strip()]
    for g in genes:
        if g not in GENE_SPACE:
            raise SystemExit("unknown gene: %s (known: %s)" % (g, ", ".join(GENE_SPACE)))
    return genes


def _abs(path):
    return path if os.path.isabs(path) else os.path.join(ROOT_DIR, path)


def cmd_run(args):
    genes = _gene_list(args.genes)
    ran = skipped = failed = 0
    for gene in genes:
        lo, hi, dflt = GENE_SPACE[gene]
        values = value_grid(lo, hi, dflt, args.values)
        for v, out in zip(values, sweep_files(gene, values, args.root)):
            cmd = build_command(gene, v, out, args.seeds, args.jobs)
            if os.path.exists(_abs(out)) and not args.force:
                print("skip (exists): %s" % out)
                skipped += 1
                continue
            print(("DRY-RUN " if args.dry_run else "RUN ") + " ".join(cmd))
            if args.dry_run:
                continue
            os.makedirs(os.path.dirname(_abs(out)), exist_ok=True)
            rc = subprocess.call(cmd, cwd=ROOT_DIR)
            if rc != 0 or not os.path.exists(_abs(out)):
                print("FAILED (exit %s): %s" % (rc, out), file=sys.stderr)
                failed += 1
            else:
                ran += 1
    print("done: ran %d, skipped %d, failed %d" % (ran, skipped, failed))
    return 1 if failed else 0


def gene_rows(base, gene, values, root, n_boot):
    """Returns (rows, missing_values) for one gene; rows are deltas of each sweep file vs the pooled base."""
    rows, missing = [], []
    for v, path in zip(values, sweep_files(gene, values, root)):
        if not os.path.exists(_abs(path)):
            missing.append(v)
            continue
        prs = ce.paired(base, ce.load_eval(_abs(path)))
        res = ce.analyse(prs, ["fitness", "swat_kia", "win", "rooms_cleared"], n_boot)
        rows.append({
            "value": v, "n": len(prs),
            "fit_mean": res["fitness"]["mean"], "fit_lo": res["fitness"]["lo"], "fit_hi": res["fitness"]["hi"],
            "kia_mean": res["swat_kia"]["mean"], "kia_lo": res["swat_kia"]["lo"], "kia_hi": res["swat_kia"]["hi"],
            "win_mean": res["win"]["mean"], "rooms_mean": res["rooms_cleared"]["mean"],
        })
    return rows, missing


def cmd_report(args):
    base = ce.merge_runs([ce.load_eval(_abs(p)) for p in args.base.split(",") if p.strip()])
    lines = ["# Sweep report", "", "Base: `%s`  (runs: %d, seeds: %d)" % (
        args.base, base.get("runs", 1), len(base.get("matches", []))), "", "noise threshold: %g" % args.noise, ""]
    summary = []
    for gene in _gene_list(args.genes):
        lo, hi, dflt = GENE_SPACE[gene]
        values = value_grid(lo, hi, dflt, args.values)
        rows, missing = gene_rows(base, gene, values, args.root, args.boot)
        lines.append("## %s  (range %g-%g, default %g)" % (gene, lo, hi, dflt))
        lines.append("")
        if missing:
            lines.append("missing: %s" % ", ".join(fmt_value(v) for v in missing))
            lines.append("")
        if not rows:
            summary.append((gene, "missing", "-"))
            continue
        lines.append("| value | Δfitness [CI] | ΔKIA [CI] | Δwin | Δrooms |")
        lines.append("|---|---|---|---|---|")
        for r in rows:
            lines.append("| %s | %+.1f [%+.1f, %+.1f] | %+.2f [%+.2f, %+.2f] | %+.3f | %+.2f |" % (
                fmt_value(r["value"]), r["fit_mean"], r["fit_lo"], r["fit_hi"],
                r["kia_mean"], r["kia_lo"], r["kia_hi"], r["win_mean"], r["rooms_mean"]))
        cls = classify(rows, args.noise)
        best = max(rows, key=lambda r: r["fit_mean"])
        lines += ["", "→ %s" % cls, ""]
        summary.append((gene, cls, "%s (%+.1f)" % (fmt_value(best["value"]), best["fit_mean"])))
    lines += ["## Summary", "", "| gene | class | best value (Δfitness) |", "|---|---|---|"]
    lines += ["| %s | %s | %s |" % s for s in summary]
    text = "\n".join(lines) + "\n"
    if args.out:
        os.makedirs(os.path.dirname(_abs(args.out)) or ".", exist_ok=True)
        with open(_abs(args.out), "w", encoding="utf-8") as f:
            f.write(text)
        print("wrote %s" % args.out)
    else:
        sys.stdout.buffer.write(text.encode("utf-8"))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description="Doctrine gene sensitivity sweep.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--genes", default="")
    r.add_argument("--values", type=int, default=5)
    r.add_argument("--seeds", type=int, default=30)
    r.add_argument("--jobs", type=int, default=6)
    r.add_argument("--root", default=DEFAULT_SWEEP_ROOT)
    r.add_argument("--force", action="store_true")
    r.add_argument("--dry-run", action="store_true")
    p = sub.add_parser("report")
    p.add_argument("--base", required=True)
    p.add_argument("--genes", default="")
    p.add_argument("--values", type=int, default=5)
    p.add_argument("--root", default=DEFAULT_SWEEP_ROOT)
    p.add_argument("--noise", type=float, default=DEFAULT_NOISE)
    p.add_argument("--boot", type=int, default=2000)
    p.add_argument("--out", default=None)
    args = ap.parse_args(argv)
    return cmd_run(args) if args.cmd == "run" else cmd_report(args)


if __name__ == "__main__":
    sys.exit(main())
