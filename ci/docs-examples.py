#!/usr/bin/env python3
"""Check the checked transcripts and inventory every other article fence.

The acceptance command, from a checkout of this repository:

    nix run ./ci#docs-examples                     # every checked transcript
    nix run ./ci#docs-examples -- --page features/graphs
    nix run ./ci#docs-examples -- --changed-since origin/main

The app sets DOCS_NIX to the upstream Nix that ci/flake.lock pins as gen-harness's
`nix-upstream` input (`packages.<system>.nix-cli`) and DOCS_NIX_VERSION to the first
line of its --version output, then runs this script with the ci lock's python3. Run
directly, the script needs both variables set by hand.

CHECKED TRANSCRIPTS. A fence is checked when PILOT names it (slug -> the `title` of
a `nix` fence) and the next fence is a `console` transcript that starts with
`$ nix eval --impure --json --file <name>`. The rest of the transcript is the
expected output, compared as canonical JSON: values, types and keys count, key
order and whitespace do not, and a key printed twice is refused. The fence must reach the hub through exactly one input:
`builtins.getFlake "github:sini/gen"` (the flake form) or
`builtins.fetchGit "https://github.com/sini/gen"` (the non-flake form), and no other
getFlake or fetchGit. The checker substitutes the hub at its committed HEAD for it (a
`git+file` flake reference, or a fetchGit of the checkout with that `rev`) and
evaluates the source with `--option pure-eval true`, passed by `--expr`, so the only
inputs a fence can reach are the hub's pinned ones; an unpinned fetch is refused by
the evaluator. The reader's command keeps `--impure --file`.

PINS. The evaluator's version line must equal DOCS_NIX_VERSION and must name the
`original.ref` of the `nix-upstream` node in ci/flake.lock, so the lock is the one
place the version is written. The hub's library inputs are its flake.lock, reached
through the substituted hub input at a committed revision; uncommitted library
changes are refused. The evaluation is offline, so the locked inputs must already
be in the store (`nix flake archive` fetches them).

SELECTION. With no option every checked transcript is evaluated. With
`--changed-since <rev>` they are all evaluated when a hub-source path (HUB_SOURCE)
changed since that revision, or when the content of any checked fence or its
transcript did, and none are evaluated otherwise. A fence is compared by content, not
position, so a prose edit selects nothing wherever it sits. Before selecting, the
option refuses a hub source outside docs/ and ci/ that differs on disk from HEAD, the
revision evaluated (the ci flake and this script are read from disk, as the drafts are).
`--page` narrows either.

INVENTORY. Every other fence has exactly one row in ci/docs-examples.pending:
`<slug> <sha256 of info string, newline and body> <class>`, sorted. The body
includes its final newline, and duplicate fences take one row each. Pending means
untested, manual means separately reviewed and held means awaiting a decision.
None of the three is a pass: only a matched transcript is. The census runs on every
invocation and fails on a fence with no row or a row with no fence. Held fences,
and every changed fence the selection reports, are listed as NOT evaluated.

A census failure, or a refusal before evaluation (the evaluator, the lock, uncommitted
library source), exits 1 with its message. Every other run ends with
`checked: S selected, M matched, F failed | census: P pending, K manual, H held`
and exits 0 when nothing failed, 1 when a check failed and 137 when an evaluation ran
out of memory (never retried).
"""

import argparse
import difflib
import json
import os
import re
import subprocess
import sys
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs/src/content/docs"
INVENTORY = ROOT / "ci/docs-examples.pending"
CI_LOCK = ROOT / "ci/flake.lock"
PILOT = {
    "features/aspects": ("webserver-aspects.nix",),
    "features/configuration": (
        "ssh-port.nix",
        "hostname.nix",
        "firewall-settings.nix",
    ),
    "features/evaluation": ("platform-attributes.nix",),
    "features/graphs": ("platform-graph.nix", "prod-webservers.nix"),
    "features/incremental": ("warm-edit.nix",),
    "features/registries": ("hosts-and-admins.nix",),
    "features/rules": ("platform-acl.nix", "roles.nix"),
    "understand/argument-injection": ("monitoring.nix", "service.nix"),
    "understand/features": ("features.nix",),
    "understand/graph": ("fleet.nix",),
    "understand/on-demand": ("domains.nix",),
    "understand/rules": ("access.nix", "primary.nix"),
}
# Every fence reads the whole hub through its one hub input, so a change to any of these
# selects every checked transcript. ci/flake.lock pins the evaluator and ci/flake.nix
# resolves it for the app, so a change there can move a result as a library edit can.
HUB_SOURCE = (
    "flake.lock",
    "flake.nix",
    "default.nix",
    "lib/",
    "flakeModules/",
    "ci/docs-examples.py",
    "ci/flake.lock",
    "ci/flake.nix",
)
HUB_FLAKE = 'builtins.getFlake "github:sini/gen"'
HUB_GIT = 'builtins.fetchGit "https://github.com/sini/gen"'


