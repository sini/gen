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
# Before either, the map's SHAPE: a non-empty `layers` list, each layer a `label` string and a
# non-empty `members` list, each member a `name` string. A malformed map or an empty layer is refused
# by name, and the arming below is skipped, since its seeds are deltas on a well-formed map.
#
# THE LEDE'S FIGURES. The homepage lede (`docs/src/content/docs/index.mdx`) spells the counts out:
# "Twenty-three libraries. Five layers." Both are read back as number words; the library figure must
# equal the roster's member count and the layer figure the map's layer count. A missing sentence, a
# second one, and a word that is no number word are each named.
#
# The edges are `ci/lock-facts.nix`'s, read through the hub's own resolver exactly as
# `ci/lock-tiers.nix` reads them; no second lock reader.
#
# THE IN-CELL ARMING runs on every build, each seed a delta against the committed map or lede: one
# library moved to the bottom layer, chosen so that one of its inputs is left above it (an upward
# edge); one member dropped; one member listed twice; gen-vars added; the middle layer emptied; and
# each lede figure replaced by the word for one more. Each seed must change its input, and each must
# be refused with the specific message it plants, so an arm cannot pass by not having been planted or
# by a message the committed input already carried.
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

  # The map's shape, as messages; [ ] when every later step can read it.
  shape =
    m:
    let
      layers = m.layers or null;
      layerName =
        i: l: if l ? label && builtins.isString l.label then l.label else "layer ${toString (i + 1)}";
      layerShape =
        i: l:
        if !(builtins.isAttrs l) then
          [ "layer ${toString (i + 1)} is not an object" ]
        else
          lib.optional (!(l ? label && builtins.isString l.label)) "layer ${toString (i + 1)} has no label"
          ++ (
            if !(l ? members && builtins.isList l.members) then
              [ "the ${layerName i l} layer has no members list" ]
            else if l.members == [ ] then
              [ "the ${layerName i l} layer has no members" ]
            else
              lib.concatLists (
                lib.imap0 (
                  j: e:
                  lib.optional (
                    !(builtins.isAttrs e && e ? name && builtins.isString e.name)
                  ) "member ${toString (j + 1)} of the ${layerName i l} layer has no name"
                ) l.members
              )
          );
    in
    if !(builtins.isList layers) then
      [ "the map has no layers list" ]
    else if layers == [ ] then
      [ "the map has no layers" ]
    else
      lib.concatLists (lib.imap0 layerShape layers);

  # Every problem with a map, as messages; [ ] when the map holds.
  problems = m: if shape m != [ ] then shape m else placement m;

  placement =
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
  armed = shape map' == [ ];

  # ── the lede's spelled-out figures ──
  lede = builtins.readFile ../docs/src/content/docs/index.mdx;
  ones = [
    "zero"
    "one"
    "two"
    "three"
    "four"
    "five"
    "six"
    "seven"
    "eight"
    "nine"
    "ten"
    "eleven"
    "twelve"
    "thirteen"
    "fourteen"
    "fifteen"
    "sixteen"
    "seventeen"
    "eighteen"
    "nineteen"
  ];
  tens = {
    twenty = 20;
    thirty = 30;
    forty = 40;
    fifty = 50;
    sixty = 60;
    seventy = 70;
    eighty = 80;
    ninety = 90;
  };
  onesValue = w: lib.findFirst (i: builtins.elemAt ones i == w) null (lib.range 0 19);
  # A number word (zero to ninety-nine, any case) as an integer; null when it is none.
  wordValue =
    w:
    let
      parts = lib.splitString "-" (lib.toLower w);
      a = builtins.head parts;
      b = onesValue (lib.last parts);
    in
    if builtins.length parts == 1 then
      if onesValue a != null then onesValue a else tens.${a} or null
    else if builtins.length parts == 2 && tens ? ${a} && b != null && b > 0 then
      tens.${a} + b
    else
      null;
  # The inverse, capitalised, for the seeds.
  wordOf =
    n:
    let
      w =
        if n < 20 then
          builtins.elemAt ones n
        else
          let
            t = lib.findFirst (k: tens.${k} == n - lib.mod n 10) null (builtins.attrNames tens);
          in
          t + lib.optionalString (lib.mod n 10 > 0) "-${builtins.elemAt ones (lib.mod n 10)}";
    in
    lib.toUpper (builtins.substring 0 1 w) + builtins.substring 1 (-1) w;

  figurePattern = "([A-Za-z0-9]+(-[A-Za-z0-9]+)?) libraries[.] ([A-Za-z0-9]+(-[A-Za-z0-9]+)?) layers[.]";
  sentence = "\"N libraries. M layers.\"";
  rosterCount = builtins.length keys;
  layerCount = if builtins.isList (map'.layers or null) then builtins.length map'.layers else null;

  # The lede's figures read out of `text`, as { libraries; layers; } words, or messages.
  figuresOf =
    text:
    let
      spans = builtins.filter builtins.isList (builtins.split figurePattern text);
    in
    if spans == [ ] then
      { problems = [ "index.mdx has no ${sentence} sentence in the architecture lede" ]; }
    else if builtins.length spans > 1 then
      { problems = [ "index.mdx has more than one ${sentence} sentence" ]; }
    else
      {
        problems = [ ];
        libraries = builtins.elemAt (builtins.head spans) 0;
        layers = builtins.elemAt (builtins.head spans) 2;
      };

  figureProblems =
    text:
    let
      f = figuresOf text;
      check =
        what: word: count: noun:
        let
          v = wordValue word;
        in
        if v == null then
          [ "\"${word}\" (the ${what} figure in index.mdx's lede) is not a number word" ]
        else
          lib.optional (
            v != count
          ) "index.mdx's lede says \"${word} ${what}\" (${toString v}), but ${noun} ${toString count}";
    in
    if f.problems != [ ] then
      f.problems
    else
      check "libraries" f.libraries rosterCount "the roster's member count is"
      ++ check "layers" f.layers layerCount "the map's layer count is";

  committedFigures = figureProblems lede;
  ledeFigures = figuresOf lede;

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

  # Empty: the middle layer's members removed.
  middle = builtins.div (builtins.length map'.layers) 2;
  emptiedLabel = (builtins.elemAt map'.layers middle).label;
  seededEmpty = setMembers middle (_: [ ]);

  # Figures: each lede word replaced by the word for one more.
  bumpLib = wordOf (rosterCount + 1);
  bumpLayers = wordOf (layerCount + 1);
  ledeLibSeed =
    builtins.replaceStrings
      [ "${ledeFigures.libraries} libraries." ]
      [
        "${bumpLib} libraries."
      ]
      lede;
  ledeLayerSeed =
    builtins.replaceStrings
      [ "${ledeFigures.layers} layers." ]
      [
        "${bumpLayers} layers."
      ]
      lede;

  refusedWith = m: msg: builtins.elem msg (problems m) && !(builtins.elem msg committed);
  ledeRefusedWith =
    text: msg: builtins.elem msg (figureProblems text) && !(builtins.elem msg committedFigures);

  figureGate = {
    figures-hold = committedFigures == [ ];
  }
  // lib.optionalAttrs (committedFigures == [ ]) {
    arming-library-word-seed-applied =
      ledeLibSeed != lede && (figuresOf ledeLibSeed).libraries or null == bumpLib;
    arming-library-word-refused = ledeRefusedWith ledeLibSeed "index.mdx's lede says \"${bumpLib} libraries\" (${toString (rosterCount + 1)}), but the roster's member count is ${toString rosterCount}";
    arming-layer-word-seed-applied =
      ledeLayerSeed != lede && (figuresOf ledeLayerSeed).layers or null == bumpLayers;
    arming-layer-word-refused = ledeRefusedWith ledeLayerSeed "index.mdx's lede says \"${bumpLayers} layers\" (${toString (layerCount + 1)}), but the map's layer count is ${toString layerCount}";
  };

  gate = figureGate // (if armed then mapGate else { map-holds = false; });

  mapGate = {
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
    arming-empty-seed-applied =
      seededEmpty != map' && (builtins.elemAt seededEmpty.layers middle).members == [ ];
    arming-empty-refused = refusedWith seededEmpty "the ${emptiedLabel} layer has no members";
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
    inherit
      failed
      gate
      committed
      committedFigures
      ;
    figures = {
      libraries = ledeFigures.libraries or null;
      layers = ledeFigures.layers or null;
      inherit rosterCount layerCount;
    };
    seeds =
      if armed then
        {
          upward = {
            library = moved.m.name;
            from = movedFrom;
            to = bottomLabel;
            message = upMessage;
          };
          dropped = droppedName;
          duplicated = dupMember.name;
          excluded = "vars";
          emptied = emptiedLabel;
          libraryWord = lib.optionalString (committedFigures == [ ]) bumpLib;
          layerWord = lib.optionalString (committedFigures == [ ]) bumpLayers;
        }
      else
        "skipped: the map is malformed";
    depthLayers = if armed then depthView else null;
  };
in
pkgs.runCommand "stackmap-layers"
  {
    report = builtins.toJSON report;
    passAsFile = [ "report" ];
    passthru = {
      inherit committed committedFigures depthView;
      seeded = {
        upward = problems seededUp;
        drop = problems seededDrop;
        dup = problems seededDup;
        vars = problems seededVars;
        empty = problems seededEmpty;
        libraryWord = figureProblems ledeLibSeed;
        layerWord = figureProblems ledeLayerSeed;
      };
    };
  }
  ''
    echo "── stackmap-layers ──"
    cat "$reportPath"
    echo
    ${lib.optionalString (failed != [ ]) ''
      echo ${lib.escapeShellArg "HOMEPAGE LIBRARY MAP DRIFT — docs/src/data/stackmap-layers.json no longer holds every roster member exactly once in a non-empty layer with no upward edge against flake.lock, the index.mdx lede's spelled-out figures disagree with the roster or the map, or an arming seed stopped firing: ${lib.concatStringsSep " " failed}. Problems: ${lib.concatStringsSep "; " (committed ++ committedFigures)}"} >&2
      exit 1
    ''}
    cp "$reportPath" "$out"
  ''
