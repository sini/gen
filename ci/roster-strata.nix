# roster-strata — the canonical stack grouping as one JSON-able value, derived from the roster.
#
# The roster's `strata` declaration (lib/mkGenLibs.nix, published as `gen.lib.roster.strata`) is the
# ONE source of which layer each member belongs to. Every page that groups the libraries — the hub
# README's strata section, its library tables, the docs catalogue, the homepage stack map — restates
# that grouping in prose, and prose does not evaluate. This file is what those restatements are
# checked against (`ci/readme-strata.nix`, `ci/catalogue-roster.nix`), and the value a page generator
# imports:
#
#   nix eval --json './ci#checks.x86_64-linux.readme-strata.strata'
#
# It adds what the declaration does not carry: the order of the values and a display label for each,
# both written here, and the hub path each publishes, read off the flake's `lib`. The member →
# stratum map is read, never restated, so a roster change moves this value in the same commit, and a
# bucket the flake stops publishing drops out of `published`. A stratum value with no entry in `order` is
# named in `unordered` rather than dropped, and the checks that import this file red on it.
{ gen }:
let
  strata = gen.lib.roster.strata;

  # Bottom of the stack first: the direction-of-dependence chain `substrate < modules < aspects <
  # framework` (ci/direction-of-dependence.nix), then `retiring`, which is not a layer and publishes
  # no path.
  order = [
    "substrate"
    "modules"
    "aspects"
    "framework"
    "retiring"
  ];

  # The display label of each value. The words are the stratum glosses lib/mkGenLibs.nix gives
  # beside the declaration ("the base layer", "the module system", "the aspect layer", "above the
  # stack").
  labels = {
    substrate = "Substrate";
    modules = "Module system";
    aspects = "Aspect layer";
    framework = "Framework";
    retiring = "Retiring";
  };

  # The hub path each value publishes, read off the flake's own `lib` (flake.nix `lib.substrate` …
  # `lib.framework`): a value publishes `gen.lib.<value>` exactly when that attribute exists, and
  # null otherwise (`retiring`, by design). Only the attribute NAMES are read, so no bucket is forced.
  paths = builtins.listToAttrs (
    map (s: {
      name = s;
      value = if gen.lib ? ${s} then "gen.lib.${s}" else null;
    }) order
  );

  sort = builtins.sort builtins.lessThan;
  members = sort (builtins.attrNames strata);
  membersOf = s: builtins.filter (n: strata.${n} == s) members;

  groups = map (s: {
    stratum = s;
    label = labels.${s};
    path = paths.${s};
    members = membersOf s;
    repos = map (n: "gen-" + n) (membersOf s);
  }) order;

  unordered = builtins.filter (n: !(builtins.elem strata.${n} order)) members;
in
{
  inherit
    strata
    order
    labels
    paths
    members
    groups
    unordered
    ;
  repos = map (n: "gen-" + n) members;
  published = builtins.filter (g: g.path != null) groups;
}