@dataclass(frozen=True)
class Fence:
    slug: str
    line: int
    info: str
    body: str

    @property
    def key(self):
        return self.slug, sha256((self.info + "\n" + self.body).encode()).hexdigest()

    def __str__(self):
        return f"{self.slug}:{self.line}"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def fences(slug, text):
    lines = enumerate(text.splitlines(keepends=True), 1)
    for number, line in lines:
        opening = re.fullmatch(r"(`{3,}|~{3,})(.*)", line.strip())
        if not opening:
            if re.match(r"\s*(?:>|[-*+]|\d+\.)\s*(?:`{3}|~~~)", line):
                raise ValueError(f"{slug}:{number}: unsupported nested fence")
            continue
        marker, info = opening.groups()
        body = []
        for _, line in lines:
            end = line.strip()
            if len(end) >= len(marker) and not end.strip(marker[0]):
                yield Fence(slug, number, info.strip(), "".join(body))
                break
            body.append(line)
        else:
            raise ValueError(f"{slug}:{number}: unclosed fence")


def split(slug, text):
    """The checked cases of one page, keyed by name, and its other fences."""
    cases = {}
    others = []
    blocks = iter(fences(slug, text))
    for block in blocks:
        title = re.fullmatch(r'nix title="(.+)"', block.info)
        name = title and title.group(1)
        if name not in PILOT.get(slug, ()):
            others.append(block)
            continue
        if name in cases:
            raise ValueError(f"{block}: duplicate {name}")
        transcript = next(blocks, None)
        command = f"$ nix eval --impure --json --file {name}\n"
        if (
            not transcript
            or transcript.info != "console"
            or not transcript.body.startswith(command)
        ):
            raise ValueError(f"{block}: expected console transcript for {name}")
        cases[name] = block, transcript.body.removeprefix(command)
    return cases, others


def page_slug(page):
    return page.relative_to(DOCS).with_suffix("").as_posix()


def discover():
    cases = {}
    others = []
    for page in sorted(DOCS.rglob("*")):
        if page.suffix not in (".md", ".mdx"):
            continue
        slug = page_slug(page)
        page_cases, page_others = split(slug, page.read_text())
        cases.update({(slug, name): case for name, case in page_cases.items()})
        others += page_others
    missing = {(slug, name) for slug, names in PILOT.items() for name in names}
    missing -= cases.keys()
    if missing:
        raise ValueError(f"missing checked examples: {sorted(missing)}")
    return cases, others


def census(others):
    """Every other fence against its inventory row: the row classes and their counts."""
    rows = INVENTORY.read_text().splitlines()
    if rows != sorted(rows):
        raise ValueError(f"{INVENTORY} must be sorted")
    expected = Counter()
    kinds = {}
    classes = Counter()
    for row in rows:
        slug, digest, kind = row.split()
        if kind not in ("manual", "pending", "held"):
            raise ValueError(f"unknown inventory class: {row}")
        expected[slug, digest] += 1
        kinds.setdefault((slug, digest), kind)
        classes[kind] += 1
    issues = []
    for block in others:
        if expected[block.key]:
            expected[block.key] -= 1
        else:
            issues.append(f"{block}: unclassified fence {block.key[1]}")
    for slug, digest in expected.elements():
        issues.append(f"{slug}: missing or changed fence {digest}")
    if issues:
        raise ValueError("census:\n" + "\n".join(issues))
    return kinds, classes


def pinned_version():
    """The `original.ref` of gen-harness's nix-upstream input in ci/flake.lock."""
    lock = json.loads(CI_LOCK.read_text())
    nodes = lock["nodes"]
    node = lock["root"]
    for edge in ("gen-harness", "nix-upstream"):
        target = nodes[node].get("inputs", {}).get(edge)
        if not isinstance(target, str):
            raise ValueError(f"{CI_LOCK}: no locked `{edge}` node under `{node}`")
        node = target
    ref = nodes[node].get("original", {}).get("ref")
    if not ref:
        raise ValueError(f"{CI_LOCK}: node `{node}` records no original.ref")
    return ref


