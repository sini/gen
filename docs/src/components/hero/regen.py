#!/usr/bin/env python3
"""Regenerate the hero's data: run every query in queries.json against its fixture, and write
each output, exactly as `nix eval --json` prints it, to out/<name>.json. Then write out/delta.json,
the set difference between the two facts outputs.

The fixtures import gen's hub by URL. Here that import is answered with the hub at HUB, its own
flake.lock with only the members in RELOCK relocked, so the outputs come from a pinned gen whose
inspection API is final. Drop RELOCK once the hub's lock carries those revisions.

Each evaluation runs under a 12 GiB memory cap. Exit 137 is reported and stops the run.

    python3 -I docs/src/components/hero/regen.py
"""
import difflib, json, pathlib, shutil, subprocess, sys, tempfile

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

GEN = "https://github.com/sini/gen"
HUB = "d503cb5017b49d5ddb6bdc4d05fa0e9573c4f13a"
RELOCK = {
    "gen-inspect": {"lastModified": 1798070678, "narHash": "sha256-gOlEqOvuw/j+Z3szYhShX07nhsvwAz0nbCfekSuNEJY=",
                    "owner": "sini", "repo": "gen-inspect", "rev": "bcbd0b80ada7ad9c0b22bf128a71eea3f062cbf5", "type": "github"},
}

with tempfile.TemporaryDirectory() as tmp:
    hub = pathlib.Path(tmp) / "gen"
    src = run("hub", ["nix", "eval", "--raw", "--expr", f'(builtins.fetchGit {{ url = "{GEN}"; rev = "{HUB}"; }}).outPath'])
    shutil.copytree(src, hub, copy_function=shutil.copyfile)
    lock = json.loads((hub / "flake.lock").read_text())
    for name, locked in RELOCK.items():
        if lock["nodes"][name]["locked"].keys() != locked.keys():
            sys.exit(f"{name}: the hub's lock records it differently; relock by hand")
        lock["nodes"][name]["locked"] = locked
    (hub / "flake.lock").chmod(0o644)
    (hub / "flake.lock").write_text(json.dumps(lock, indent=2) + "\n")
    (out / "source.json").write_text(json.dumps({"gen": HUB, **{n: l["rev"] for n, l in RELOCK.items()}}) + "\n")

    # The fixture, with its one fetch of gen answered by that hub.
    def fixture(file):
        return (f'scopedImport {{ builtins = builtins // {{ fetchGit = url: if url == "{GEN}" then {hub} '
                f'else throw ("regen: unexpected fetchGit " + url); }}; }} {here / file}')

    for q in json.loads((here / "queries.json").read_text()):
        text = run(q["name"], ["nix", "eval", "--impure", "--json", "--expr", fixture(q["file"]), "--apply", q["apply"]])
        (out / f"{q['name']}.json").write_text(text)
        print(f"{q['name']}: {len(text)} bytes")

# What the change did to the graph: the exact set difference between the two facts outputs.
def facts(name):
    f = json.loads((out / f"{name}.json").read_text())
    return {n["id"] for n in f["nodes"]}, {(e["label"], e["src"], e["dst"], e["hasRule"], e["hasDeclaration"]) for e in f["edges"]}
(bn, be), (an, ae) = facts("before-facts"), facts("after-facts")
edge = lambda e: {"label": e[0], "src": e[1], "dst": e[2], "hasRule": e[3], "hasDeclaration": e[4]}
delta = {
    "nodes": {"before": len(bn), "after": len(an), "removed": sorted(bn - an), "added": sorted(an - bn)},
    "edges": {"before": len(be), "after": len(ae), "unchanged": len(be & ae),
              "removed": [edge(e) for e in sorted(be - ae)], "added": [edge(e) for e in sorted(ae - be)]},
}
(out / "delta.json").write_text(json.dumps(delta, indent=1) + "\n")
print(f"delta: {len(be - ae)} removed, {len(ae - be)} added, {len(be & ae)} unchanged")
