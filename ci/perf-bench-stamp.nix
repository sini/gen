# `checks.perf-bench-stamp` — the committed PERF-BENCH block in BENCHMARKS.md opens on a well-formed
# report stamp (hub commit, UTC date, evaluator version), or on the one legacy marker for the report
# that predates the stamp (landed in aab7bac on 2026-10-12), above that report's exact body: an edited
# figure under the legacy marker reds.
#
# ★ PROVENANCE ONLY, NEVER FRESHNESS. The check reads the stamp's shape. It does not run the bench,
# does not compare a figure with a fresh run, and does not fail a report for being old: benchmarks stay
# dated and non-gating, and an ordinary docs edit never depends on a benchmark rerun (ruling
# 2026-12-24). A newer report replaces the stamp through `nix run ./ci#perf-bench -- --update`.
#
# ★ THE WRITER IS ARMED IN THE SAME BUILD. `perf-bench-stamp.sh selftest` runs the splice `--update`
# runs on a fixture document and fixture report, then the check over the result and over seeded
# defects (a deleted stamp, a 39-hex commit, an impossible date, an empty evaluator, a moved stamp, a
# second stamp, a second block, a legacy marker with other provenance or above an edited body). Any
# arm that reads otherwise reds this check before the committed file is read.
#
# Only BENCHMARKS.md's text enters the derivation, with its store context dropped, so the check
# rebuilds when that file changes and not on every commit to the hub.
{ self, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      doc = pkgs.writeText "BENCHMARKS.md" (
        builtins.unsafeDiscardStringContext (builtins.readFile "${self.sourceInfo.outPath}/BENCHMARKS.md")
      );
    in
    {
      checks.perf-bench-stamp = pkgs.runCommand "perf-bench-stamp" { } ''
        echo "── perf-bench-stamp: selftest ──"
        ${pkgs.runtimeShell} ${./perf-bench-stamp.sh} selftest || {
          echo "PERF-BENCH STAMP INSTRUMENT BROKEN — the writer or the check read a fixture arm otherwise than expected (above)" >&2
          exit 1
        }
        echo "── perf-bench-stamp: BENCHMARKS.md ──"
        rc=0
        ${pkgs.runtimeShell} ${./perf-bench-stamp.sh} check ${doc} > report.txt || rc=$?
        cat report.txt
        if [ "$rc" -ne 0 ]; then
          echo "PERF-BENCH STAMP MISSING OR MALFORMED (exit $rc) — the block in BENCHMARKS.md must open on the line \`nix run ./ci#perf-bench -- --update BENCHMARKS.md\` writes, or on the legacy marker" >&2
          exit 1
        fi
        cp report.txt "$out"
      '';
    };
}