def evaluator():
    binary = Path(os.environ.get("DOCS_NIX", ""))
    want = os.environ.get("DOCS_NIX_VERSION")
    if not binary.is_absolute() or not want:
        raise ValueError("set DOCS_NIX (absolute) and DOCS_NIX_VERSION")
    binary = binary.resolve(strict=True)
    version = subprocess.check_output([binary, "--version"], text=True).partition("\n")[
        0
    ]
    if version != want:
        raise ValueError(f"{binary}: expected {want}, got {version}")
    pin = pinned_version()
    if version != f"nix (Nix) {pin}":
        raise ValueError(
            f"evaluator/lock disagreement: {binary} reports {version!r},"
            f" ci/flake.lock pins nix-upstream {pin}"
        )
    print(binary, version)
    return binary


def clean_hub():
    """Refuse a tree whose evaluated hub (HEAD) is not the hub on disk."""
    untracked = git("ls-files", "--others", "--exclude-standard", "--", "docs", "ci")
    if untracked:
        raise ValueError(f"untracked files in docs/ or ci/:\n{untracked}")
    if git(
        "status",
        "--porcelain",
        "--untracked-files=no",
        "--",
        ".",
        ":(exclude)docs",
        ":(exclude)ci",
    ):
        raise ValueError("commit library changes before checking the locked hub")


def hub():
    clean_hub()
    rev = git("rev-parse", "HEAD")
    print(
        "hub",
        rev,
        "flake.lock sha256",
        sha256((ROOT / "flake.lock").read_bytes()).hexdigest(),
    )
    # A shallow clone (a CI checkout) is fetched only when the reference says so.
    return rev, git("rev-parse", "--is-shallow-repository") == "true"


def content(case):
    """A checked case without its position: prose moved above a fence changes no content."""
    if case is None:
        return None
    block, printed = case
    return block.info, block.body, printed


def changes(base, cases, others):
    """Whether the checked transcripts are selected, and the changed fences that are not."""
    commit = git("rev-parse", "--verify", "--end-of-options", base + "^{commit}")
    # The base revision against the working tree, as it is on disk.
    paths = [p for p in git("diff", "--name-only", "-z", commit, "--").split("\0") if p]
    hub_paths = [p for p in paths if p in HUB_SOURCE or p.startswith(HUB_SOURCE)]
    triggered = bool(hub_paths)
    for p in hub_paths:
        print(f"{p}: hub source changed since {base}")
    changed_others = []
    prefix = DOCS.relative_to(ROOT).as_posix() + "/"
    for p in paths:
        if not p.startswith(prefix) or Path(p).suffix not in (".md", ".mdx"):
            continue
        slug = page_slug(ROOT / p)
        listed = subprocess.run(
            ["git", "ls-tree", "--name-only", commit, "--", p],
            cwd=ROOT,
            capture_output=True,
            check=True,
            text=True,
        ).stdout.strip()
        # A page new since the base has no base copy: every fence on it is new.
        text = (
            subprocess.check_output(
                ["git", "show", f"{commit}:{p}"], cwd=ROOT, text=True
            )
            if listed
            else ""
        )
        base_cases, base_others = split(slug, text)
        for name in PILOT.get(slug, ()):
            if (slug, name) in cases and content(cases[slug, name]) != content(
                base_cases.get(name)
            ):
                print(
                    f"{cases[slug, name][0]}: checked fence {name} changed since {base}"
                )
                triggered = True
        before = Counter(block.key for block in base_others)
        for block in others:
            if block.slug != slug:
                continue
            if before[block.key]:
                before[block.key] -= 1
            else:
                changed_others.append(block)
    return triggered, changed_others


def canonical(text, side):
    """`text` as canonical JSON lines. A repeated key is refused: Nix never prints one, and
    json.loads would keep the last, so a transcript printing a stale value above the right
    one would otherwise match."""

    def unique(pairs):
        seen = set()
        for key, _ in pairs:
            if key in seen:
                raise ValueError(f"duplicate key {key!r} in the {side} JSON")
            seen.add(key)
        return dict(pairs)

    parsed = json.loads(text, object_pairs_hook=unique)
    return json.dumps(parsed, sort_keys=True, indent=2).splitlines()


