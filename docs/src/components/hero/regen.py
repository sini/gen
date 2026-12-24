#!/usr/bin/env python3
"""Regenerate the hero's data: run every query in queries.json against its fixture, and write
each output, exactly as `nix eval --json` prints it, to out/<name>.json. Then write out/delta.json,
the set difference between the two facts outputs.

Each evaluation runs under a 12 GiB memory cap. Exit 137 is reported and stops the run.

    python3 -I docs/src/components/hero/regen.py
"""
import difflib, json, pathlib, subprocess, sys

here = pathlib.Path(__file__).resolve().parent
out = here / "out"
out.mkdir(exist_ok=True)

# The changed version may differ from fleet.nix only in its title line and in `maintenance`.
before = (here / "fleet.nix").read_text().splitlines()
after = (here / "fleet-maintenance.nix").read_text().splitlines()
changed = [l for l in difflib.ndiff(before, after) if l[:2] in ("- ", "+ ")]
allowed = [l for l in changed if l[2:].startswith("# The fleet") or l[2:].strip().startswith("maintenance = [")]
if changed != allowed or len(changed) != 4:
    sys.exit("fleet-maintenance.nix differs from fleet.nix beyond its title and `maintenance`:\n" + "\n".join(changed))

def run(name, cmd):
    r = subprocess.run(["systemd-run", "--user", "--scope", "-q", "-p", "MemoryMax=12G", "timeout", "900", *cmd],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stderr, file=sys.stderr)
        sys.exit(f"{name}: exit {r.returncode}" + (" (memory cap: a finding, do not re-run uncapped)" if r.returncode == 137 else ""))
    return r.stdout

# The fixture fetches gen's default branch, so record the revision these outputs came from.
(out / "source.json").write_text(run("source", ["nix", "eval", "--impure", "--json", "--expr",
    '{ gen = (builtins.fetchGit "https://github.com/sini/gen").rev; }']))

for q in json.loads((here / "queries.json").read_text()):
    text = run(q["name"], ["nix", "eval", "--json", "--file", str(here / q["file"]), "--apply", q["apply"]])
    (out / f"{q['name']}.json").write_text(text)
    print(f"{q['name']}: {len(text)} bytes")

# What the change did to the graph: the exact set difference between the two facts outputs.
def facts(name):
    f = json.loads((out / f"{name}.json").read_text())
    return {n["id"] for n in f["nodes"]}, {(e["label"], e["src"], e["dst"], e["origin"]) for e in f["edges"]}
(bn, be), (an, ae) = facts("before-facts"), facts("after-facts")
edge = lambda e: {"label": e[0], "src": e[1], "dst": e[2], "origin": e[3]}
delta = {
    "nodes": {"before": len(bn), "after": len(an), "removed": sorted(bn - an), "added": sorted(an - bn)},
    "edges": {"before": len(be), "after": len(ae), "unchanged": len(be & ae),
              "removed": [edge(e) for e in sorted(be - ae)], "added": [edge(e) for e in sorted(ae - be)]},
}
(out / "delta.json").write_text(json.dumps(delta, indent=1) + "\n")
print(f"delta: {len(be - ae)} removed, {len(ae - be)} added, {len(be & ae)} unchanged")
