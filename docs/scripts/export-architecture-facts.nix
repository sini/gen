# Canonical public architecture facts for the docs site, evaluated directly
# through the hub's own resolver and `ci/lock-facts.nix` (gen-graph).
#
# Emits strictly public fields: roster member keys, canonical role strata from
# `gen.lib.roster.strata`, declared roster-to-roster edges, transitive closures
# via `gen-graph.reachableFrom`, `coneRank` depth, and direct/transitive
# dependents. Emits no lock revisions, narHashes, timestamps, or host paths.
let
  repoRoot = ../..;
  gen = builtins.getFlake "path:${toString repoRoot}";
  roster = gen.lib.roster;
  keys = builtins.sort builtins.lessThan (
    builtins.filter (k: k != "strata") (builtins.attrNames roster)
  );
  members = map (k: "gen-" + k) keys;

  resolve =
    (import repoRoot {
      dep = segs: segs;
      wire = args: args;
    }).fetch.resolve;

  lock = builtins.fromJSON (builtins.readFile (repoRoot + "/flake.lock"));
  facts = import (repoRoot + "/ci/lock-facts.nix") {
    inherit lock members resolve;
    inherit (roster) graph;
  };

  stripPrefix = n: builtins.substring 4 (builtins.stringLength n - 4) n;

  depGraph = {
    nodes = members;
    edges = n: facts.libraries.${n}.dependsOn;
  };

  libraries = builtins.listToAttrs (
    map (
      k:
      let
        full = "gen-" + k;
        entry = facts.libraries.${full};
        transitive = builtins.sort builtins.lessThan (
          map stripPrefix (roster.graph.reachableFrom depGraph full)
        );
      in
      {
        name = k;
        value = {
          stratum = roster.strata.${k};
          depth = entry.depth;
          dependsOn = map stripPrefix entry.dependsOn;
          transitiveDeps = transitive;
          directDependents = map stripPrefix entry.directDependents;
          dependents = map stripPrefix entry.dependents;
        };
      }
    ) keys
  );
in
{
  memberCount = builtins.length keys;
  inherit keys libraries;
  strata = roster.strata;
}
