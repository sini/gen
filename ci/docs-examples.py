#!/usr/bin/env python3
"""Check the checked transcripts and inventory every other article fence.

Set DOCS_NIX to an absolute executable and DOCS_NIX_VERSION to the expected
first line of its --version output. Run python3 ci/docs-examples.py with an
optional --page features/graphs. Use a checkout with committed library inputs
and a populated Nix store. Article drafts are read directly from disk.

For example, with the pinned evaluator installed in /opt/nix-2.36.0:

    export DOCS_NIX=/opt/nix-2.36.0/bin/nix
    export DOCS_NIX_VERSION='nix (Nix) 2.36.0'
    python3 ci/docs-examples.py --page features/graphs --timeout 90

The inventory records one row per non-pilot fence, including duplicates.
Hash the opening info string, a newline and the body (including its final
newline). Review changed rows individually. Pending means untested, manual
means separately reviewed and held means awaiting a decision. Only the
checked transcripts count as passing evaluations.
"""

import argparse
import difflib
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs/src/content/docs"
INVENTORY = ROOT / "ci/docs-examples.pending"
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


def fences(page):
    slug = page.relative_to(DOCS).with_suffix("").as_posix()
    lines = enumerate(page.read_text().splitlines(keepends=True), 1)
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


def discover():
    cases = {}
    others = []
    for page in sorted(DOCS.rglob("*")):
        if page.suffix not in (".md", ".mdx"):
            continue
        blocks = iter(fences(page))
        for block in blocks:
            title = re.fullmatch(r'nix title="(.+)"', block.info)
            name = title and title.group(1)
            if name not in PILOT.get(block.slug, ()):
                others.append(block)
                continue
            if (block.slug, name) in cases:
                raise ValueError(f"{block}: duplicate {name}")
            transcript = next(blocks, None)
            command = f"$ nix eval --impure --json --file {name}\n"
            if (
                not transcript
                or transcript.info != "console"
                or not transcript.body.startswith(command)
            ):
                raise ValueError(f"{block}: expected console transcript for {name}")
            cases[block.slug, name] = block, transcript.body.removeprefix(command)
    missing = {(slug, name) for slug, names in PILOT.items() for name in names}
    missing -= cases.keys()
    if missing:
        raise ValueError(f"missing checked examples: {sorted(missing)}")
    return cases, others


def census(others):
    rows = INVENTORY.read_text().splitlines()
    if rows != sorted(rows):
        raise ValueError(f"{INVENTORY} must be sorted")
    expected = Counter()
    classes = Counter()
    for row in rows:
        slug, digest, kind = row.split()
        if kind not in ("manual", "pending", "held"):
            raise ValueError(f"unknown inventory class: {row}")
        expected[slug, digest] += 1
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
        raise ValueError("\n".join(issues))
    print(
        f"{len(others)} other fences: {classes['pending']} pending, {classes['manual']} manual"
        f", {classes['held']} held"
    )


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
    print(binary, version)
    return binary


def hub():
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()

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
    rev = git("rev-parse", "HEAD")
    print(
        "hub",
        rev,
        "flake.lock sha256",
        sha256((ROOT / "flake.lock").read_bytes()).hexdigest(),
    )
    return "git+" + ROOT.as_uri() + "?rev=" + rev


def canonical(text):
    return json.dumps(json.loads(text), sort_keys=True, indent=2).splitlines()


def check(binary, url, name, block, printed, timeout=60):
    flake = 'builtins.getFlake "github:sini/gen"'
    git = 'builtins.fetchGit "https://github.com/sini/gen"'
    inputs = block.body.count("builtins.getFlake") + block.body.count("builtins.fetchGit")
    if inputs != 1 or block.body.count(flake) + block.body.count(git) != 1:
        raise ValueError("expected one hub input")
    base, _, rev = url.removeprefix("git+").partition("?rev=")
    pinned = "builtins.fetchGit { url = %s; rev = %s; }" % (json.dumps(base), json.dumps(rev))
    source = block.body.replace(flake, "builtins.getFlake " + json.dumps(url)).replace(
        git, pinned
    )
    with tempfile.TemporaryDirectory() as temp:
        file = Path(temp) / name
        file.write_text(source)
        result = subprocess.run(
            [
                binary,
                "eval",
                "--offline",
                "--no-use-registries",
                "--json",
                "--file",
                file,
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
        raise ValueError(f"evaluation exited {result.returncode}\n{result.stderr}")
    diff = list(
        difflib.unified_diff(
            canonical(printed),
            canonical(result.stdout),
            "printed",
            "evaluated",
            lineterm="",
        )
    )
    if diff:
        raise ValueError("\n".join(diff))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--page", choices=sorted(PILOT))
    parser.add_argument(
        "--timeout", type=int, default=60, help="seconds per evaluation (default: 60)"
    )
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    cases, others = discover()
    census(others)
    binary, url = evaluator(), hub()
    failed = False
    for (slug, name), (block, printed) in cases.items():
        if args.page and args.page != slug:
            continue
        try:
            check(binary, url, name, block, printed, args.timeout)
            print(f"{block}: matched")
        except (ValueError, subprocess.TimeoutExpired) as exc:
            print(f"{block}: {exc}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