def check(binary, hub, block, printed, timeout=60):
    rev, shallow = hub
    inputs = block.body.count("builtins.getFlake") + block.body.count(
        "builtins.fetchGit"
    )
    if inputs != 1 or block.body.count(HUB_FLAKE) + block.body.count(HUB_GIT) != 1:
        raise ValueError(
            "unpinned input: expected exactly one hub input"
            f" ({HUB_FLAKE} or {HUB_GIT}) and no other getFlake or fetchGit"
        )
    # The flake form reads the hub at its committed revision; the fetchGit form fetches that
    # same revision, so both are pinned and both pass pure evaluation.
    url = "git+" + ROOT.as_uri() + "?rev=" + rev + ("&shallow=1" if shallow else "")
    pinned = "builtins.fetchGit { url = %s; rev = %s;%s }" % (
        json.dumps(ROOT.as_uri()),
        json.dumps(rev),
        " shallow = true;" if shallow else "",
    )
    source = block.body.replace(HUB_FLAKE, "builtins.getFlake " + json.dumps(url))
    source = source.replace(HUB_GIT, pinned)
    result = subprocess.run(
        [
            binary,
            "eval",
            "--offline",
            "--no-use-registries",
            "--option",
            "pure-eval",
            "true",
            "--json",
            "--expr",
            source,
        ],
        env={
            **os.environ,
            "NIX_PATH": "",
            "NIX_CONFIG": os.environ.get("NIX_CONFIG", "") + "\nbuilders =",
        },
        capture_output=True,
        check=False,
        text=True,
        timeout=timeout,
    )
    if result.returncode in (-9, 137):
        raise SystemExit(137)
    if result.returncode:
        label = "evaluation exited"
        if "in pure evaluation mode" in result.stderr:
            label = "unpinned input refused by pure evaluation; evaluation exited"
        raise ValueError(f"{label} {result.returncode}\n{result.stderr}")
    diff = list(
        difflib.unified_diff(
            canonical(printed, "printed"),
            canonical(result.stdout, "evaluated"),
            "printed",
            "evaluated",
            lineterm="",
        )
    )
    if diff:
        raise ValueError("transcript mismatch\n" + "\n".join(diff))


def notice(text):
    print(text)
    if os.environ.get("GITHUB_ACTIONS") == "true":
        print(f"::notice title=docs-examples::{text}")


def main():
    # One stream order in a log: a failure on stderr lands after the lines that led to it.
    sys.stdout.reconfigure(line_buffering=True)
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--page", choices=sorted(PILOT))
    parser.add_argument(
        "--changed-since",
        metavar="REV",
        help="evaluate only if a checked fence or hub source changed since REV",
    )
    parser.add_argument(
        "--timeout", type=int, default=60, help="seconds per evaluation (default: 60)"
    )
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    cases, others = discover()
    kinds, classes = census(others)
    tally = (
        f"census: {classes['pending']} pending, {classes['manual']} manual,"
        f" {classes['held']} held"
    )
    for block in others:
        if kinds[block.key] == "held":
            notice(f"{block}: held, NOT evaluated")
    triggered = True
    if args.changed_since:
        # Selection diffs the base against the tree on disk while evaluation reads HEAD, so the
        # two must agree before anything is selected: a committed library change reverted on
        # disk would otherwise select nothing while HEAD's hub fails.
        clean_hub()
        triggered, changed_others = changes(args.changed_since, cases, others)
        for block in changed_others:
            notice(f"{block}: changed, NOT evaluated ({kinds[block.key]})")
    selected = {
        key: case
        for key, case in cases.items()
        if triggered and (not args.page or args.page == key[0])
    }
    matched = failed = 0
    if selected:
        binary, revision = evaluator(), hub()
        for (slug, name), (block, printed) in selected.items():
            try:
                check(binary, revision, block, printed, args.timeout)
                print(f"{block}: matched")
                matched += 1
            except (ValueError, subprocess.TimeoutExpired) as exc:
                print(f"{block}: {exc}", file=sys.stderr)
                failed += 1
    elif args.changed_since:
        print(f"no checked fence and no hub source changed since {args.changed_since}")
    print(
        f"checked: {len(selected)} selected, {matched} matched, {failed} failed | {tally}"
    )
    return int(failed > 0)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as exc:
        sys.exit(f"docs-examples: {exc}")
