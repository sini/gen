# lock-facts — what the hub's own `flake.lock` says about each roster library, measured by gen-graph.
#
# One record per roster library: the inputs its lock node declares, the root inputs those resolve to,
# its depth layer, and its transitive and direct dependents. The graph is the lock's root inputs, each
# with an edge to every input its node declares (`n → d` reads "n depends on d"), and every figure is
# an answer from gen-graph at the hub's own pin: `coneRank` for the depth (0 for a library with no
# input, else one more than its deepest input), `dependentsOf` and `directDependentsOf` for the
# dependents. Gen's dependency figures are therefore Gen's graph library reading Gen's lock, never a
# hand-kept list.
#
# IT LIVES IN `ci/`, NOT ON `gen.lib`. The facts describe the hub's lock, which is not the lock a
# consumer resolves: a consumer's own lock and its `follows` decide that. Publishing them on the
# consumer-facing surface would state facts about a graph the consumer does not have. The file reads
# builtins and its arguments only, so moving it is a wiring change if a consumer ever needs it.
#
# AN EDGE RESOLVES THROUGH THE HUB'S OWN RESOLVER, never a copy of it: `resolve` is the one rule
# `./default.nix` declares (a string is a node key, a list is a `follows` path walked from the root),
# handed in by the caller. Input `i` of root input `n` is the root path `[ n i ]`, the member-relative
# form `default.nix` itself uses. An edge that resolves to a node no root input names is refused by
# name. That is a member pinning its own copy of a sibling, a lock defect, never an edge to drop in
# silence.
{
  # The parsed `flake.lock`.
  lock,
  # The hub's resolver, `lock: segs: nodeKey` (`./default.nix`'s `fetch.resolve`).
  resolve,
  # gen-graph's `lib` (the roster's `graph`).
  graph,
  # The roster library names, as root input names (`gen-<key>`).
  members,
}:
let
  rootNames = builtins.attrNames lock.nodes.${lock.root}.inputs;

  keyOf = name: resolve lock [ name ];

  # Node key → the root input that names it.
  byKey = builtins.listToAttrs (
    map (n: {
      name = keyOf n;
      value = n;
    }) rootNames
  );

  declaredOf = n: builtins.attrNames (lock.nodes.${keyOf n}.inputs or { });

  # Declared input name → the root input it resolves to.
  targetsOf =
    n:
    builtins.listToAttrs (
      map (inp: {
        name = inp;
        value =
          let
            k = resolve lock [
              n
              inp
            ];
          in
          byKey.${k}
            or (throw "lock-facts: input `${inp}` of `${n}` resolves to lock node `${k}`, which no root input names; the lock carries a second copy of that input instead of following the root");
      }) (declaredOf n)
    );

  edgesOf = builtins.listToAttrs (
    map (n: {
      name = n;
      value = builtins.sort builtins.lessThan (builtins.attrValues (targetsOf n));
    }) rootNames
  );

  g = {
    nodes = rootNames;
    edges = n: edgesOf.${n};
  };

  rank = graph.coneRank g rootNames;
  dependentsOf = graph.dependentsOf g;
  directDependentsOf = graph.directDependentsOf g;

  missing = builtins.filter (m: !(builtins.elem m rootNames)) members;

  libraries = builtins.listToAttrs (
    map (n: {
      name = n;
      value = {
        inputs = declaredOf n;
        targets = targetsOf n;
        dependsOn = edgesOf.${n};
        depth = rank.depth.${n};
        dependents = dependentsOf n;
        directDependents = builtins.sort builtins.lessThan (directDependentsOf n);
      };
    }) members
  );

  maxDepth = builtins.foldl' (m: n: if libraries.${n}.depth > m then libraries.${n}.depth else m) 0 (
    builtins.attrNames libraries
  );

  # The members at each depth, depth 0 first, names sorted within a layer.
  layers = builtins.genList (
    d: builtins.filter (n: libraries.${n}.depth == d) (builtins.attrNames libraries)
  ) (maxDepth + 1);
in
if missing != [ ] then
  throw "lock-facts: roster libraries with no root input in the lock: ${builtins.concatStringsSep ", " missing}"
else
  {
    inherit rootNames libraries layers;
  }
