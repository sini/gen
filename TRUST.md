# gen — Trust

Why the gen ecosystem's claims are checkable, and where each check lives. For what gen is and what it
provides, start at [README.md](README.md).

gen asks you to write modules that a separate evaluator resolves. That is a real transfer of trust,
and it is answered with artifacts rather than assurances: every claim below re-runs from a command,
against a frozen reference, with a described failure mode. This page is the map. The per-proof
inventory is [VALIDATION.md](VALIDATION.md); the measured numbers are [BENCHMARKS.md](BENCHMARKS.md);
the harness rationale and threshold policy are in [`ci/README.md`](ci/README.md).

The ecosystem stands on three proof axes, each with public, CI-enforced artifacts.

## Correctness

[VALIDATION.md](VALIDATION.md) is the full inventory: every claim paired with the command that
re-runs it and the way it fails.

The load-bearing proof is the **byte-parity oracle** `rehost-den-parity` (`nix flake check ./ci`). It
holds the pure stack — gen-prelude → gen-types → gen-merge → the re-hosted gen-schema — byte-identical
to the frozen nixpkgs stack it replaced over the instance key sets and every non-identity field, by
running den's actual registry shape through both stacks. The `id_hash` is the one **excluded axis**:
gen-schema re-minted the identity encoding by design ruling (ADR-0016) and no forward golden pin can
carry it, so identity is held by a teeth arm on the pure engine — with a seeded control firing in the
same run — and by gen-schema's own identity suite, rather than against the frozen witness. The oracle
carries **mutation teeth**: a perturbed host `addr` must move that instance's `id_hash` and leave its
untouched sibling's standing, so "identical" cannot hold vacuously through a shared throw — without
teeth, two stacks failing the same way would read as agreement. The exclusion concedes no minting
either: `id_hash` is still forced on both engines, so an engine that stopped producing one fails loudly
on the missing attribute rather than passing narrowly. The reference side is pinned at the last
pre-re-host revision and driven through a pinned `github:nix-community/nixpkgs.lib`. Design detail:
[`ci/README.md`](ci/README.md).

A frozen reference keeps the **bar** from drifting, but it cannot follow a **subject** that moves by
design ruling — and the aspect grammar does. So the sibling oracle over that grammar
(`rehost-byte-parity`, retired 2026-08-13) was **not** replaced by a re-pinned equivalent, and the
promise it carried — **module system compatibility**, the property anyone migrating from nixpkgs
modules relies on — stood for eight days enforced by nothing. ★ **The promise stood; what had lapsed
was its continuous enforcement.** Owner ruling, 2026-08-13: the promises the oracle held stand and
*"don't need to hold at every gate"*, and the oracle is rebuilt *"so we can make the same
guarantees"* — the same ones, re-established rather than renegotiated.

