# stackmap-layers — the homepage library map's layers, held to the hub's `flake.lock`.
#
# `docs/src/data/stackmap-layers.json` lists the map's layers, top layer first, each with its member
# libraries. It is a dependency-layer view, distinct from the roster's role strata (`strata` on the
# roster), and the page says so. Two things make it true, and both are checked here:
#
#   (a) MEMBERSHIP. Every live roster member sits in exactly one layer. A member missing from the
#       map, an entry that is no roster member, and a member listed twice are each named. gen-vars is
#       off the roster (ADR-0003) and named as excluded if it appears.
#   (b) NO UPWARD EDGE. For every library, each roster library its lock node depends on sits in its
#       own layer or a lower one. A violation names the edge and both rows: "gen-class (Selection)
#       depends on gen-link (Framework), a higher layer".
#
# The edges are `ci/lock-facts.nix`'s, read through the hub's own resolver exactly as
# `ci/lock-tiers.nix` reads them; no second lock reader.
#
# THE IN-CELL ARMING runs on every build, each seed a delta against the committed map: one library
# moved to the bottom layer, chosen so that one of its inputs is left above it (an upward edge); one
# member dropped; one member listed twice; and gen-vars added. Each seed must change the map, and each
# must be refused with the specific message it plants, so an arm cannot pass by not having been
# planted or by a message the map already carried.
#
# The report also carries gen-graph's depth layering (`coneRank`, via lock-facts) beside the map's
# rows. It is information, not a gate: the map's grouping is editorial, and depth does not reproduce it.
{
  gen,
  lib,
  pkgs,
}:
let
  roster = gen.lib.roster;
  keys = builtins.filter (k: k != "strata") (builtins.attrNames roster);
  members = map (k: "gen-" + k) keys;
  excluded = [ "vars" ];

  resolve =
    (import "${gen}" {
      dep = segs: segs;
      wire = args: args;
    }).fetch.resolve;

  lock = builtins.fromJSON (builtins.readFile ../flake.lock);
  facts = import ./lock-facts.nix {
    inherit lock members resolve;
    inherit (roster) graph;
  };

  map' = builtins.fromJSON (builtins.readFile ../docs/src/data/stackmap-layers.json);

  namesOf = layer: map (m: m.name) layer.members;

  # Every problem with a map, as messages; [ ] when the map holds.
  problems =
    m:
    let
      layers = m.layers;
      n = builtins.length layers;
      entries = lib.concatMap namesOf layers;
      countOf = k: builtins.length (builtins.filter (e: e == k) entries);
      missing = builtins.filter (k: countOf k == 0) keys;
      dups = lib.unique (builtins.filter (k: countOf k > 1) entries);
      offRoster = lib.unique (builtins.filter (e: !(builtins.elem e keys)) entries);
      # Height: the bottom layer is 0. Only names placed exactly once get a height.
      heightOf = builtins.listToAttrs (
        lib.concatLists (
          lib.imap0 (
            i: layer:
            map (k: {
              name = k;
              value = {
                height = n - 1 - i;
                inherit (layer) label;
              };
            }) (namesOf layer)
          ) layers
        )
      );
      placed = builtins.filter (k: countOf k == 1) keys;
      upward = lib.concatMap (
        k:
        let
          deps = map (lib.removePrefix "gen-") facts.libraries."gen-${k}".dependsOn;
          rosterDeps = builtins.filter (d: builtins.elem d placed) deps;
          here = heightOf.${k};
        in
        map (d: "gen-${k} (${here.label}) depends on gen-${d} (${heightOf.${d}.label}), a higher layer") (
          builtins.filter (d: heightOf.${d}.height > here.height) rosterDeps
        )
      ) placed;
    in
    map (k: "gen-${k} is a roster member in no layer") missing
    ++ map (k: "gen-${k} is listed in more than one layer") dups
    ++ map (
      e:
      if builtins.elem e excluded then
        "gen-${e} is excluded from the roster (ADR-0003) and must not be listed"
      else
        "gen-${e} is listed but is not a roster member"
    ) offRoster
    ++ upward;

  committed = problems map';

  # ── seeds, each a delta against the committed map ──
  bottom = builtins.length map'.layers - 1;
  withLayers = ls: map' // { layers = ls; };
  setMembers =
    i: f:
    withLayers (lib.imap0 (j: l: if j == i then l // { members = f l.members; } else l) map'.layers);

  # Upward: the first library (top layer first, then listed order) above the bottom layer with an
  # input that is not in the bottom layer, moved into the bottom layer.
  bottomNames = namesOf (lib.last map'.layers);
  depsOf = k: map (lib.removePrefix "gen-") facts.libraries."gen-${k}".dependsOn;
  candidates = lib.concatLists (
    lib.imap0 (
      i: l:
      if i == bottom then
        [ ]
      else
        map (m: {
          inherit i m;
        }) (builtins.filter (m: builtins.any (d: !(builtins.elem d bottomNames)) (depsOf m.name)) l.members)
    ) map'.layers
  );
  moved = builtins.head candidates;
  movedDep = lib.findFirst (d: !(builtins.elem d bottomNames)) null (depsOf moved.m.name);
  movedFrom = (builtins.elemAt map'.layers moved.i).label;
  bottomLabel = (lib.last map'.layers).label;
  seededUp = withLayers (
    lib.imap0 (
      j: l:
      if j == moved.i then
        l // { members = builtins.filter (x: x.name != moved.m.name) l.members; }
      else if j == bottom then
        l // { members = l.members ++ [ moved.m ]; }
      else
        l
    ) map'.layers
  );
  movedDepLabel = (lib.findFirst (l: builtins.elem movedDep (namesOf l)) null seededUp.layers).label;
  upMessage = "gen-${moved.m.name} (${bottomLabel}) depends on gen-${movedDep} (${movedDepLabel}), a higher layer";

  # Drop: the first member of the top layer removed.
  droppedName = (builtins.head (builtins.head map'.layers).members).name;
  seededDrop = setMembers 0 builtins.tail;

  # Duplicate: the first member of the bottom layer listed again in the top layer.
  dupMember = builtins.head (lib.last map'.layers).members;
  seededDup = setMembers 0 (ms: ms ++ [ dupMember ]);

  # Excluded: gen-vars added to the bottom layer.
  seededVars = setMembers bottom (
    ms:
    ms
    ++ [
      {
        name = "vars";
        what = "seed";
      }
    ]
  );

  refusedWith = m: msg: builtins.elem msg (problems m) && !(builtins.elem msg committed);

  gate = {
    map-holds = committed == [ ];
    arming-upward-seed-applied =
      seededUp != map'
      && movedDep != null
      && (builtins.elem moved.m.name (namesOf (lib.last seededUp.layers)));
    arming-upward-refused = refusedWith seededUp upMessage;
    arming-drop-seed-applied =
      seededDrop != map' && !(builtins.elem droppedName (lib.concatMap namesOf seededDrop.layers));
    arming-drop-refused = refusedWith seededDrop "gen-${droppedName} is a roster member in no layer";
    arming-dup-seed-applied = seededDup != map';
    arming-dup-refused = refusedWith seededDup "gen-${dupMember.name} is listed in more than one layer";
    arming-excluded-seed-applied = seededVars != map';
    arming-excluded-refused = refusedWith seededVars "gen-vars is excluded from the roster (ADR-0003) and must not be listed";
  };
  gateKeys = builtins.attrNames gate;
  failed = builtins.filter (k: gate.${k} != true) gateKeys;

  # Information: gen-graph's depth for each library beside its row on the map.
  rows = builtins.listToAttrs (
    lib.concatMap (
      l:
      map (k: {
        name = k;
        value = l.label;
      }) (namesOf l)
    ) map'.layers
  );
  depthView = map (
    layer:
    map (n: {
      name = lib.removePrefix "gen-" n;
      row = rows.${lib.removePrefix "gen-" n} or null;
    }) layer
  ) facts.layers;

  report = {
    inherit failed gate committed;
    seeds = {
      upward = {
        library = moved.m.name;
        from = movedFrom;
        to = bottomLabel;
        message = upMessage;
      };
      dropped = droppedName;
      duplicated = dupMember.name;
      excluded = "vars";
    };
    depthLayers = depthView;
  };
in
pkgs.runCommand "stackmap-layers"
  {
    report = builtins.toJSON report;
    passAsFile = [ "report" ];
    passthru = {
      inherit committed depthView;
      seeded = {
        upward = problems seededUp;
        drop = problems seededDrop;
        dup = problems seededDup;
        vars = problems seededVars;
      };
    };
  }
  ''
    echo "── stackmap-layers ──"
    cat "$reportPath"
    echo
    ${lib.optionalString (failed != [ ]) ''
      echo ${lib.escapeShellArg "HOMEPAGE LIBRARY MAP DRIFT — docs/src/data/stackmap-layers.json no longer holds every roster member exactly once with no upward edge against flake.lock, or an arming seed stopped firing: ${lib.concatStringsSep " " failed}. Problems: ${lib.concatStringsSep "; " committed}"} >&2
      exit 1
    ''}
    cp "$reportPath" "$out"
  ''
