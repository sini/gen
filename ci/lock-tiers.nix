# lock-tiers — README.md's "Dependency tiers" block, rendered from `flake.lock` and held to it.
#
# The block between the `lock-tiers` markers in README.md must equal the render below, byte for byte.
# The render reads `ci/lock-facts.nix` (gen-graph over the root lock): one paragraph per depth layer,
# depth 0 first, names sorted within a layer, each row the library and either `zero inputs (Class A)`
# or `← ` and the roster libraries it depends on. Six of the block's rows disagreed with the lock
# before it was realigned by hand; this is what stops the next drift.
#
# TO REGENERATE after a relock: `nix eval --raw ./ci#checks.<system>.lock-tiers.rendered`, and paste
# the output between the markers.
#
# A MISSING OR DOUBLED MARKER IS RED, never an empty block equal to an empty render. The in-cell arming
# runs on every build, each seed a delta against the live render: a document with its layers flattened
# into one, a lock with one declared edge removed, and a document with its markers removed or its end
# marker doubled each refuse, while a document carrying the live render is accepted. A fixture lock
# whose edges are a two-segment `follows` path and a string edge to an aliased node key is read
# through the same resolver, so the `follows` limb the live lock never takes is exercised too. A seed
# that changed nothing is itself red, so an arm cannot pass by not having been planted.
{
  gen,
  lib,
  pkgs,
}:
let
  roster = gen.lib.roster;
  members = map (k: "gen-" + k) (builtins.filter (k: k != "strata") (builtins.attrNames roster));

  # The hub's own lock resolver, read through the standalone entry's `wire` seam exactly as
  # `ci/hub-entry.nix` reads it: `dep = segs: segs` keeps every default a path, so nothing is fetched.
  resolve =
    (import "${gen}" {
      dep = segs: segs;
      wire = args: args;
    }).fetch.resolve;

  factsFor =
    members: lock:
    import ./lock-facts.nix {
      inherit lock members resolve;
      inherit (roster) graph;
    };
  factsOf = factsFor members;

  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  facts = factsOf lock;
  doc = builtins.readFile ../README.md;

  begin = "<!-- lock-tiers:begin (rendered from flake.lock by ci/lock-tiers.nix) -->";
  end = "<!-- lock-tiers:end -->";

  render =
    facts:
    let
      width = 2 + builtins.foldl' (m: n: lib.max m (builtins.stringLength n)) 0 members;
      row =
        n:
        let
          l = facts.libraries.${n};
          rhs =
            if l.dependsOn == [ ] then
              "zero inputs (Class A)"
            else
              "← " + lib.concatMapStringsSep ", " (lib.removePrefix "gen-") l.dependsOn;
        in
        n + lib.concatStrings (builtins.genList (_: " ") (width - builtins.stringLength n)) + rhs;
    in
    "\n\n```\n"
    + lib.concatMapStringsSep "\n" (layer: lib.concatMapStrings (n: row n + "\n") layer) facts.layers
    + "```\n\n";

  # The text between exactly one `begin` and one `end` after it, else null.
  blockOf =
    d:
    let
      head = lib.splitString begin d;
      tail = lib.splitString end (builtins.elemAt head 1);
    in
    if builtins.length head == 2 && builtins.length tail == 2 then builtins.head tail else null;

  verdict =
    d: f:
    let
      b = blockOf d;
    in
    b != null && b == render f;

  committed = blockOf doc;
  rendered = render facts;

  # ── seeds ──
  # Every seed perturbs the CONTROL document, which carries the live render between the markers, so
  # the arming reads the same whether or not README.md agrees today: a drifted README reds
  # `tier-block-agrees` alone, never an arming key with it.
  wrap = block: "before\n" + begin + block + end + "\nafter\n";
  controlDoc = wrap rendered;

  # Layers: every blank line removed, so the rows read as one layer.
  seededRowsBlock = builtins.replaceStrings [ "\n\n" ] [ "\n" ] rendered;
  seededRowsDoc = wrap seededRowsBlock;

  # Lock: the first member (by name) that declares an input loses its first declared input.
  edgeOwner = lib.findFirst (n: facts.libraries.${n}.inputs != [ ]) null members;
  droppedInput = builtins.head facts.libraries.${edgeOwner}.inputs;
  droppedTarget = facts.libraries.${edgeOwner}.targets.${droppedInput};
  ownerKey = lock.nodes.${lock.root}.inputs.${edgeOwner};
  seededLock = lock // {
    nodes = lock.nodes // {
      ${ownerKey} = lock.nodes.${ownerKey} // {
        inputs = builtins.removeAttrs lock.nodes.${ownerKey}.inputs [ droppedInput ];
      };
    };
  };
  seededFacts = factsOf seededLock;

  # Markers: both removed, and the end marker doubled in place, so a `blockOf` that tolerated a
  # second marker would find a block here rather than refuse.
  unmarkedDoc = builtins.replaceStrings [ begin end ] [ "" "" ] controlDoc;
  doubledDoc = builtins.replaceStrings [ end ] [ (end + end) ] controlDoc;

  # Follows: `gen-b`'s one input, declared as `gen-c`, follows the two-segment path
  # `[ "gen-c" "gen-a" ]`, and `gen-c`'s input is a string edge to the aliased node key `gen-a_1`.
  # Both resolve to `gen-a`. Resolving `gen-b`'s input by its declared name from the root, or reading
  # the node key as the root input's name, gives a different graph.
  followsLock = {
    root = "root";
    version = 7;
    nodes = {
      root.inputs = {
        gen-a = "gen-a_1";
        gen-b = "gen-b";
        gen-c = "gen-c";
      };
      gen-a_1 = { };
      gen-b.inputs.gen-c = [
        "gen-c"
        "gen-a"
      ];
      gen-c.inputs.gen-a = "gen-a_1";
    };
  };
  followsFacts = factsFor [ "gen-a" "gen-b" "gen-c" ] followsLock;

  gate = {
    markers-present = committed != null;
    tier-block-agrees = verdict doc facts;
    arming-control-accepted = verdict controlDoc facts;
    arming-rows-seed-applied = seededRowsDoc != controlDoc;
    arming-rows-refused = !(verdict seededRowsDoc facts);
    arming-edge-seed-applied =
      edgeOwner != null
      &&
        builtins.length seededFacts.libraries.${edgeOwner}.inputs
        == builtins.length facts.libraries.${edgeOwner}.inputs - 1;
    arming-edge-refused = !(verdict controlDoc seededFacts);
    arming-edge-moves-dependents =
      builtins.length seededFacts.libraries.${droppedTarget}.directDependents
      == builtins.length facts.libraries.${droppedTarget}.directDependents - 1;
    arming-markers-seed-applied = unmarkedDoc != controlDoc;
    arming-markers-refused = !(verdict unmarkedDoc facts);
    arming-doubled-marker-refused = !(verdict doubledDoc facts);
    arming-follows-resolved =
      followsFacts.libraries.gen-b.dependsOn == [ "gen-a" ]
      && followsFacts.libraries.gen-c.dependsOn == [ "gen-a" ]
      &&
        followsFacts.libraries.gen-a.directDependents == [
          "gen-b"
          "gen-c"
        ]
      &&
        followsFacts.layers == [
          [ "gen-a" ]
          [
            "gen-b"
            "gen-c"
          ]
        ];
  };
  gateKeys = builtins.attrNames gate;
  failed = builtins.filter (k: gate.${k} != true) gateKeys;

  report = {
    inherit failed gate;
    rootInputs = builtins.length facts.rootNames;
    libraries = facts.libraries;
    seed = {
      inherit edgeOwner droppedInput droppedTarget;
    };
    inherit rendered committed;
  };
in
pkgs.runCommand "lock-tiers"
  {
    report = builtins.toJSON report;
    passAsFile = [ "report" ];
    passthru = {
      inherit facts rendered;
    };
  }
  ''
    echo "── lock-tiers ──"
    cat "$reportPath"
    echo
    ${lib.optionalString (failed != [ ]) ''
      echo ${lib.escapeShellArg "README.md DEPENDENCY TIERS DRIFT — the block between the lock-tiers markers no longer equals the render from flake.lock, a marker is missing or doubled, or an arming seed stopped firing: ${lib.concatStringsSep " " failed}. Regenerate with: nix eval --raw ./ci#checks.<system>.lock-tiers.rendered"} >&2
      exit 1
    ''}
    cp "$reportPath" "$out"
  ''