★★ **THE ENFORCEMENT IS BACK FOR THE MODULE-SYSTEM CORE, AND STILL ABSENT FOR THE ASPECT GRAMMAR —
the interval narrowed rather than closed.** The successor is the extracted harness ADR-0025 item 2
ordered, [`gen-differential`](https://github.com/sini/gen-differential), whose reference side is a
**parameter** rather than a frozen input, so a ruled grammar change registers as a **named
divergence** instead of a red. Its first consumer is wired: gen-merge's own CI holds its engine
against nixpkgs' across the shared grammar at two distinct substitution seams, with a seam-routed
identity control and mutation teeth that are both **shown seedable to fail** — a control that cannot
fail being indistinguishable from `true`. What remains unasserted is the **aspect-grammar** layer
specifically: that was the retired oracle's unique contribution over `rehost-den-parity`, it does not
live in gen-merge, and it awaits an instantiation that carries it. [VALIDATION.md](VALIDATION.md) §1
carries both halves — the core's command, and the aspect layer's still-empty cell.

Underneath sit the per-library nix-unit suites — the [gen-merge](https://github.com/sini/gen-merge)
byte-mode engine's 206 tests (at `9f20fb1`) and, before its dissolution (ADR-0031 F3), the
gen-flake terminal's 98 (at `f6295f4`) — that suite is now
orphaned as reference alongside the rest of that repo — measured by running the suites rather than
quoted; the revision is the anchor, so a reader checks out that exact rev and reproduces the count. VALIDATION §2 carries the whole
table with a revision per library. Alongside them sit the config-thunk deferral regression (den's
`__configThunk` markers ride the engine unforced and resolve byte-identically at the terminal) and
three migrated demos (gen-schema / gen-aspects / gen-vars) that byte-check whole small consumers across
engine bumps.

### The purity scanners

Each library repo carries `ci/tests/purity.nix` (gen-types names it `ci/tests/types-purity.nix`). The
test reads every `lib/**.nix` plus the root `flake.nix` / `default.nix`, strips comments, and asserts
zero occurrences of the nixpkgs tether tokens. `ci/` itself is out of scope — the test harness and the
oracle's reference side legitimately use `nixpkgs.lib`.

The token list is per library rather than uniform, because a library's own API names must stay legal:

- **The pure siblings** — gen-algebra, gen-assemble, gen-bind, gen-dispatch, gen-graph, gen-identity,
  gen-link, gen-memo, gen-program, gen-scope, gen-select, gen-types, gen-view, plus the orphaned
  gen-resolve — ban `lib.` outright, along with `nixpkgs`, the `{ lib }` / `{ lib,` parameter
  signatures, `evalModules` and `mkOption`. No `lib.` call of any kind survives there (gen-assemble,
  gen-program and gen-view each carry that exact six-token list verbatim in their own
  `ci/tests/purity.nix`). gen-resolve is named for the same reason the retired repositories are named
  below — its scanner still stands and still passes in its orphaned clone, and it is no longer a
  roster member or a hub input (ADR-0008 §4). gen-identity's scanner carries that same six-token list
  as its `forbiddenNixpkgs` half, then adds a second list no
  other member carries — `forbiddenSubstrate` bans every gen substrate identifier by name (`prelude`,
  `merge`, `algebra`, `schema`, `scope`, `graph`, `aspects`, `types`), because this library's claim is
  dependency-free rather than merely nixpkgs-lib-free (the one minting authority upstream of
  gen-schema, ADR-0016 ruling 5). That second list is a shape the bare-ban/enumerate-forms split does
  not otherwise name; it is recorded here as an addition to the bare-ban bucket rather than a third
  bucket, since the nixpkgs half is the unmodified bare-ban list.
- **The module-system libraries** — gen-aspects, gen-class, gen-delivery, gen-merge, gen-product,
  gen-schema, gen-settings, plus the retired gen-edge and gen-pipe — export their own `mkOption` /
  `mkMerge`, so a bare-token ban would reject their own surface. They enumerate the nixpkgs forms
  instead — `lib.types`, `lib.mkOption`, `lib.evalModules`, `evalModules`, `nixpkgs` and the
  `{ lib }` / `{ lib,` signatures, with `lib.mkMerge` and `lib.mkForce` added where the library has
  cause to. gen-delivery's own library source exports neither `mkOption` nor `mkMerge` — its
  `ci/tests/purity.nix` header states it takes no sanctioned nixpkgs boundary at all, so every file
  is strict — but its token list is built the same way as this bucket's rather than the bare-ban one:
  `lib.types`, `lib.mkOption`, `lib.mkMerge`, `lib.evalModules`, `evalModules`, `nixpkgs`, `{ lib }`,
  `{ lib,`, so it lands here by the shape of its scanner rather than by the bare-surface rationale.
  The two retired repositories are named because their scanners still stand and still pass in their
  archived clones — the claim is about what is enforced where, and archiving removed neither the
  scanner nor its result. Neither is a roster member or a hub input any longer (ADR-0010 §3).
- **gen-flake**, now orphaned as reference (ADR-0031 F3) — off the roster, not a hub input — tiered
  it: the module-system *call* tether was forbidden in every library file, wiring included, and the
  nixpkgs *import* tether was additionally forbidden in the strict pure core. Exactly one file,
  `lib/terminals.nix`, was excluded as the sanctioned boundary, and the classifier treated any file it
  did not recognise as strict — so a new pure file was guarded by default and the boundary could not
  widen by accident. The scanner still stands and still passes in the archived clone.

One roster library carries no scanner. **gen-prelude** needs none: it declares no flake inputs, so
nothing transitive can enter its lock and the flake structure is itself the proof. **gen-vars** is the
documented exception: it is deliberately `nixpkgs.lib`-tethered outside its bottom `pure/` tier, is not
part of the pure plane, and is off-roster. **gen-demand** left the roster with its scanner still
outstanding and will not gain one — its `lib/` was nixpkgs-lib-free by inspection and by its input list
(gen-prelude, gen-graph), but no check ever held that. The content that moved is covered: gen-scope's
scanner enumerates `lib/` with `builtins.readDir`, so the cascade modules came under it on arrival
without an edit to the scanner. ★ **That enumeration is one directory level — `lib/*.nix`, not
`lib/**.nix`** — so its totality is a property of `lib/` being flat (15 files today), not of the
scanner. A module added at `lib/sub/x.nix` would leave the scan silently, which is the failure mode
this section exists to rule out; a recursive walk is the by-construction answer and is gen-scope's
own work to spec.

gen-types additionally ships a teeth test, `test-detector-catches-injected-violation`, proving the
scanner actually fires on an injected violation rather than passing because it matches nothing.

## Performance

[BENCHMARKS.md](BENCHMARKS.md) reports evaluation-time cost against that same frozen nixpkgs stack,
**byte-parity-gated first** — a fast-but-wrong change cannot pass, whatever its timings say.

`nix run ./ci#perf-bench` measures every cell, then evaluates three gate families — all three on
deterministic evaluator counters, never on cpu: parity (every cell's digest matches across stacks),
ratio (the pure stack stays lighter on thunks and allocation at the largest workload),
and linearity (counters grow no worse than linearly across a ×4 size step — the net that caught an
O(k²) key-union bug). Every failing gate appends to a failure list and the run exits non-zero *after*
the full report is emitted, so a failing run still records everything it measured and you see all
breaches at once rather than only the first.

Two dedicated workloads run their own byte-and-reuse gates: `classShare`
([gen-class](https://github.com/sini/gen-class)'s tier-2 fixed-input path) and `overrideWarm`
(gen-merge's warm re-eval). Each is byte-gated against its full path and checked against its own
marginal and load thresholds in [BENCHMARKS.md](BENCHMARKS.md). The
exact thresholds are retuned in lockstep with engine changes and kept in one place —
[BENCHMARKS.md](BENCHMARKS.md) for the numbers, [`ci/README.md`](ci/README.md) for the update policy.

The
[3-way comparison](BENCHMARKS.md#3-way-real-flake-comparison--gen-lib-vs-flake-parts-vs-adios-flake)
puts the hub's `gen.lib` (the `gen-lib` column; formerly gen-flake, re-targeted at the hub
consolidation) head-to-head with flake-parts and adios-flake under
a drvPath-equivalence oracle (`nix run ./ci#flake-compare`, 15/15 byte-identical). Fleet-scale dedup
numbers are measured in a separate lab ([hola](https://github.com/sini/hola)) and frozen as gates; this
hub carries the arithmetic tooth over the committed baselines. `nix run ./ci#fleet-consistency`
re-derives each cited number from those baselines — pin agreement, saving arithmetic, digest ties, and
two floors — in seconds, with no fleet eval. Its `--selftest` mode corrupts a *copy* of a baseline (a
counter, then a floor) and asserts each corruption fails, so the roster is proven to have teeth without
touching the committed files.

## Observability

The surface nixpkgs `evalModules` cannot offer. Historically
gen-flake v1 exposed provenance (which module set each option, at
what priority), a diff between two composes, and a memoization decision trace — powered by
[gen-merge](https://github.com/sini/gen-merge)'s always-on provenance channel and its warm re-eval, with
[gen-class](https://github.com/sini/gen-class) carrying the class-share mechanism den-hoag consumes.
gen-flake dissolved (ADR-0031 F3): the trace arm is now gen-memo's `warmTrace`/`warmAdmits`, and
`diff.nix` stays in the orphaned repo as reference (a named input to gen-memo's failure-attribution
spec).

Every one of these surfaces is asserted in tests (VALIDATION §2), including the tooth that the
provenance channel forces only its own records and never the config values, and the adversarial
lying-marker test pinning that the engine trusts `pureModule` as a caller precondition and a falsely
marked module stale-splices and diverges from a cold run. The channel's engine cost is measured rather than assumed — the
BENCHMARKS engine-cost note reports it at +3.7–6.3% pure-side thunks, a channel paid for once up front
rather than per item.

## Re-running it

From this hub's root:

```bash
nix flake check ./ci           # the two byte-parity oracles + treefmt
nix run ./ci#perf-bench        # parity + ratio + linearity gates
nix run ./ci#flake-compare     # 3-way drvPath equivalence (15/15)
nix run ./ci#fleet-consistency # cited fleet numbers vs their own arithmetic
```

Per library — clone the repo and, from its root, `nix develop ./ci --command ci` for the guarded
suite and its count. A single sub-proof runs directly, e.g. `nix develop ./ci --command ci purity`.
The bare forms — `nix flake check ./ci`, `nix develop ./ci -c nix-unit --flake ./ci#tests` — are
unguarded, blind to an untracked cell: they read a git-filtered copy of the tree. The full library set with revisions and test
counts is [VALIDATION §2](VALIDATION.md#2-per-library-unit-suites).
